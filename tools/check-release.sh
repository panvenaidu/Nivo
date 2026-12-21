#!/bin/zsh
# Check the signed app after building and again after copying it to the DMG.
set -euo pipefail
app="${1:?Pass the path to Nivo.app}"
exe="$app/Contents/MacOS/Nivo"
codesign --verify --all-architectures --strict --deep "$app"
for cpu in $(lipo "$exe" -archs); do
  flags=$(codesign -d --arch "$cpu" --verbose=3 "$app" 2>&1)
  [[ "$flags" == *"runtime)"* ]] || { echo "Hardened Runtime missing on $cpu" >&2; exit 1; }
done
if LC_ALL=C grep -aFq -e "$HOME/" -e 'Dismissal removes the window' \
  -e 'desktopImageURLForScreen:' -e 'WallpaperSource' -e 'SCShareableContent' \
  -e 'NIVO_CATALOG_PREVIEW' -e 'NIVO_TEST_WALLPAPER' -e 'NIVO_PINCH_PREVIEW' \
  -e 'NIVO_MOTION_PREVIEW' -e 'NIVO_SWIPE_BENCHMARK' -e 'NIVO_TEST_REOPEN' \
  -e 'Lookup of disposable launch target' -e 'Layout survives a fresh library load' "$exe"; then
  echo "Build metadata or UI test code found in the production executable." >&2
  exit 1
fi
echo "Release integrity and Hardened Runtime verified"
