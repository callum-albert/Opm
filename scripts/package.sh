#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/ModuleCache"
python3 - <<'VERIFY'
from pathlib import Path
import hashlib,json
binary=Path('.build/engine/omp-engine')
manifest=json.loads(Path('.build/engine/engine-manifest.json').read_text())
if manifest.get('integration') != 'source-sdk' or hashlib.sha256(binary.read_bytes()).hexdigest() != manifest.get('sha256'):
    raise SystemExit('The source SDK engine is missing or its integrity check failed; run scripts/build-engine.sh')
VERIFY
swift build -c release -debug-info-format none --disable-sandbox
bin_dir=$(swift build -c release --show-bin-path --disable-sandbox)
stage=$(mktemp -d /tmp/omp-package.XXXXXX)
app="$stage/OMP.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
cp "$bin_dir/OMP" "$app/Contents/MacOS/OMP"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns .build/engine/engine-manifest.json "$app/Contents/Resources/"
cp .build/engine/omp-engine "$app/Contents/Helpers/omp-engine"
if [[ -d "$bin_dir/SwiftMath_SwiftMath.bundle" ]]; then cp -R "$bin_dir/SwiftMath_SwiftMath.bundle" "$app/Contents/Resources/"; fi
cp upstream/oh-my-pi/LICENSE "$app/Contents/Resources/OMP-LICENSE.txt"
if [[ -f upstream/oh-my-pi/packages/coding-agent/THIRD-PARTY-NOTICES.txt ]]; then
  cp upstream/oh-my-pi/packages/coding-agent/THIRD-PARTY-NOTICES.txt "$app/Contents/Resources/"
fi
codesign --verify --strict "$app/Contents/Helpers/omp-engine"
sign_identity="${OMP_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(.*\)"/\1/p' | head -n 1)}"
if [[ -n "$sign_identity" ]]; then
  print "Signing with: $sign_identity"
  codesign --force --sign "$sign_identity" "$app"
else
  print -u2 "warning: no code signing identity; ad-hoc signing loses folder permissions after rebuilds"
  codesign --force --sign - "$app"
fi
codesign --verify --deep --strict "$app"
mkdir -p dist
# Never keep a browsable .app in dist: Spotlight indexes it and the Applications
# grid then shows a second OMP beside the copy installed in /Applications.
touch dist/.metadata_never_index
rm -rf dist/OMP.app
ditto -c -k --norsrc --keepParent "$app" dist/OMP-macOS-arm64.zip
print "Built source-integrated application: $PWD/dist/OMP-macOS-arm64.zip"
