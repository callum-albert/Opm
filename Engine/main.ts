/** Application entry, staged into packages/coding-agent/src/desktop/.
 * Owns SDK sessions and dispatches the upstream embedded workers and shells.
 */
import { declareWorkerHostEntry, isWorkerHostSelector, SHELL_PROCESS_SELECTOR } from "@oh-my-pi/pi-utils/worker-host";
import { installSqliteLockShim } from "@oh-my-pi/pi-natives/sqlite-locks";
import { isNativeShell, runNativeShell } from "../cli/native-shell";
import { installNetworkBootstrap, runWorkerEntrypoint } from "../desktop-worker-host";
import { runShellProcess } from "../exec/shell-process-worker";
import { storeDesktopAPIKey } from "./credentials";
import { runDesktopSmoke } from "./smoke";
import { runDesktopEngine } from "./session-host";

delete process.env.MallocStackLogging;
delete process.env.MallocStackLoggingNoCompact;

declareWorkerHostEntry();
async function start(): Promise<void> {
    const argv = process.argv.slice(2);
    if (isNativeShell(argv[0])) return runNativeShell(argv);
    if (argv[0] === SHELL_PROCESS_SELECTOR) return runShellProcess(argv.slice(1));
    // Call before the first await: upstream attaches buffering inboxes here.
    if (isWorkerHostSelector(argv[0])) {
        if (!await runWorkerEntrypoint(argv[0])) throw new Error(`Unknown embedded worker: ${argv[0]}`);
        return;
    }
    if (argv[0] === "--store-api-key") { await storeDesktopAPIKey(); return; }
    if (argv[0] === "--desktop-smoke") { await runDesktopSmoke(); return; }
    installSqliteLockShim();
    await installNetworkBootstrap();
    await runDesktopEngine();
}
start().catch(error => {
    const message = error instanceof Error ? error.message : String(error);
    process.stderr.write(`Desktop engine failed: ${message}\n`);
    process.stdout.write(JSON.stringify({ type: "engine_error", message }) + "\n");
    process.exitCode = 1;
});
