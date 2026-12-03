#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
stage=$(mktemp -d /tmp/omp-dmg.XXXXXX)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/root" dist
# Keep build artifacts out of Spotlight so no extra OMP icon is registered.
touch dist/.metadata_never_index
ditto -x -k dist/OMP-macOS-arm64.zip "$stage/root"
codesign --verify --deep --strict "$stage/root/OMP.app"
ln -s /Applications "$stage/root/Applications"
# Build the HFS+ filesystem without attaching a virtual device, then wrap it
# as a compressed UDIF. This also works without Disk Arbitration access.
hdiutil makehybrid -hfs -hfs-volume-name OMP -hfs-openfolder "$stage/root" -o "$stage/source.dmg" "$stage/root" -ov
hdiutil convert "$stage/source.dmg" -format UDZO -o dist/OMP-macOS-arm64.dmg -ov
hdiutil verify dist/OMP-macOS-arm64.dmg
shasum -a 256 dist/OMP-macOS-arm64.dmg > dist/OMP-macOS-arm64.dmg.sha256
print "Created: $PWD/dist/OMP-macOS-arm64.dmg"
