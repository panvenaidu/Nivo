#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
config=release
[[ " $* " == *" --debug "* ]] && config=debug
dest="$HOME/Applications/Nivo.app"
# Keep the same login item identity when rebuilding an existing personal copy.
identifier=${NIVO_BUNDLE_ID:-app.nivo.launcher}
if [[ -z "${NIVO_BUNDLE_ID:-}" && -f "$dest/Contents/Info.plist" ]] &&
   [[ "$(plutil -extract NivoLauncher raw "$dest/Contents/Info.plist" 2>/dev/null)" == true ]]; then
  identifier="$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")"
fi
build_args=(-c "$config")
if [[ " $* " == *" --universal "* ]]; then
  build_args+=(--arch arm64 --arch x86_64)
fi
swift build "${build_args[@]}"
bin="$(swift build "${build_args[@]}" --show-bin-path)/Nivo"
[[ -s Resources/Assets.car && -s Resources/AppIcon.icns && -z "$(find Icon/AppIcon.icon -newer Resources/Assets.car -print -quit)" ]] || tools/make_icon.sh
app="$PWD/.build/Nivo.app"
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
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app"
if [[ " $* " == *" --install "* ]]; then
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
[[ " $* " != *" --open "* ]] || open "$app"
