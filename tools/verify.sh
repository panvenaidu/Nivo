#!/bin/zsh
# Run local checks against the built release app. Quit the normal app first.
set -euo pipefail
cd "${0:A:h:h}"
swift test
tools/grid-lint.sh
./build.sh
export APP_BINARY="$PWD/.build/Nivo.app/Contents/MacOS/Nivo"
export APP_SNAPSHOT="${APP_SNAPSHOT:-$PWD/shots}"
tools/selftest.sh
