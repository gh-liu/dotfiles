import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { subagent } from "./tools/subagent.ts";
import { oracle } from "./tools/oracle.ts";
import { explorer } from "./tools/explorer.ts";
import { registerSubagentWidget } from "./ui/widget.ts";

export { subagent, oracle, explorer, registerSubagentWidget };

export default function (pi: ExtensionAPI) {
  pi.registerTool(subagent);
  pi.registerTool(oracle);
  pi.registerTool(explorer);
  registerSubagentWidget(pi);
}
