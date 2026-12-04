import type { ExtensionContext, ExtensionFactory } from "../extensibility/extensions/types";
import type { Settings } from "../config/settings";
import { describeModelCompactionPoint } from "../session/model-compaction-threshold";

/** Desktop presentation only: usage stays out of the model's conversation. */
export function taskMetricsExtension(readUsage: () => unknown, settings: Settings): ExtensionFactory {
  return pi => {
    const publish = (_event: unknown, ctx: ExtensionContext) => {
      ctx.ui.setStatus("omp.task-metrics", JSON.stringify({
        usage: readUsage(),
        context: ctx.getContextUsage(),
        contextWindow: ctx.model?.contextWindow,
        compaction: ctx.model ? describeModelCompactionPoint(settings, ctx.model) : undefined,
      }));
    };
    pi.on("session_start", publish);
    pi.on("session_switch", publish);
    pi.on("session_clear", publish);
    pi.on("session_branch", publish);
    pi.on("session_tree", publish);
    pi.on("session_compact", publish);
    pi.on("before_agent_start", publish);
    pi.on("agent_end", publish);
    pi.on("session_stop", publish);
    pi.on("auto_compaction_end", publish);
  };
}
