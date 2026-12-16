import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { subagent } from "./tools/subagent.ts";
import { worker } from "./tools/worker.ts";
import { scout } from "./tools/scout.ts";
import { oracle } from "./tools/oracle.ts";
import { registerSubagentWidget } from "./ui/widget.ts";

export { subagent, worker, scout, oracle, registerSubagentWidget };

export default function (pi: ExtensionAPI) {
  pi.registerTool(worker);
  pi.registerTool(scout);
  pi.registerTool(oracle);
  pi.registerTool(subagent);
  registerSubagentWidget(pi);
}
