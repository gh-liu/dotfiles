import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { subagent } from "./tools/subagent.ts";
import { scout } from "./tools/scout.ts";
import { oracle } from "./tools/oracle.ts";
import { configureRoleIcons } from "./ui/role-icons.ts";
import { registerSubagentWidget } from "./ui/widget.ts";

export { subagent, scout, oracle, registerSubagentWidget };

export default function (pi: ExtensionAPI) {
  pi.registerTool(scout);
  pi.registerTool(oracle);
  pi.registerTool(subagent);
  pi.on("session_start", () => configureRoleIcons(pi));
  registerSubagentWidget(pi);
}
