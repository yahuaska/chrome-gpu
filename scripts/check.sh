#!/bin/zsh
# Checks GPU acceleration in Chrome.
#   check.sh          look at the running Chrome: is the shim loaded, is the GPU process accelerated, CPU load
#   check.sh --full   start a separate Chrome (temporary profile) with the shim and read chrome://gpu
set -uo pipefail
ROOT=${0:A:h:h}
SHIM="$HOME/Library/Application Support/LegacyMetalShim/liblegacymetal.dylib"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

feature_js='(() => { const out=[]; const walk=n=>{ if(n.nodeType===3){ const t=n.textContent.trim(); if(t) out.push(t);} if(n.shadowRoot) walk(n.shadowRoot); for(const c of n.childNodes) walk(c); }; walk(document.body); const t=out.join(" "); return ["Canvas","Compositing","Rasterization","Video Decode","Video Encode","WebGL","WebGPU"].map(k => "  " + k + ": " + (t.split(k + ": ")[1]||"?").split(" * ")[0].split(" Version Information")[0]).join("\n"); })()'

if [[ "${1:-}" == "--full" ]]; then
  [[ -f "$SHIM" ]] || { echo "shim not installed: $SHIM (run scripts/install.sh)"; exit 1; }
  PROF=$(mktemp -d -t chrome-gpu-check)
  PORT=9337
  LMS_LOG="$PROF/lms.log" DYLD_INSERT_LIBRARIES="$SHIM" "$CHROME" --user-data-dir="$PROF" \
    --no-first-run --no-default-browser-check --remote-debugging-port=$PORT about:blank >/dev/null 2>&1 &
  sleep 6
  echo "chrome://gpu (temporary profile, with shim):"
  python3 -I "$ROOT/tools/cdp_eval.py" $PORT new chrome://gpu "$feature_js" 4
  echo "shim log:"; sed -E 's/\[pid [0-9]+\] //' "$PROF/lms.log" 2>/dev/null | sort | uniq -c | sed 's/^/  /'
  pkill -f -- "--user-data-dir=$PROF"
  sleep 2; rm -rf -- "$PROF"
  exit 0
fi

B=$(pgrep -x "Google Chrome" | head -1)
[[ -n "$B" ]] || { echo "Chrome is not running"; exit 1; }
GPU=$(pgrep -f "Google Chrome Helper.*--type=gpu-process" | head -1)
[[ -n "$GPU" ]] || { echo "no Chrome GPU process found"; exit 1; }

maps=$(vmmap "$GPU" 2>/dev/null)   # not piped into grep -q: with pipefail, SIGPIPE would read as "no"
if [[ "$maps" == *liblegacymetal* ]]; then shim=yes; else shim=no; fi
if ps -o command= -p "$GPU" | grep -q -- "--use-gl=disabled"; then accel=no; else accel=yes; fi
swcomp=$(for p in $(pgrep -f "Google Chrome Helper.*--type=renderer"); do ps -o command= -p $p; done | grep -c -- "--disable-gpu-compositing")

echo "Chrome browser pid:       $B"
echo "GPU process pid:          $GPU"
echo "shim loaded in GPU proc:  $shim"
echo "GPU process accelerated:  $accel   (no --use-gl=disabled)"
echo "renderers w/o GPU compositing: $swcomp"
echo
top -l 2 -s 3 -o cpu -n 10 -stats pid,command,cpu 2>/dev/null | awk '/^Processes/{n++} n==2' | grep -E "CPU usage|PID|Google|WindowServer"
if [[ $shim == no ]]; then echo; echo "Chrome was not started via \"Chrome GPU\": quit it and start it from ~/Applications/Chrome GPU.app"; fi
