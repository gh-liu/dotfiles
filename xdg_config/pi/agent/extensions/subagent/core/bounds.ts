export const MAX_ENTRIES = 64;
export const MAX_ARGS_CHARS = 2048;
export const MAX_ERROR_CHARS = 240;
export const MAX_ERROR_LINES = 3;
export const MAX_THINKING_BYTES = 4 * 1024;
export const MAX_HANDOFF_BYTES = 24_000;
export const MAX_ERROR_BODY_BYTES = 16_000;
export const ARGS_TRUNCATED_SUFFIX = "… [arguments shortened; see child session]";

const BOUNDED_SUFFIX = "… [shortened; see child session if available]";
const PRIORITY_ARG_KEYS = new Set([
  "path",
  "file_path",
  "command",
  "pattern",
  "offset",
  "limit",
  "toolSummary",
]);

/** Truncate text to at most `maxBytes` UTF-8 bytes without splitting Unicode code points. */
export function bounded(text: string, maxBytes: number): string {
  if (Buffer.byteLength(text, "utf8") <= maxBytes) return text;
  const limit = Math.max(0, maxBytes - Buffer.byteLength(BOUNDED_SUFFIX, "utf8"));
  let used = 0;
  let end = 0;
  for (const ch of text) {
    const len = Buffer.byteLength(ch, "utf8");
    if (used + len > limit) break;
    used += len;
    end += ch.length;
  }
  return text.slice(0, end) + BOUNDED_SUFFIX;
}

/**
 * Bound an error message while reserving UTF-8 byte budget for a diagnostic tail
 * (such as the child session path) so the tail is never clipped by a long body.
 */
export function formatBoundedError(body: string, tail?: string, maxBytes = MAX_HANDOFF_BYTES): string {
  if (!tail) return bounded(body, maxBytes);
  const combined = `${body}${tail}`;
  if (Buffer.byteLength(combined, "utf8") <= maxBytes) return combined;
  const tailBytes = Buffer.byteLength(tail, "utf8");
  if (tailBytes >= maxBytes) return bounded(combined, maxBytes);
  const bodyBudget = maxBytes - tailBytes;
  return `${bounded(body, bodyBudget)}${tail}`;
}

export function appendBoundedUtf8(
  existing: string,
  delta: string,
  maxBytes: number,
): { text: string; truncated: boolean } {
  let bytes = Buffer.byteLength(existing, "utf8");
  let next = existing;
  for (const ch of delta) {
    bytes += Buffer.byteLength(ch, "utf8");
    if (bytes > maxBytes) {
      return { text: next, truncated: true };
    }
    next += ch;
  }
  return { text: next, truncated: false };
}

export function extractToolError(result: unknown): string | undefined {
  let raw = "";
  if (typeof result === "string") {
    raw = result;
  } else if (result instanceof Error) {
    raw = result.message;
  } else if (result && typeof result === "object") {
    const obj = result as { content?: unknown; message?: unknown };
    if (Array.isArray(obj.content)) {
      raw = obj.content
        .filter((part): part is { type: "text"; text: string } =>
          Boolean(part)
          && typeof part === "object"
          && (part as { type?: unknown }).type === "text"
          && typeof (part as { text?: unknown }).text === "string",
        )
        .map((part) => part.text)
        .join("\n");
    } else if (typeof obj.message === "string") {
      raw = obj.message;
    }
  }

  const lines = raw
    .replace(/\r\n?/g, "\n")
    .split("\n")
    .map((line) => line.trimEnd())
    .filter((line) => line.trim().length > 0);
  if (lines.length === 0) return undefined;

  const limitedLines = lines.slice(0, MAX_ERROR_LINES).join("\n");
  const hadMoreLines = lines.length > MAX_ERROR_LINES;
  const chars: string[] = [];
  let clipped = false;
  for (const ch of limitedLines) {
    if (chars.length >= MAX_ERROR_CHARS) {
      clipped = true;
      break;
    }
    chars.push(ch);
  }
  const summary = chars.join("").trimEnd();
  if (!summary) return undefined;
  return clipped || hadMoreLines ? `${summary}…` : summary;
}

function fitJsonString(value: string, suffix: string, maxJsonLen: number): string {
  if (value.length <= maxJsonLen && JSON.stringify(value).length <= maxJsonLen) return value;
  const suffixJsonLen = JSON.stringify(suffix).length;
  const maxPrefixChars = maxJsonLen - suffixJsonLen;
  if (maxPrefixChars <= 0) return "";

  const chars: string[] = [];
  for (const ch of value) {
    chars.push(ch);
    if (chars.length >= maxPrefixChars) break;
  }

  let lo = 0;
  let hi = chars.length;
  while (lo < hi) {
    const mid = Math.ceil((lo + hi) / 2);
    const candidate = `${chars.slice(0, mid).join("")}${suffix}`;
    if (JSON.stringify(candidate).length <= maxJsonLen) lo = mid;
    else hi = mid - 1;
  }
  return `${chars.slice(0, lo).join("")}${suffix}`;
}

export function serializeToolArgs(rawArgs: unknown): {
  argsJson: string;
  truncated: boolean;
  codeLines?: number;
} {
  const codeLines = rawArgs
    && typeof rawArgs === "object"
    && !Array.isArray(rawArgs)
    && typeof (rawArgs as Record<string, unknown>).code === "string"
    ? (rawArgs as Record<string, unknown>).code === ""
      ? 0
      : ((rawArgs as Record<string, unknown>).code as string).split(/\r?\n/).length
    : undefined;

  const raw = JSON.stringify(rawArgs) ?? "";
  if (raw.length <= MAX_ARGS_CHARS) {
    return { argsJson: raw, truncated: false, codeLines };
  }

  // Preserve valid JSON and high-signal fields (path, command, pattern, etc.) within MAX_ARGS_CHARS.
  if (rawArgs && typeof rawArgs === "object" && !Array.isArray(rawArgs)) {
    const obj = rawArgs as Record<string, unknown>;
    const compact: Record<string, unknown> = {};
    let currentLen = 2; // "{}"
    let hasKeys = false;

    const trySet = (key: string, value: unknown, valueBudget: number): boolean => {
      const keyOverhead = JSON.stringify(key).length + 1 + (hasKeys ? 1 : 0);
      const maxValJson = Math.min(valueBudget, MAX_ARGS_CHARS - currentLen - keyOverhead);
      if (maxValJson < 2) return false;

      let nextVal: unknown = value;
      if (typeof value === "string") {
        nextVal = fitJsonString(value, ARGS_TRUNCATED_SUFFIX, maxValJson);
      } else {
        const serialized = JSON.stringify(value);
        if (serialized === undefined) return false;
        if (serialized.length > maxValJson) {
          nextVal = fitJsonString(serialized, ARGS_TRUNCATED_SUFFIX, maxValJson);
        }
      }

      const nextSerialized = JSON.stringify(nextVal);
      if (nextSerialized === undefined || currentLen + keyOverhead + nextSerialized.length > MAX_ARGS_CHARS) {
        return false;
      }
      compact[key] = nextVal;
      currentLen += keyOverhead + nextSerialized.length;
      hasKeys = true;
      return true;
    };

    for (const [k, v] of Object.entries(obj)) {
      if (PRIORITY_ARG_KEYS.has(k)) trySet(k, v, 512);
    }

    const otherEntries = Object.entries(obj).filter(([k]) => !PRIORITY_ARG_KEYS.has(k));
    for (let i = 0; i < otherEntries.length; i++) {
      const [k, v] = otherEntries[i];
      const remaining = otherEntries.length - i;
      trySet(k, v, Math.floor((MAX_ARGS_CHARS - currentLen) / remaining));
    }

    const candidate = JSON.stringify(compact);
    if (candidate.length <= MAX_ARGS_CHARS && hasKeys) {
      return { argsJson: candidate, truncated: true, codeLines };
    }
  }

  return {
    argsJson: `${raw.slice(0, Math.max(0, MAX_ARGS_CHARS - ARGS_TRUNCATED_SUFFIX.length))}${ARGS_TRUNCATED_SUFFIX}`,
    truncated: true,
    codeLines,
  };
}
