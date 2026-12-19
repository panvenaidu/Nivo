#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
umask 077
./build.sh --selftest
app="$PWD/.build/Verification/Nivo.app"
[[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == app.nivo.launcher.SelfTest ]]
codesign --verify --strict "$app"
temp="$(mktemp -d "$PWD/.build/selftest.XXXXXX")"
trap 'rm -rf "$temp"' EXIT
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
NIVO_TEST_PROBE="$temp" "$app/Contents/MacOS/Nivo"
