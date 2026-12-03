#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p upstream
if [[ -d upstream/oh-my-pi/.git ]]; then
  git -C upstream/oh-my-pi fetch --depth 1 origin main
else
  # Ignore machine-wide HTTPS-to-SSH rewriting; do not modify user configuration.
  GIT_CONFIG_GLOBAL=/dev/null git clone --depth 1 https://github.com/can1357/oh-my-pi.git upstream/oh-my-pi
fi
git -C upstream/oh-my-pi rev-parse HEAD > upstream/REVISION
