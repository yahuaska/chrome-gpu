#!/bin/zsh
# Removes what install.sh put in place. Chrome itself is never modified.
set -euo pipefail
LIBDIR="$HOME/Library/Application Support/LegacyMetalShim"
APP="$HOME/Applications/Chrome GPU.app"
for p in "$LIBDIR" "$APP"; do
  if [[ -e "$p" ]]; then rm -rf -- "$p"; echo "removed $p"; else echo "absent  $p"; fi
done
echo "Restart Chrome normally to run it without the shim."
