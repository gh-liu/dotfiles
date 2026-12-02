import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { subagent } from "./tools/subagent.ts";
import { oracle } from "./tools/oracle.ts";

export { subagent, oracle };

export default function (pi: ExtensionAPI) {
  pi.registerTool(subagent);
  pi.registerTool(oracle);
}
