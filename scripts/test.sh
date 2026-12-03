#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/ModuleCache"
developer_dir=$(xcode-select -p)
plugin="$developer_dir/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
if [[ -f "$plugin" ]]; then
  swift test --disable-sandbox --disable-xctest -Xswiftc -load-plugin-library -Xswiftc "$plugin" "$@"
else
  swift test --disable-sandbox --disable-xctest "$@"
fi
