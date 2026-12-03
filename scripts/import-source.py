#!/usr/bin/env python3
"""Import a Git checkout or source archive without inventing a Git revision."""
import hashlib
import json
import shutil
import subprocess
import sys
from pathlib import Path

project = Path(__file__).resolve().parent.parent
source = Path(sys.argv[1]).resolve()
destination = project / 'upstream/oh-my-pi'
required = source / 'packages/coding-agent/src/sdk.ts'
if not required.is_file():
    raise SystemExit('Not an oh-my-pi source tree: packages/coding-agent/src/sdk.ts is missing')
ignored = {'.git', 'node_modules', 'target', 'bazel-out', 'bazel-bin', 'bazel-testlogs', '.DS_Store'}
fingerprint = hashlib.sha256()
count = 0
for path in sorted(source.rglob('*')):
    relative = path.relative_to(source)
    if any(part in ignored for part in relative.parts) or not path.is_file():
        continue
    fingerprint.update(relative.as_posix().encode() + b'\0')
    fingerprint.update(hashlib.sha256(path.read_bytes()).digest())
    count += 1
revision = None
if (source / '.git').exists():
    result = subprocess.run(['git', '-C', str(source), 'rev-parse', 'HEAD'], capture_output=True, text=True)
    if result.returncode == 0:
        revision = result.stdout.strip()
if source != destination:
    if destination.exists():
        # Only replace an unchanged imported tree; protect local build work.
        metadata = project / 'upstream/source.json'
        if metadata.exists() and json.loads(metadata.read_text()).get('snapshotSHA256') != fingerprint.hexdigest():
            raise SystemExit('A different source snapshot is already imported; preserve it before importing another.')
    shutil.copytree(source, destination, dirs_exist_ok=True, ignore=shutil.ignore_patterns(*ignored))
metadata = {
    'repository': 'https://github.com/can1357/oh-my-pi',
    'importedFrom': str(source),
    'version': json.loads((source / 'packages/coding-agent/package.json').read_text())['version'],
    'revision': revision,
    'snapshotSHA256': fingerprint.hexdigest(),
    'fileCount': count,
}
(project / 'upstream/source.json').write_text(json.dumps(metadata, indent=2) + '\n')
print(f'Imported {count} source files; snapshot SHA-256 {fingerprint.hexdigest()}')
