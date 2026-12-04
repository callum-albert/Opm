#!/usr/bin/env python3
"""Share upstream's existing worker dispatcher between its CLI and the SDK host.

Compiled Bun workers re-enter one executable. Importing the whole CLI would
execute its command loop, while leaving SDK fallbacks untouched loads raw TS
paths that do not exist in the shipped App. Move the dispatcher once, preserving
its synchronous message inbox and subprocess cleanup behavior.
"""
import re
from pathlib import Path

project = Path(__file__).resolve().parent.parent
root = project / 'upstream/oh-my-pi/packages/coding-agent/src'
cli = root / 'cli.ts'
shared = root / 'desktop-worker-host.ts'
text = cli.read_text()
marker = 'import { installNetworkBootstrap, runWorkerEntrypoint } from "./desktop-worker-host";'
if marker not in text:
    def take(start, end):
        a = text.index(start)
        return text[a:text.index(end, a)]
    parent_port = take('function getWorkerParentPort()', '/**\n * Start the speculative first frame')
    network = take('async function installNetworkBootstrap()', '/**\n * Lazily load the help module') if '/**\n * Lazily load the help module' in text else take('async function installNetworkBootstrap()', '/**\n * Root help') if '/**\n * Root help' in text else None
    if network is None:
        match = re.search(r'async function installNetworkBootstrap\(\): Promise<void> \{.*?\n\}', text, re.S)
        if not match:
            raise SystemExit('Unsupported upstream network bootstrap; inspect source before preparing')
        network = match.group(0) + '\n\n'
    workers = take('const TINY_WORKER_ARG = ', '/** Resolved top-level command name')
    imports = '''import type * as WorkerThreads from "node:worker_threads";
import type { MessagePort } from "node:worker_threads";
import type * as Postmortem from "@oh-my-pi/pi-utils/postmortem";
import { installWorkerInbox } from "@oh-my-pi/pi-utils/worker-host";
import {
    AUTO_UPDATE_WORKER_ARG, COMPUTER_WORKER_ARG, PARENT_WATCHDOG_WORKER_ARG,
    STATS_ACTIVITY_WORKER_ARG, SUBAGENT_WORKER_ARG, TRANSCRIPT_INDEX_WORKER_ARG,
} from "./cli/worker-selectors";
import { DAEMON_WORKER_ARG } from "./daemon/protocol";
import { MNEMOPI_EMBED_WORKER_ARG } from "./mnemopi/embed-protocol";
import type * as JsProcessEntry from "./eval/js/process-entry";
import type { WorkerInbound as JsWorkerInbound, WorkerOutbound as JsWorkerOutbound } from "./eval/js/worker-protocol";
import { startParentWatchdog } from "./subprocess/parent-watchdog";

'''
    moved = imports + parent_port + network.replace('async function installNetworkBootstrap', 'export async function installNetworkBootstrap', 1) + workers.replace('async function runWorkerEntrypoint', 'export async function runWorkerEntrypoint', 1)
    for part in [parent_port, network, workers]:
        text = text.replace(part, '', 1)
    for line in [
        'import type * as WorkerThreads from "node:worker_threads";\n',
        'import type { MessagePort } from "node:worker_threads";\n',
        'import { DAEMON_WORKER_ARG } from "./daemon/protocol";\n',
        'import { MNEMOPI_EMBED_WORKER_ARG } from "./mnemopi/embed-protocol";\n',
        'import type * as JsProcessEntry from "./eval/js/process-entry";\n',
        'import type { WorkerInbound as JsWorkerInbound, WorkerOutbound as JsWorkerOutbound } from "./eval/js/worker-protocol";\n',
        'import { startParentWatchdog } from "./subprocess/parent-watchdog";\n',
        '\tinstallWorkerInbox,\n',
    ]:
        text = text.replace(line, '', 1)
    text = re.sub(r'import \{\n\tAUTO_UPDATE_WORKER_ARG,.*?\} from "\./cli/worker-selectors";\n', '', text, count=1, flags=re.S)
    shared.write_text(moved)
    text = text.replace('import type { CliConfig, CommandMetadata }', marker + '\nimport type { CliConfig, CommandMetadata }', 1)
    cli.write_text(text)
# NAPI validates identity while publishing large artifacts. File Provider can
# mutate metadata in Documents during that read, even after Rust succeeded.
# Keep transaction staging on the system temp volume; publish the finished
# addon through upstream's existing installBinary only after validation.
bindings_path = root.parents[1] / 'natives/scripts/build-bindings.ts'
bindings = bindings_path.read_text()
old_staging = 'await fs.mkdir(path.join(nativeDir, ".build"), { recursive: true });\nconst buildOutputDir = await fs.mkdtemp(path.join(nativeDir, ".build", `${process.platform}-${process.arch}-local-`));'
new_staging = 'const buildOutputDir = await fs.mkdtemp(path.join(os.tmpdir(), `omp-natives-${process.platform}-${process.arch}-local-`));'
if old_staging in bindings:
    bindings = bindings.replace('import * as path from "node:path";', 'import * as path from "node:path";\nimport * as os from "node:os";', 1)
    bindings_path.write_text(bindings.replace(old_staging, new_staging, 1))
elif new_staging not in bindings:
    raise SystemExit('Unsupported native artifact staging layout')
# Keep all SDK-managed caches/logs under the application's own data root.
dirs_path = root.parents[1] / 'utils/src/dirs.ts'
dirs = dirs_path.read_text()
original_root = 'export function getBaseConfigRoot(): string {\n\treturn path.join(os.homedir(), getConfigDirName());\n}'
desktop_root = 'export function getBaseConfigRoot(): string {\n\tconst desktopRoot = process.env.OMP_DESKTOP_ROOT?.trim();\n\treturn desktopRoot ? path.resolve(desktopRoot) : path.join(os.homedir(), getConfigDirName());\n}'
if original_root in dirs:
    dirs_path.write_text(dirs.replace(original_root, desktop_root, 1))
elif desktop_root not in dirs:
    raise SystemExit('Unsupported upstream config root resolver')
# Upstream snapshot has a structural type mismatch at its template boundary.
notice_path = root / 'session/session-move-notice.ts'
notice = notice_path.read_text()
notice_path.write_text(notice.replace('prompt.render(moveNoticeTemplate, details)', 'prompt.render(moveNoticeTemplate, { ...details })'))
(root / 'desktop').mkdir(exist_ok=True)
for filename in ['main.ts', 'session-host.ts', 'smoke.ts', 'credentials.ts', 'task-metrics.ts']:
    (root / 'desktop' / filename).write_bytes((project / 'Engine' / filename).read_bytes())
print('Prepared source SDK host and shared upstream worker dispatcher')
