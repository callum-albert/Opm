#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
./scripts/build-engine.sh
./scripts/package.sh
./scripts/dmg.sh
