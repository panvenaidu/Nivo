#!/bin/zsh
# Requires Xcode and dmgbuild on PATH. No change to the installed app.
set -euo pipefail
cd "${0:A:h:h}"
command -v dmgbuild >/dev/null || { echo "Install dmgbuild 1.6.7 to package Nivo." >&2; exit 1; }

NIVO_BUNDLE_ID=app.nivo.launcher ./build.sh --universal
mkdir -p .build/dmg
xcrun swift -swift-version 6 tools/dmg/background.swift
image="$PWD/.build/dmg/Nivo.dmg"
dmgbuild -s tools/dmg/settings.py Nivo "$image"
hdiutil verify "$image" -quiet

# Check the actual disk image, including any metadata added by Finder tools.
mount_dir=$(mktemp -d)
trap 'rmdir "$mount_dir" 2>/dev/null || true' EXIT
hdiutil attach -nobrowse -noautoopen -readonly -mountpoint "$mount_dir" "$image" -quiet
trap 'hdiutil detach "$mount_dir" -quiet && { rmdir "$mount_dir" 2>/dev/null || true; }' EXIT
[[ "$(readlink "$mount_dir/Applications")" == /Applications ]]
app="$mount_dir/Nivo.app"
[[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == app.nivo.launcher ]]
for cpu in arm64 x86_64; do
  lipo "$app/Contents/MacOS/Nivo" -verify_arch "$cpu"
done
codesign --verify --all-architectures --strict --deep "$app"
if LC_ALL=C grep -aFq "$HOME/" "$app/Contents/MacOS/Nivo"; then
  echo "Build path found in the release executable." >&2
  exit 1
fi
shasum -a 256 "$image"
