#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
project="$PWD"
repo="$project/upstream/oh-my-pi"
export PATH="$project/.build/toolchains/bun/bin:$project/.build/toolchains/cargo/bin:$PATH"
if [[ ! -f "$repo/packages/coding-agent/src/sdk.ts" ]]; then
  print -u2 'Missing upstream source. Import a source archive with scripts/import-source.py or run scripts/fetch-upstream.sh.'
  exit 1
fi
if ! command -v bun >/dev/null || ! command -v cargo >/dev/null; then
  print -u2 'Source builds require Bun >= 1.4.4 and the upstream Rust toolchain. Run scripts/bootstrap-build.sh in a network-enabled terminal.'
  exit 1
fi
export BUN_INSTALL_CACHE_DIR="$project/.build/toolchains/bun-cache"
export CARGO_HOME="${OMP_CARGO_HOME:-$project/.build/toolchains/cargo}"
export RUSTUP_HOME="${OMP_RUSTUP_HOME:-$project/.build/toolchains/rustup}"
export RUSTUP_TOOLCHAIN="$(python3 - <<'TOOLCHAIN'
import re
from pathlib import Path
text=Path('upstream/oh-my-pi/rust-toolchain.toml').read_text()
match=re.search(r'^channel\s*=\s*"([^"]+)"', text, re.M)
if not match: raise SystemExit('Missing pinned Rust toolchain')
print(match.group(1))
TOOLCHAIN
)"
python3 scripts/prepare-engine-source.py
# Frozen upstream dependencies and native Rust source; no installed omp binary.
(cd "$repo" && bun install --frozen-lockfile && bun run build:native)
(cd "$repo" && bun --cwd=packages/stats run gen:stats)
(cd "$repo" && bun --cwd=packages/collab-web run gen:export-viewer)
mkdir -p .build/engine
(cd "$repo" && bun "$project/Engine/build.ts")
codesign --force --sign - --entitlements "$repo/scripts/macos-entitlements.plist" .build/engine/omp-engine
python3 - "$repo" <<'PY'
from pathlib import Path
import subprocess,json,hashlib,sys
repo=Path(sys.argv[1]); output=Path('.build/engine')
source=json.loads(Path('upstream/source.json').read_text()) if Path('upstream/source.json').exists() else {}
if (repo/'.git').exists():
    source['revision']=subprocess.check_output(['git','-C',str(repo),'rev-parse','HEAD'],text=True).strip()
if not source.get('revision') and not source.get('snapshotSHA256'):
    raise SystemExit('Missing verifiable source provenance. Import the source snapshot first.')
manifest={'integration':'source-sdk', 'repository':'https://github.com/can1357/oh-my-pi',
          'revision':source.get('revision') or 'snapshot:'+source['snapshotSHA256'],
          'snapshotSHA256':source.get('snapshotSHA256'),
          'version':json.loads((repo/'packages/coding-agent/package.json').read_text())['version'],
          'entrypoint':'Engine/main.ts',
          'sha256':hashlib.sha256((output/'omp-engine').read_bytes()).hexdigest()}
(output/'engine-manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
PY
smoke_dir=$(mktemp -d /tmp/omp-engine-smoke.XXXXXX)
OMP_DESKTOP_ROOT="$smoke_dir" PI_NATIVES_DIR="$smoke_dir/Natives" PI_CODING_AGENT_DIR="$smoke_dir/Agent" .build/engine/omp-engine --desktop-smoke
python3 scripts/smoke-engine.py .build/engine/omp-engine
python3 scripts/test-task-metrics.py .build/engine/omp-engine
print 'Built and smoke-verified application-owned SDK engine from upstream source.'
