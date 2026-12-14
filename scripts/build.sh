#!/bin/zsh
# Builds build/liblegacymetal.dylib and "build/Chrome GPU.app". Installs nothing.
set -euo pipefail
ROOT=${0:A:h:h}
OUT="$ROOT/build"
mkdir -p "$OUT"

clang -dynamiclib -fobjc-arc -O2 -Wall \
  -framework Metal -framework Foundation -framework IOKit \
  -o "$OUT/liblegacymetal.dylib" "$ROOT/src/legacy_metal_shim.m"
codesign --force --sign - "$OUT/liblegacymetal.dylib" >/dev/null 2>&1
echo "built  $OUT/liblegacymetal.dylib"

APP="$OUT/Chrome GPU.app"
rm -rf "$APP"
osacompile -o "$APP" "$ROOT/launcher/ChromeGPU.applescript"
ICON="/Applications/Google Chrome.app/Contents/Resources/app.icns"
[[ -f "$ICON" ]] && cp "$ICON" "$APP/Contents/Resources/applet.icns"
touch "$APP"
echo "built  $APP"
