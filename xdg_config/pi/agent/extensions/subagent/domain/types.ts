import type { Usage } from "@earendil-works/pi-ai";
import type { ExtensionFactory, ExtensionToolContext } from "@earendil-works/pi-coding-agent";

export type Thinking = NonNullable<ExtensionToolContext["thinkingLevel"]>;

export const THINKING_LEVELS = Object.keys({
  off: true,
  minimal: true,
  low: true,
  medium: true,
  high: true,
  xhigh: true,
  max: true,
} satisfies Record<Thinking, true>) as Thinking[];

export type RoleName = "subagent" | "scout" | "oracle";

export type RunStatus = "running" | "ok" | "error" | "cancelled";

export type WriteBoundary = "writable" | "strict-readonly" | "advisory-readonly";

export interface ExecutionBoundary {
  readonly role: RoleName;
  readonly writeBoundary: WriteBoundary;
  readonly cwd: string;
}

export interface SubagentSessionMeta {
  version: 1;
  role: "subagent";
  writeBoundary: "writable" | "strict-readonly";
  originalCwd: string;
}

export interface RunRequest {
  description: string;
  task: string;
  model?: string;
  thinking?: Thinking;
  cwd?: string;
}

export interface SubagentParams extends RunRequest {
  readOnly?: boolean;
  resume?: string;
}

export interface ChildAgentSpec {
  role?: RoleName;
  label: string;
  writeBoundary: WriteBoundary;
  uiBadge?: string;
  tools: string[];
  excludeTools: string[];
  systemPrompt: string;
  extensionFactories: ExtensionFactory[];
  bindExtensions: boolean;
  extensionShutdownTimeoutMs?: number;
  sessionDir: string;
  sessionNamePrefix: string;
  promptText: string;
  resumable?: boolean;
}

export interface ThinkingEntry {
  kind: "thinking";
  id: string;
  text: string;
  truncated?: boolean;
  tokens?: number;
  status: RunStatus;
  startedAt: number;
  durationMs?: number;
}

export interface ToolCallEntry {
  kind: "tool";
  id: string;
  parentId?: string;
  parentEvicted?: boolean;
  name: string;
  argsJson: string;
  argsTruncated?: boolean;
  codeLines?: number;
  errorSummary?: string;
  status: RunStatus;
  startedAt: number;
  durationMs?: number;
}

export type TimelineEntry = ThinkingEntry | ToolCallEntry;

/** Legacy persisted activity record retained only for read-only session replay in renderer. */
export interface LegacyActivity {
  id: string;
  parentId?: string;
  kind?: "thinking";
  name: string;
  args: string;
  error?: string;
  argsTruncated?: boolean;
  codeLines?: number;
  thinkingTruncated?: boolean;
  status: RunStatus;
  startedAt: number;
  durationMs?: number;
}

export interface Details {
  status: RunStatus;
  startedAt: number;
  durationMs?: number;
  sessionFile?: string;
  sessionId?: string;
  resumed?: boolean;
  turnNumber?: number;
  resumedFromStatus?: "ok" | "error" | "cancelled";
  activity: string;
  entries: TimelineEntry[];
  omitted: number;
  running: number;
  toolCount?: number;
  usage?: Usage;
  cumulativeUsage?: Usage;
  writeBoundary?: WriteBoundary;
  uiBadge?: string;
  parentCwd?: string;
  effectiveCwd?: string;
  parentModel?: string;
  effectiveModel?: string;
  requestedThinking?: Thinking;
  effectiveThinking?: Thinking;
  /** Legacy persisted fields kept optional for session replay compatibility. */
  calls?: LegacyActivity[];
  readOnly?: boolean;
}

export interface Result {
  content: { type: "text"; text: string }[];
  details: Details;
  isError?: boolean;
  usage?: Usage;
}

export type RunnerContext = Pick<
  ExtensionToolContext,
  "cwd" | "model" | "thinkingLevel" | "isProjectTrusted"
>;
