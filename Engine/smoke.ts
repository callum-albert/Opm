import { smokeTestJsEvalWorker } from "../eval/js/context-manager";
import { smokeTestSubagentWorker } from "../thread/subagent-worker";

/** Exercise the actual bundled worker graph; requires no model account or inference. */
export async function runDesktopSmoke(): Promise<void> {
    await smokeTestSubagentWorker();
    await smokeTestJsEvalWorker();
    process.stdout.write(JSON.stringify({ type: "desktop_smoke", success: true, checked: ["subagent-worker", "js-eval-subprocess"] }) + "\n");
}
