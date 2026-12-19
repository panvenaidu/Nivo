#!/bin/zsh
# Verify the production build and use a separate bundle for UI checks.
set -euo pipefail
cd "${0:A:h:h}"
swift test
tools/grid-lint.sh
./build.sh
export APP_SNAPSHOT="${APP_SNAPSHOT:-$PWD/shots}"
tools/selftest.sh
