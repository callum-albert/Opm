#!/bin/zsh
# Downloads build toolchains into this project. Requires actual terminal network access.
set -euo pipefail
cd "${0:A:h:h}"
project="$PWD"
mkdir -p .build/toolchains
export BUN_INSTALL="$project/.build/toolchains/bun"
export CARGO_HOME="$project/.build/toolchains/cargo"
export RUSTUP_HOME="$project/.build/toolchains/rustup"
export PATH="$BUN_INSTALL/bin:$CARGO_HOME/bin:$PATH"
if ! command -v brew >/dev/null; then
  print -u2 'This machine needs Homebrew to install cmake, ninja and pkgconf.'
  exit 1
fi
build_packages=()
command -v cmake >/dev/null || build_packages+=(cmake)
command -v ninja >/dev/null || build_packages+=(ninja)
command -v pkg-config >/dev/null || build_packages+=(pkgconf)
if (( ${#build_packages} )); then brew install "${build_packages[@]}"; fi
if [[ ! -x "$BUN_INSTALL/bin/bun" ]]; then
  case "$(uname -m)" in
    arm64) bun_platform=darwin-aarch64 ;;
    x86_64) bun_platform=darwin-x64 ;;
    *) print -u2 'Unsupported build architecture'; exit 1 ;;
  esac
  curl --fail --location --retry 2 "https://github.com/oven-sh/bun/releases/download/bun-v1.4.4/bun-${bun_platform}.zip" -o .build/toolchains/bun.zip
  unzip -qo .build/toolchains/bun.zip -d .build/toolchains/bun-download
  mkdir -p "$BUN_INSTALL/bin"
  cp ".build/toolchains/bun-download/bun-${bun_platform}/bun" "$BUN_INSTALL/bin/bun"
  chmod +x "$BUN_INSTALL/bin/bun"
fi
if [[ ! -x "$CARGO_HOME/bin/rustup" ]]; then
  curl --fail --location --retry 2 https://sh.rustup.rs -o .build/toolchains/install-rustup.sh
  sh .build/toolchains/install-rustup.sh -y --no-modify-path --profile minimal --default-toolchain none
fi
toolchain=$(python3 - <<'PY'
import re
from pathlib import Path
text=Path('upstream/oh-my-pi/rust-toolchain.toml').read_text()
match=re.search(r'^channel\s*=\s*"([^"]+)"', text, re.M)
if not match: raise SystemExit('Missing upstream Rust toolchain channel')
print(match.group(1))
PY
)
rustup toolchain install "$toolchain" --profile minimal
export RUSTUP_TOOLCHAIN="$toolchain"
export BUN_INSTALL_CACHE_DIR="$project/.build/toolchains/bun-cache"
python3 scripts/prepare-engine-source.py
cd "$project/upstream/oh-my-pi"
bun install --frozen-lockfile
cargo fetch --locked
bun run build:native
bun --cwd=packages/stats run gen:stats
bun --cwd=packages/collab-web run gen:export-viewer
bun --cwd=packages/browser-relay run gen:embedded
print 'All source dependencies and native modules are prepared. Return to the desktop project and run ./scripts/build.sh.'
