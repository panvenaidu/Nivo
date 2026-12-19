#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
config=release
verification=0
universal=0
install_app=0
open_app=0
for arg in "$@"; do
  case "$arg" in
    --debug) config=debug ;;
    --selftest) verification=1 ;;
    --universal) universal=1 ;;
    --install) install_app=1 ;;
    --open) open_app=1 ;;
    *) echo "Unknown build option $arg" >&2; exit 2 ;;
  esac
done
if (( verification && (install_app || open_app || universal) )); then
  echo "The isolated verification build can only run through tools/selftest.sh." >&2
  exit 2
fi
dest="$HOME/Applications/Nivo.app"
# Keep the same login item identity when rebuilding an existing personal copy.
identifier=${NIVO_BUNDLE_ID:-app.nivo.launcher}
if [[ -z "${NIVO_BUNDLE_ID:-}" && -f "$dest/Contents/Info.plist" ]] &&
   [[ "$(plutil -extract NivoLauncher raw "$dest/Contents/Info.plist" 2>/dev/null)" == true ]]; then
  identifier="$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")"
fi
build_args=(-c "$config")
app="$PWD/.build/Nivo.app"
if (( verification )); then
  identifier=app.nivo.launcher.SelfTest
  app="$PWD/.build/Verification/Nivo.app"
  build_args+=(--scratch-path "$PWD/.build/Verification" -Xswiftc -DNIVO_SELFTEST)
fi
if (( universal )); then
  build_args+=(--arch arm64 --arch x86_64)
fi
swift build "${build_args[@]}"
bin="$(swift build "${build_args[@]}" --show-bin-path)/Nivo"
[[ -s Resources/Assets.car && -s Resources/AppIcon.icns && -z "$(find Icon/AppIcon.icon -newer Resources/Assets.car -print -quit)" ]] || tools/make_icon.sh
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -X "$bin" "$app/Contents/MacOS/"
if [[ "$config" == release ]]; then
  # SwiftPM embeds local object paths in the debug map. Strip before signing.
  xcrun strip -S -x "$app/Contents/MacOS/Nivo"
fi
cp -X Resources/{Assets.car,AppIcon.icns} "$app/Contents/Resources/"
sed "s/__BUILD__/$(date +%Y%m%d%H%M)/" Info.plist.in > "$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$identifier" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
signing_identity=${SIGN_IDENTITY:--}
sign_flags=(--force --options runtime --sign "$signing_identity")
if [[ "$signing_identity" == - ]]; then
  sign_flags+=(--timestamp=none)
else
  sign_flags+=(--timestamp)
fi
codesign "${sign_flags[@]}" "$app"
codesign --verify --all-architectures --strict "$app"
if (( ! verification )) && [[ "$config" == release ]]; then
  zsh tools/check-release.sh "$app"
fi
echo "Built $app"
if (( install_app )); then
  mkdir -p "$HOME/Applications"
  if [[ -e "$dest" ]]; then
    if [[ "$(plutil -extract NivoLauncher raw "$dest/Contents/Info.plist" 2>/dev/null)" != true ||
          "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" != "$identifier" ]]; then
      echo "An unrelated app already exists at $dest. Leaving it in place."
      exit 1
    fi
    if pgrep -x Nivo >/dev/null; then echo 'Quit Nivo before updating.'; exit 1; fi
    mv "$dest" "$PWD/.build/previous-$(date +%s).app"
  fi
  ditto "$app" "$dest"
  codesign --verify --strict "$dest"
  app="$dest"
fi
if (( open_app )); then open "$app"; fi
