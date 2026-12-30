import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { subagent } from "./interfaces/tools/subagent.ts";
import { scout } from "./interfaces/tools/scout.ts";
import { oracle } from "./interfaces/tools/oracle.ts";
import { configureRoleIcons } from "./interfaces/ui/role-icons.ts";
import { registerSubagentWidget } from "./interfaces/ui/widget.ts";

export { subagent, scout, oracle, registerSubagentWidget };

export default function (pi: ExtensionAPI) {
  pi.registerTool(scout);
  pi.registerTool(oracle);
  pi.registerTool(subagent);
  pi.on("session_start", () => configureRoleIcons(pi));
  registerSubagentWidget(pi);
}
