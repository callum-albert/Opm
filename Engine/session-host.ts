import { parseArgs } from "node:util";
import * as fs from "node:fs/promises";
import * as path from "node:path";
import { createAgentSession, Settings } from "../sdk";
import { SessionManager } from "../session/session-manager";
import { runRpcMode } from "../modes/rpc/rpc-mode";

export async function runDesktopEngine(): Promise<never> {
const { values } = parseArgs({
  args: process.argv.slice(2), strict: true,
  options: {
    workspace: { type: "string" }, session: { type: "string" },
    model: { type: "string" }, approval: { type: "string", default: "write" },
    plan: { type: "boolean", default: false },
  },
});

  if (!values.workspace) throw new Error("Missing desktop workspace");
  const cwd = path.resolve(values.workspace);
  const agentDir = process.env.PI_CODING_AGENT_DIR;
  if (!agentDir) throw new Error("Desktop engine requires its own data directory");
  const approval = values.approval ?? "write";
  if (!["always-ask", "always-ask-cached", "write", "yolo"].includes(approval)) {
    throw new Error("Invalid desktop approval policy");
  }
  process.chdir(cwd);
  await fs.mkdir(agentDir, { recursive: true, mode: 0o700 });
  const settings = await Settings.init({ cwd, agentDir, overrides: { "tools.approvalMode": approval } });
  const sessionManager = values.session
    ? await SessionManager.open(path.resolve(values.session), undefined, undefined, { initialCwd: cwd, throwIfMissing: true })
    : SessionManager.create(cwd);
  // Desktop indexes advertise resumable paths immediately, including empty chats.
  await sessionManager.ensureOnDisk();
  const result = await createAgentSession({
    cwd, agentDir, settings, sessionManager, hasUI: true, interactivePrompts: true, allowSessionModelFallback: false,
    modelPattern: values.model,
    autoApprove: approval === "yolo",
    ...(values.plan ? {
      toolNames: ["read", "grep", "glob", "find", "web_search", "lsp"],
      restrictToolNames: true, lspReadOnly: true, enableMCP: false,
      disableExtensionDiscovery: true,
    } : {}),
  });
  // Preserve upstream tool approvals, ask/forms, MCP lifecycle and child-agent events.
  // Only the transport is reused; the session above is owned by this application.
  return runRpcMode(result.session, {
    setToolUIContext: result.setToolUIContext,
    headless: false,
    subagentEventBus: result.subagentEventBus,
    mcpManager: result.mcpManager,
  });
}
