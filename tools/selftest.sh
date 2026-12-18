#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
if [[ -z "${APP_BINARY:-}" ]]; then
  ./build.sh --debug
  APP_BINARY="$PWD/.build/Nivo.app/Contents/MacOS/Nivo"
fi
mkdir -p .build
temp="$(mktemp -d "$PWD/.build/selftest.XXXXXX")"
trap 'rm -rf "$temp"' EXIT
# Reading SMAppService.mainApp.status in a second copy can redirect the login
# item to that copy. Give the UI tests their own identity and leave the signed
# release bundle and the user's login item alone.
bundle="${APP_BINARY:h:h:h}"
if [[ "$bundle" == *.app && -f "$bundle/Contents/Info.plist" ]]; then
  isolated="$temp/Nivo.app"
  ditto "$bundle" "$isolated"
  plutil -replace CFBundleIdentifier -string app.nivo.launcher.SelfTest "$isolated/Contents/Info.plist"
  codesign -fs - "$isolated"
  codesign --verify --strict "$isolated"
  APP_BINARY="$isolated/Contents/MacOS/${APP_BINARY:t}"
fi
probe="$temp/NivoProbe.app/Contents"
mkdir -p "$probe/MacOS"
cat > "$probe/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.nivo.launcher.Probe</string>
<key>CFBundleExecutable</key><string>NivoProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
xcrun swiftc tools/probe.swift -o "$probe/MacOS/NivoProbe"
codesign -fs - "$temp/NivoProbe.app"
NIVO_TEST_PROBE="$temp" "$APP_BINARY" --selftest
