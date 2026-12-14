#!/bin/zsh
# Builds and installs:
#   ~/Library/Application Support/LegacyMetalShim/liblegacymetal.dylib (+ source copy)
#   ~/Applications/Chrome GPU.app
set -euo pipefail
ROOT=${0:A:h:h}
"$ROOT/scripts/build.sh"

LIBDIR="$HOME/Library/Application Support/LegacyMetalShim"
mkdir -p "$LIBDIR" "$HOME/Applications"
# Replace atomically: overwriting a dylib that a running Chrome has mapped can crash it.
cp "$ROOT/build/liblegacymetal.dylib" "$LIBDIR/.liblegacymetal.dylib.new"
mv -f "$LIBDIR/.liblegacymetal.dylib.new" "$LIBDIR/liblegacymetal.dylib"
cp "$ROOT/src/legacy_metal_shim.m" "$LIBDIR/"
echo "installed $LIBDIR/liblegacymetal.dylib"

rm -rf "$HOME/Applications/Chrome GPU.app"
cp -R "$ROOT/build/Chrome GPU.app" "$HOME/Applications/"
echo "installed $HOME/Applications/Chrome GPU.app"
echo
echo "Quit Chrome, start it with \"Chrome GPU\", then run scripts/check.sh"
