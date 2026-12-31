interface Token {
  type: "comment" | "string" | "template" | "regex" | "ident" | "number" | "punct" | "eof";
  value: string;
  hadNewlineBefore: boolean;
}

const REGEX_PRECEDING_KEYWORDS = new Set([
  "return",
  "throw",
  "case",
  "delete",
  "void",
  "typeof",
  "yield",
  "await",
  "in",
  "instanceof",
  "new",
  "of",
  "else",
  "do",
]);

const SPACE_AFTER_KEYWORDS = new Set([
  "if",
  "for",
  "while",
  "switch",
  "catch",
  "with",
]);

const BINARY_OPS = new Set([
  "=",
  "==",
  "===",
  "!=",
  "!==",
  "<",
  ">",
  "<=",
  ">=",
  "&&",
  "||",
  "??",
  "=>",
  "+=",
  "-=",
  "*=",
  "/=",
  "%=",
  "&=",
  "|=",
  "^=",
  "&&=",
  "||=",
  "??=",
  "**=",
  "<<=",
  ">>=",
  ">>>=",
  "<<",
  ">>",
  ">>>",
  "**",
  "*",
  "/",
  "%",
  "&",
  "|",
  "^",
]);

const NON_UNARY_PREV_TYPES = new Set<Token["type"]>(["ident", "number", "string", "template", "regex"]);
const NON_UNARY_PREV_PUNCT = new Set([")", "]", "}", "++", "--"]);

const MULTI_CHAR_PUNCTS = [
  ">>>=",
  "===",
  "!==",
  ">>>",
  ">>=",
  "<<=",
  "**=",
  "&&=",
  "||=",
  "??=",
  "...",
  "==",
  "!=",
  "<=",
  ">=",
  "&&",
  "||",
  "??",
  "<<",
  ">>",
  "**",
  "++",
  "--",
  "+=",
  "-=",
  "*=",
  "/=",
  "%=",
  "&=",
  "|=",
  "^=",
  "=>",
  "?.",
];

const INDENT = "  ";
const DEFAULT_MAX_LINE_WIDTH = 78;

function isIdentStart(ch: string): boolean {
  return /[A-Za-z_$]/.test(ch);
}

function isIdentPart(ch: string): boolean {
  return /[A-Za-z0-9_$]/.test(ch);
}

function canStartRegex(prev: Token | undefined): boolean {
  if (!prev) return true;
  if (prev.type === "comment") return true;
  if (prev.type === "ident") return REGEX_PRECEDING_KEYWORDS.has(prev.value);
  if (prev.type === "punct") {
    return !NON_UNARY_PREV_PUNCT.has(prev.value);
  }
  return false;
}

function isBinaryPosition(prev: Token | undefined): boolean {
  if (!prev) return false;
  if (prev.type === "ident" && REGEX_PRECEDING_KEYWORDS.has(prev.value)) return false;
  if (NON_UNARY_PREV_TYPES.has(prev.type)) return true;
  return prev.type === "punct" && NON_UNARY_PREV_PUNCT.has(prev.value);
}

function readQuoted(src: string, start: number, quote: string): number {
  let i = start + 1;
  while (i < src.length) {
    const ch = src[i];
    if (ch === "\\") {
      i += 2;
      continue;
    }
    if (ch === quote) return i + 1;
    i++;
  }
  return src.length;
}

function readTemplate(src: string, start: number): number {
  let i = start + 1;
  let exprDepth = 0;
  while (i < src.length) {
    const ch = src[i];
    if (ch === "\\") {
      i += 2;
      continue;
    }
    if (exprDepth === 0) {
      if (ch === "`") return i + 1;
      if (ch === "$" && src[i + 1] === "{") {
        exprDepth = 1;
        i += 2;
        continue;
      }
    } else {
      if (ch === "'" || ch === "\"") {
        i = readQuoted(src, i, ch);
        continue;
      }
      if (ch === "`") {
        i = readTemplate(src, i);
        continue;
      }
      if (ch === "{") exprDepth++;
      else if (ch === "}") exprDepth--;
    }
    i++;
  }
  return src.length;
}

function readRegex(src: string, start: number): number | undefined {
  let i = start + 1;
  let inClass = false;
  while (i < src.length) {
    const ch = src[i];
    if (ch === "\\") {
      i += 2;
      continue;
    }
    if (ch === "\n" || ch === "\r") return undefined;
    if (ch === "[") inClass = true;
    else if (ch === "]") inClass = false;
    else if (ch === "/" && !inClass) {
      i++;
      while (i < src.length && /[a-z]/i.test(src[i])) i++;
      return i;
    }
    i++;
  }
  return undefined;
}

function tokenize(src: string): Token[] {
  const tokens: Token[] = [];
  let i = 0;
  let hadNewline = false;
  let lastSignificant: Token | undefined;

  const push = (type: Token["type"], value: string) => {
    const tok: Token = { type, value, hadNewlineBefore: hadNewline };
    tokens.push(tok);
    if (type !== "comment") lastSignificant = tok;
    hadNewline = false;
  };

  while (i < src.length) {
    const ch = src[i];
    if (ch === " " || ch === "\t" || ch === "\f" || ch === "\v") {
      i++;
      continue;
    }
    if (ch === "\n" || ch === "\r") {
      hadNewline = true;
      i++;
      continue;
    }
    if (ch === "/" && src[i + 1] === "/") {
      const end = src.indexOf("\n", i + 2);
      const stop = end === -1 ? src.length : end;
      push("comment", src.slice(i, stop));
      i = stop;
      continue;
    }
    if (ch === "/" && src[i + 1] === "*") {
      const end = src.indexOf("*/", i + 2);
      const stop = end === -1 ? src.length : end + 2;
      push("comment", src.slice(i, stop));
      i = stop;
      continue;
    }
    if (ch === "'" || ch === "\"") {
      const end = readQuoted(src, i, ch);
      push("string", src.slice(i, end));
      i = end;
      continue;
    }
    if (ch === "`") {
      const end = readTemplate(src, i);
      push("template", src.slice(i, end));
      i = end;
      continue;
    }
    if (ch === "/" && canStartRegex(lastSignificant)) {
      const end = readRegex(src, i);
      if (end !== undefined) {
        push("regex", src.slice(i, end));
        i = end;
        continue;
      }
    }
    if (/[0-9]/.test(ch)) {
      let end = i + 1;
      while (end < src.length && /[0-9A-Za-z_.]/.test(src[end])) end++;
      if ((src[end] === "+" || src[end] === "-") && /[eE]/.test(src[end - 1])) {
        end++;
        while (end < src.length && /[0-9_]/.test(src[end])) end++;
      }
      push("number", src.slice(i, end));
      i = end;
      continue;
    }
    if (isIdentStart(ch)) {
      let end = i + 1;
      while (end < src.length && isIdentPart(src[end])) end++;
      push("ident", src.slice(i, end));
      i = end;
      continue;
    }
    const multi = MULTI_CHAR_PUNCTS.find((op) => src.startsWith(op, i));
    if (multi) {
      push("punct", multi);
      i += multi.length;
      continue;
    }
    push("punct", ch);
    i++;
  }

  return tokens;
}

function shouldFormat(code: string, maxWidth: number): boolean {
  const lines = code.split("\n");
  for (const line of lines) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith("//")) continue;
    if (trimmed.length > maxWidth) return true;
    // Detect minified multiple statements on one line outside simple for(...) headers.
    const semiCount = (trimmed.match(/;/g) ?? []).length;
    if (semiCount >= 2 && !/\bfor\s*\(/.test(trimmed)) return true;
    if (semiCount >= 1 && /;\s*\S/.test(trimmed) && !/\bfor\s*\(/.test(trimmed)) return true;
  }
  return false;
}

function findMatchingClose(tokens: Token[], openIndex: number): number {
  const open = tokens[openIndex].value;
  const close = open === "(" ? ")" : open === "[" ? "]" : "}";
  let depth = 0;
  for (let i = openIndex; i < tokens.length; i++) {
    const t = tokens[i];
    if (t.type !== "punct") continue;
    if (t.value === open) depth++;
    else if (t.value === close) {
      depth--;
      if (depth === 0) return i;
    }
  }
  return tokens.length - 1;
}

function estimateSpanWidth(tokens: Token[], start: number, end: number): number {
  let len = 0;
  for (let i = start; i <= end && i < tokens.length; i++) {
    const t = tokens[i];
    if (t.type === "comment") return Number.POSITIVE_INFINITY;
    len += t.value.length;
    if (t.value === "," || t.value === ":" || t.value === ";") len += 1;
    else if (BINARY_OPS.has(t.value)) len += 2;
  }
  return len;
}

function isBlockBrace(tokens: Token[], openIndex: number, closeIndex: number, prev: Token | undefined): boolean {
  if (!prev) return true;
  if (prev.type === "punct" && (prev.value === "=>" || prev.value === ")" || prev.value === "{" || prev.value === "}" || prev.value === ";")) {
    return true;
  }
  if (prev.type === "ident" && (prev.value === "else" || prev.value === "try" || prev.value === "finally" || prev.value === "do")) {
    return true;
  }
  // Any semicolon or leading declaration/return inside indicates a block statement.
  let depth = 0;
  for (let i = openIndex + 1; i < closeIndex; i++) {
    const t = tokens[i];
    if (t.type === "punct") {
      if (t.value === "{" || t.value === "(" || t.value === "[") depth++;
      else if (t.value === "}" || t.value === ")" || t.value === "]") depth = Math.max(0, depth - 1);
      else if (depth === 0 && t.value === ";") return true;
    } else if (depth === 0 && i === openIndex + 1 && t.type === "ident") {
      if (t.value === "const" || t.value === "let" || t.value === "var" || t.value === "return" || t.value === "if" || t.value === "for" || t.value === "while" || t.value === "throw") {
        return true;
      }
    }
  }
  return false;
}

function hasTopLevelComma(tokens: Token[], openIndex: number, closeIndex: number): boolean {
  let depth = 0;
  for (let i = openIndex + 1; i < closeIndex; i++) {
    const t = tokens[i];
    if (t.type !== "punct") continue;
    if (t.value === "(" || t.value === "[" || t.value === "{") depth++;
    else if (t.value === ")" || t.value === "]" || t.value === "}") depth = Math.max(0, depth - 1);
    else if (depth === 0 && t.value === ",") return true;
  }
  return false;
}

interface Frame {
  kind: "block" | "object" | "paren" | "bracket";
  multiline: boolean;
  isForHeader: boolean;
  ternaryDepth: number;
  chainIndented: boolean;
}

function needsSpaceBetween(prev: Token | undefined, cur: Token, prevPrev?: Token): boolean {
  if (!prev) return false;
  if (prev.type === "comment") return false;
  if (cur.type === "comment") return true;

  // Keep member access, calls, and grouping tight.
  if (cur.type === "punct") {
    if (cur.value === "." || cur.value === "?." || cur.value === "," || cur.value === ";" || cur.value === ")" || cur.value === "]" || cur.value === ":") {
      return false;
    }
    if (cur.value === "(") {
      if (prev.type === "ident") {
        return SPACE_AFTER_KEYWORDS.has(prev.value) || REGEX_PRECEDING_KEYWORDS.has(prev.value);
      }
      if (prev.type === "punct") {
        return BINARY_OPS.has(prev.value) || prev.value === "," || prev.value === ":" || prev.value === "?" || prev.value === ";";
      }
      return false;
    }
    if (cur.value === "[") {
      if (prev.type === "ident" && REGEX_PRECEDING_KEYWORDS.has(prev.value)) return true;
      if (prev.type === "punct" && (BINARY_OPS.has(prev.value) || prev.value === "," || prev.value === ":" || prev.value === "?" || prev.value === ";")) {
        return true;
      }
      return false;
    }
    if (cur.value === "{") {
      if (prev.type === "punct" && (prev.value === "(" || prev.value === "[" || prev.value === "{")) return false;
      return true;
    }
    if (cur.value === "}") return false;
    if (cur.value === "++" || cur.value === "--") return false;
    if (cur.value === "!" || cur.value === "~" || cur.value === "...") {
      return !(prev.type === "punct" && (prev.value === "(" || prev.value === "[" || prev.value === "{" || prev.value === "!" || prev.value === "~"));
    }
    if (cur.value === "+" || cur.value === "-") {
      if (!isBinaryPosition(prev)) {
        return !(prev.type === "punct" && (prev.value === "(" || prev.value === "[" || prev.value === "{"));
      }
      return true;
    }
    if (cur.value === "?") return true;
    if (BINARY_OPS.has(cur.value)) return true;
  }

  if (prev.type === "punct") {
    if (prev.value === "." || prev.value === "?." || prev.value === "(" || prev.value === "[" || prev.value === "..." || prev.value === "!" || prev.value === "~") {
      return false;
    }
    if (prev.value === "++" || prev.value === "--") return false;
    if (prev.value === "+" || prev.value === "-") {
      return isBinaryPosition(prevPrev);
    }
    if (prev.value === "," || prev.value === ";" || prev.value === ":" || prev.value === "?") return true;
    if (prev.value === "{") return true;
    if (BINARY_OPS.has(prev.value)) return true;
    if (prev.value === "}") {
      return cur.type === "ident" || cur.type === "number" || cur.type === "string" || cur.type === "template";
    }
    if (prev.value === ")") {
      return cur.type === "ident" || cur.type === "number" || cur.type === "string" || cur.type === "template";
    }
  }

  return true;
}

/**
 * Format dense/minified JavaScript snippets for readable terminal display.
 * Leaves already-readable multi-line code untouched and safely handles truncated inputs.
 */
export function formatJsForDisplay(code: string, maxWidth = DEFAULT_MAX_LINE_WIDTH): string {
  const normalized = code.replace(/\r/g, "").trimEnd();
  if (!normalized || !shouldFormat(normalized, maxWidth)) return normalized;

  const tokens = tokenize(normalized);
  if (tokens.length === 0) return normalized;

  const out: string[] = [];
  let line = "";
  let indentLevel = 0;
  const stack: Frame[] = [];
  let rootTernaryDepth = 0;
  let rootChainIndented = false;

  const currentIndent = () => INDENT.repeat(indentLevel);
  const topFrame = () => stack[stack.length - 1];
  const releaseChainIndent = (frame: Frame | undefined) => {
    if (frame) {
      if (frame.chainIndented) {
        frame.chainIndented = false;
        indentLevel = Math.max(0, indentLevel - 1);
      }
    } else if (rootChainIndented) {
      rootChainIndented = false;
      indentLevel = Math.max(0, indentLevel - 1);
    }
  };
  const pushLine = () => {
    out.push(line.trimEnd());
    line = "";
  };
  const ensureLineStart = () => {
    if (line.length === 0) line = currentIndent();
  };
  const newline = () => {
    if (line.trim().length > 0) pushLine();
    line = currentIndent();
  };

  let prev: Token | undefined;
  let prevPrev: Token | undefined;
  let prevRaw: Token | undefined;
  const advancePrev = (tok: Token) => {
    prevPrev = prev;
    prev = tok;
    prevRaw = tok;
  };

  for (let i = 0; i < tokens.length; i++) {
    const tok = tokens[i];
    const frame = topFrame();

    // Handle comments on their own line when original had a newline or after line comment.
    if (tok.type === "comment") {
      if (tok.hadNewlineBefore && line.trim().length > 0) newline();
      else if (line.trim().length > 0) line += " ";
      ensureLineStart();
      line += tok.value;
      if (tok.value.startsWith("//")) newline();
      prevRaw = tok;
      continue;
    }

    if (prevRaw?.type === "comment" && prevRaw.value.startsWith("//") && line.trim().length > 0) {
      newline();
    }

    // Track closing delimiters before emitting.
    if (tok.type === "punct" && (tok.value === "}" || tok.value === ")" || tok.value === "]")) {
      if (frame) {
        stack.pop();
        if (frame.chainIndented) {
          indentLevel = Math.max(0, indentLevel - 1);
        }
        if (frame.multiline) {
          indentLevel = Math.max(0, indentLevel - 1);
          if (line.trim().length > 0) newline();
          ensureLineStart();
        }
      }
      if (tok.value === "}" && line.length === 0) ensureLineStart();
      if (tok.value === "}" && !frame?.multiline && prev && !(prev.type === "punct" && prev.value === "{")) {
        line += " ";
      }
      line += tok.value;
      advancePrev(tok);
      continue;
    }

    // Opening delimiters: decide whether to expand across multiple lines.
    if (tok.type === "punct" && (tok.value === "{" || tok.value === "(" || tok.value === "[")) {
      const closeIndex = findMatchingClose(tokens, i);
      const isEmpty = closeIndex === i + 1;
      const available = Math.max(24, maxWidth - indentLevel * INDENT.length);

      let kind: Frame["kind"] = tok.value === "(" ? "paren" : tok.value === "[" ? "bracket" : "object";
      let isForHeader = false;
      let multiline = false;

      if (tok.value === "{") {
        kind = isBlockBrace(tokens, i, closeIndex, prev) ? "block" : "object";
        if (!isEmpty) {
          const span = estimateSpanWidth(tokens, i, closeIndex);
          multiline = kind === "block" || span > available;
        }
      } else if (tok.value === "(") {
        isForHeader = prev?.type === "ident" && prev.value === "for";
        if (!isEmpty && !isForHeader && hasTopLevelComma(tokens, i, closeIndex)) {
          multiline = estimateSpanWidth(tokens, i, closeIndex) > available;
        }
      } else if (tok.value === "[") {
        if (!isEmpty && hasTopLevelComma(tokens, i, closeIndex)) {
          multiline = estimateSpanWidth(tokens, i, closeIndex) > available;
        }
      }

      if (line.trim().length > 0 && needsSpaceBetween(prev, tok, prevPrev)) line += " ";
      ensureLineStart();
      line += tok.value;
      stack.push({ kind, multiline, isForHeader, ternaryDepth: 0, chainIndented: false });
      if (multiline) {
        indentLevel++;
        newline();
      }
      advancePrev(tok);
      continue;
    }

    // Break chained member calls (e.g. .filter(...).map(...)) when line is already getting long.
    if (
      tok.type === "punct"
      && (tok.value === "." || tok.value === "?.")
      && prev
      && prev.type === "punct"
      && (prev.value === ")" || (prev.value === "]" && tokens[i + 2]?.value === "("))
      && line.length >= Math.floor(maxWidth * 0.55)
      && !frame?.isForHeader
    ) {
      const nextIdent = tokens[i + 1];
      if (nextIdent?.type === "ident") {
        const nextLine = line + tok.value + nextIdent.value;
        if (nextLine.length >= Math.floor(maxWidth * 0.65) || tokens[i + 2]?.value === "(") {
          if (frame) {
            if (!frame.chainIndented) {
              frame.chainIndented = true;
              indentLevel++;
            }
          } else if (!rootChainIndented) {
            rootChainIndented = true;
            indentLevel++;
          }
          newline();
        }
      }
    }

    // Emit token with spacing.
    if (tok.type === "punct" && tok.value === "?") {
      if (frame) frame.ternaryDepth++;
      else rootTernaryDepth++;
      if (line.trim().length > 0) line += " ";
      ensureLineStart();
      line += "?";
      advancePrev(tok);
      continue;
    }

    if (tok.type === "punct" && tok.value === ":") {
      const hasTernary = frame ? frame.ternaryDepth > 0 : rootTernaryDepth > 0;
      if (hasTernary) {
        if (frame) frame.ternaryDepth--;
        else rootTernaryDepth--;
        if (line.trim().length > 0) line += " ";
        ensureLineStart();
        line += ":";
      } else {
        ensureLineStart();
        line += ":";
      }
      advancePrev(tok);
      continue;
    }

    if (tok.type === "punct" && tok.value === ";") {
      ensureLineStart();
      line += ";";
      if (!frame?.isForHeader) {
        releaseChainIndent(frame);
        newline();
      }
      advancePrev(tok);
      continue;
    }

    if (tok.type === "punct" && tok.value === ",") {
      ensureLineStart();
      line += ",";
      if (frame?.multiline) {
        releaseChainIndent(frame);
        newline();
      }
      advancePrev(tok);
      continue;
    }

    // Preserve explicit line breaks from original code outside collapsed single-line regions.
    if (tok.hadNewlineBefore && prevRaw && line.trim().length > 0) {
      if (frame?.multiline || !frame) {
        newline();
      }
    }

    if (line.trim().length > 0 && needsSpaceBetween(prev, tok, prevPrev)) line += " ";
    ensureLineStart();
    line += tok.value;

    advancePrev(tok);
  }

  if (line.trim().length > 0) pushLine();
  return out.filter((l, idx) => idx < out.length - 1 || l.trim().length > 0).join("\n");
}
