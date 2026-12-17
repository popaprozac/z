// Moves Z source from the old thread, C ABI, and raw-native spellings to
// compiler attributes. Usage:
//
//   bun scripts/migrate-attribute-syntax.ts <file-or-directory>...
//   bun scripts/migrate-attribute-syntax.ts --self-test
//
// Files are rewritten in place: whole `.zs` files, Z inside `.ts`/`.js` string
// literals, and Z inside fenced code blocks of `.md`/`.mdx` files. `.zd` files
// and `declare module` blocks are left alone.
//
//   function f(): void on thread.main {       @thread(main)
//                                             function f(): void {
//   (x: T) => U on thread.any                 @thread(any) (x: T) => U
//   await on thread.main f(x)                 await f(x)          (also `task`)
//   export c function f(...) / c struct S     @abi(c)
//                                             export function f(...) / struct S
//   function f(): T = raw c { ... }           @raw(c)
//                                             function f(): T { ... }
//
// The attribute goes on the line above its declaration, and an attributed
// member gets a blank line above it. Running it twice changes nothing.
//
// It reports, without changing them, the sites a person must convert: block
// placement (`await on thread.main using (...) { ... }`), raw expressions
// (`raw c using (...)`), module-level `if comptime`, prose, and anything it
// could not parse. It also reports every placed call it did rewrite whose
// callee it could not see marked `@thread(main)` or whose arguments contain a
// call: those arguments now run on the caller's thread, before the hop.

import { readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { extname, join, relative, resolve } from "node:path";

type Segment = {
  readonly start: number;
  readonly end: number;
  // "file": real newlines only (.zs, .md fences). "string": a JS quoted
  // string, whose Z line breaks are `\n` escapes. "template": both.
  readonly kind: "file" | "string" | "template";
  readonly quote: string;
};

type Finding = { readonly offset: number; readonly message: string };

type Attributes = { thread?: string; abi?: string; raw?: string };

type Declaration = {
  readonly lineStart: number;
  readonly start: number;
  readonly attributes: Attributes;
};

type Edit = { readonly start: number; readonly end: number; readonly text: string };

const DECLARATION_LEAD =
  /^(?:(?:export|internal|static|override|async|inline|cold|readonly)\s+)*(?:function|class|struct|trait|enum|deinit|test)\b|^(?:(?:static|readonly)\s+)*[A-Za-z_]\w*\s*:/;

// Old suffixes are followed by the declaration's body, `;`, a raw body, or the
// class header's `extends`/`implements`. Anything else (a sentence, a
// diagnostic message) is not a declaration.
const AFTER_DECLARATION_SUFFIX = /^\s*(?:\{|;|=|,|extends\b|implements\b|$)/;

export function migrate(text: string, extension: string): { text: string; findings: Finding[] } {
  const segments = findSegments(text, extension);
  const findings: Finding[] = [];
  const declarations = new Map<number, Declaration>();
  const edits: Edit[] = [];
  const isScript = extension === ".ts" || extension === ".js";

  const segmentAt = (offset: number): Segment | undefined =>
    segments.find((segment) => offset >= segment.start && offset < segment.end);

  const lineStart = (segment: Segment, offset: number): number => {
    for (let index = offset - 1; index >= segment.start; index -= 1) {
      if (text[index] === "\n" && segment.kind !== "string") return index + 1;
      if (segment.kind !== "file" && isEscapedNewline(text, index)) return index + 1;
    }
    return segment.start;
  };

  const inComment = (segment: Segment, offset: number): boolean =>
    text.slice(lineStart(segment, offset), offset).includes("//");

  const insideDeclareModule = (segment: Segment, offset: number): boolean => {
    // In a script, the block may span several strings of a source-lines array.
    const opening = text.lastIndexOf("declare module", offset);
    if (opening < 0 || (segment.kind === "file" ? opening < segment.start : offset - opening > 3000)) return false;
    let depth = 0;
    for (let index = text.indexOf("{", opening); index >= 0 && index < offset; index += 1) {
      if (text[index] === "{") depth += 1;
      else if (text[index] === "}") depth -= 1;
    }
    return depth > 0;
  };

  // The start of the declaration whose header contains `offset`: scan back
  // over balanced parentheses to a line that starts a declaration, or to the
  // `{`, `}`, or `;` before a declaration written mid-line.
  const declarationStart = (segment: Segment, offset: number): number | null => {
    let depth = 0;
    let current = segment;
    let lines = 0;
    for (let index = offset - 1; ; index -= 1) {
      if (index < current.start) {
        if (depth === 0) return matchLead(current.start, offset);
        const previous = segments.filter((candidate) => candidate.end <= current.start).at(-1);
        if (!previous || current.kind === "file" || previous.kind === "file") return null;
        current = previous;
        index = current.end;
        continue;
      }
      const character = text[index];
      if (character === ")") depth += 1;
      else if (character === "(") depth -= 1;
      if (depth < 0) return null;
      if (depth === 0 && (character === "{" || character === "}" || character === ";")) {
        let start = index + 1;
        while (start < offset && /\s/.test(text[start])) start += 1;
        return DECLARATION_LEAD.test(text.slice(start, offset)) ? start : null;
      }
      const atLineBreak = (character === "\n" && current.kind !== "string")
        || (current.kind !== "file" && isEscapedNewline(text, index));
      if (atLineBreak && depth === 0) {
        const start = matchLead(index + 1, offset);
        if (start !== null) return start;
        if ((lines += 1) > 4) return null;
      }
    }
  };

  const matchLead = (from: number, offset: number): number | null => {
    let start = from;
    while (start < offset && (text[start] === " " || text[start] === "\t")) start += 1;
    return DECLARATION_LEAD.test(text.slice(start, offset)) ? start : null;
  };

  const attach = (segment: Segment, start: number, key: keyof Attributes, value: string): void => {
    const existing = declarations.get(start);
    if (existing) {
      existing.attributes[key] = value;
      return;
    }
    declarations.set(start, { lineStart: lineStart(segment, start), start, attributes: { [key]: value } });
  };

  const removeSuffix = (from: number, to: number): void => {
    let start = from;
    while (start > 0 && (text[start - 1] === " " || text[start - 1] === "\t")) start -= 1;
    edits.push({ start, end: to, text: "" });
  };

  // `on thread.main` / `on thread.any` after a declaration or a function type.
  for (const match of text.matchAll(/\bon thread\.(main|any)\b/g)) {
    const offset = match.index;
    const end = offset + match[0].length;
    const thread = match[1];
    if (/\b(?:await|task)\s+$/.test(text.slice(Math.max(0, offset - 12), offset))) continue;
    const segment = segmentAt(offset);
    if (!segment) {
      findings.push({ offset, message: `prose mentions \`${match[0]}\`` });
      continue;
    }
    if (inComment(segment, offset)) {
      findings.push({ offset, message: `comment mentions \`${match[0]}\`` });
      continue;
    }
    if (insideDeclareModule(segment, offset) || /\btype\s+[\w.]+\s+$|\):\s*_\s+$/.test(text.slice(Math.max(0, offset - 80), offset))) {
      findings.push({ offset, message: "left alone: a .zd declaration" });
      continue;
    }
    const arrow = functionTypeArrow(text, offset);
    if (arrow !== null) {
      const open = functionTypeStart(text, arrow);
      if (open === null) {
        findings.push({ offset, message: "could not find the start of this function type" });
        continue;
      }
      if (/\btype\s+$/.test(text.slice(Math.max(0, open - 8), open))) {
        findings.push({ offset, message: "left alone: a .zd callback signature" });
        continue;
      }
      removeSuffix(offset, end);
      edits.push({ start: open, end: open, text: `@thread(${thread}) ` });
      continue;
    }
    if (!AFTER_DECLARATION_SUFFIX.test(text.slice(end, end + 12).split(/\\n|\n|["'`]/)[0])) {
      findings.push({ offset, message: `\`${match[0]}\` is not followed by a declaration body` });
      continue;
    }
    const start = declarationStart(segment, offset);
    if (start === null) {
      findings.push({ offset, message: `could not find the declaration that \`${match[0]}\` belongs to` });
      continue;
    }
    removeSuffix(offset, end);
    attach(segment, start, "thread", thread);
  }

  // `await on thread.main f(x)` and `task on thread.main f(x)`.
  for (const match of text.matchAll(/\b(await|task)(\s+)on thread\.(main|any)\b(\s*)/g)) {
    const offset = match.index;
    const segment = segmentAt(offset);
    if (!segment) {
      findings.push({ offset, message: `prose mentions \`${match[1]} on thread.${match[3]}\`` });
      continue;
    }
    if (inComment(segment, offset)) {
      findings.push({ offset, message: `comment mentions \`${match[1]} on thread.${match[3]}\`` });
      continue;
    }
    const after = offset + match[0].length;
    const call = /^([A-Za-z_][\w.]*(?:<[\w<>, ]*>)?)\(/.exec(text.slice(after));
    if (!call) {
      const rest = text.slice(after, after + 6);
      findings.push({
        offset,
        message: /^(?:using\b|\{|:)/.test(rest)
          ? "block placement: hoist the block into a named @thread(main) function"
          : `could not read the call after \`${match[1]} on thread.${match[3]}\``,
      });
      continue;
    }
    const argumentsEnd = closingParenthesis(text, after + call[0].length - 1);
    const argumentsText = argumentsEnd === null ? "" : text.slice(after + call[0].length, argumentsEnd);
    edits.push({ start: offset + match[1].length + match[2].length, end: after, text: "" });
    const callee = call[1].replace(/<.*$/, "");
    const name = callee.split(".").at(-1)!;
    const notes: string[] = [];
    if (!calleeMarkedMain(text, name)) notes.push(`\`${callee}\` is not visibly @thread(main) here`);
    if (argumentsText.includes("(")) notes.push("an argument calls something, which now runs on the caller's thread");
    if (notes.length > 0) findings.push({ offset, message: `review \`${match[1]} ${callee}(...)\`: ${notes.join("; ")}` });
  }

  // `export c function`, `c struct`, `c enum`.
  for (const match of text.matchAll(/(?<![\w.])((?:(?:export|internal)\s+)?)c(\s+)(function|struct|enum)\b/g)) {
    const offset = match.index;
    const segment = segmentAt(offset);
    if (!segment || inComment(segment, offset)) {
      findings.push({ offset, message: `prose mentions \`${match[0]}\`` });
      continue;
    }
    if (insideDeclareModule(segment, offset)) continue;
    if (!/^[ \t]*$/.test(text.slice(lineStart(segment, offset), offset))) {
      findings.push({ offset, message: `\`${match[0]}\` is not at the start of a line` });
      continue;
    }
    const keyword = offset + match[1].length;
    edits.push({ start: keyword, end: keyword + 1 + match[2].length, text: "" });
    attach(segment, offset, "abi", "c");
  }

  // `function f(): T = raw c { ... }`.
  for (const match of text.matchAll(/\s*=\s*raw\s+(c|cpp|objc)\b(?=\s*\{)/g)) {
    const offset = match.index;
    const segment = segmentAt(offset);
    if (!segment || inComment(segment, offset)) {
      findings.push({ offset, message: `prose mentions \`${match[0].trim()}\`` });
      continue;
    }
    const start = declarationStart(segment, offset);
    if (start === null || !/^(?:(?:export|internal)\s+)?function\b/.test(text.slice(start, offset))) {
      findings.push({ offset, message: "could not find the function this raw body belongs to" });
      continue;
    }
    edits.push({ start: offset, end: offset + match[0].length, text: "" });
    attach(segment, start, "raw", match[1]);
  }

  for (const match of text.matchAll(/\braw\s+(c|cpp|objc)\s+using\b/g)) {
    findings.push({ offset: match.index, message: "raw expression: move it into a named @raw function" });
  }
  for (const match of text.matchAll(/^(?:\} else )?if comptime\b/gm)) {
    findings.push({ offset: match.index, message: "module-level `if comptime`: mark each declaration with @if" });
  }

  for (const declaration of declarations.values()) {
    edits.push(...attributeInsertion(text, segmentAt(declaration.start)!, declaration, isScript));
  }
  return { text: applyEdits(text, edits), findings };
}

function attributeInsertion(text: string, segment: Segment, declaration: Declaration, isScript: boolean): Edit[] {
  const { thread, abi, raw } = declaration.attributes;
  const attributes = [
    thread && `@thread(${thread})`,
    abi && `@abi(${abi})`,
    raw && `@raw(${raw})`,
  ].filter((attribute): attribute is string => Boolean(attribute));
  const { lineStart, start } = declaration;
  const indent = text.slice(lineStart, start);
  if (!/^[ \t]*$/.test(indent)) {
    // Written mid-line (`class A { function f(): void on thread.main {} }`):
    // the attribute may sit on the declaration's own line.
    return [{ start, end: start, text: `${attributes.join(" ")} ` }];
  }
  const realLine = lineStart === 0 || text[lineStart - 1] === "\n";
  if (segment.kind === "string" && lineStart === segment.start && isScript && isJoinedLineElement(text, segment)) {
    // An element of a `[...].join("\n")` array of source lines: add elements.
    const physicalStart = text.lastIndexOf("\n", segment.start) + 1;
    const lead = text.slice(physicalStart, segment.start - 1);
    const q = segment.quote;
    const blank = indent && needsBlankLine(previousElements(text, physicalStart)) ? `${lead}${q}${q},\n` : "";
    const lines = attributes.map((attribute) => `${lead}${q}${indent}${attribute}${q},\n`).join("");
    return [{ start: physicalStart, end: physicalStart, text: blank + lines }];
  }
  if (realLine && segment.kind !== "string") {
    const lines = attributes.map((attribute) => `${indent}${attribute}\n`).join("");
    if (!indent || !needsBlankLine(previousLines(text, lineStart, segment))) return [{ start: lineStart, end: lineStart, text: lines }];
    // The blank line goes above the member's doc comment, if it has one.
    const above = commentBlockStart(text, lineStart, segment);
    return above === lineStart
      ? [{ start: lineStart, end: lineStart, text: `\n${lines}` }]
      : [{ start: above, end: above, text: "\n" }, { start: lineStart, end: lineStart, text: lines }];
  }
  // A line that starts after a `\n` escape or at the start of a string.
  return [{ start: lineStart, end: lineStart, text: attributes.map((attribute) => `${indent}${attribute}\\n`).join("") }];
}

// Previous Z lines of a file-like segment, nearest first.
function previousLines(text: string, lineStart: number, segment: Segment): string[] {
  const before = text.slice(segment.start, Math.max(segment.start, lineStart - 1));
  return before.split("\n").reverse();
}

function previousElements(text: string, physicalStart: number): string[] {
  const lines = text.slice(0, Math.max(0, physicalStart - 1)).split("\n").reverse();
  const elements: string[] = [];
  for (const line of lines) {
    const element = /^\s*(["'`])(.*)\1,\s*$/.exec(line);
    if (!element) break;
    elements.push(element[2]);
  }
  return elements;
}

// A member gets a blank line above it (above its doc comment, if any) unless
// it opens its body or already has one.
function needsBlankLine(previous: string[]): boolean {
  for (const line of previous) {
    const trimmed = line.trim();
    if (trimmed.startsWith("//") || trimmed.startsWith("*") || trimmed.startsWith("/*")) continue;
    return trimmed !== "" && !trimmed.endsWith("{");
  }
  return false;
}

function commentBlockStart(text: string, lineStart: number, segment: Segment): number {
  let start = lineStart;
  while (start > segment.start) {
    const previousStart = text.lastIndexOf("\n", start - 2) + 1;
    const line = text.slice(Math.max(previousStart, segment.start), start - 1).trim();
    if (!(line.startsWith("//") || line.startsWith("*") || line.startsWith("/*"))) break;
    start = Math.max(previousStart, segment.start);
  }
  return start;
}

// Whether a string that is alone on its line belongs to an array of source
// lines joined with "\n".
function isJoinedLineElement(text: string, segment: Segment): boolean {
  const physicalStart = text.lastIndexOf("\n", segment.start) + 1;
  const physicalEnd = text.indexOf("\n", segment.end);
  const line = text.slice(physicalStart, physicalEnd < 0 ? text.length : physicalEnd);
  if (!/^\s*(["'`]).*\1,\s*$/.test(line)) return false;
  const rest = text.slice(physicalEnd + 1).split("\n");
  for (const next of rest) {
    if (/^\s*(["'`]).*\1,\s*$/.test(next) || /^\s*\/\//.test(next)) continue;
    return /^\s*\]\.join\("\\n"\)/.test(next);
  }
  return false;
}

function applyEdits(text: string, edits: Edit[]): string {
  const all = [...edits];
  all.sort((left, right) => right.start - left.start || right.end - left.end);
  let result = text;
  let floor = Number.POSITIVE_INFINITY;
  for (const edit of all) {
    if (edit.end > floor) throw new Error(`overlapping edits at offset ${edit.start}`);
    result = result.slice(0, edit.start) + edit.text + result.slice(edit.end);
    floor = edit.start;
  }
  return result;
}

// If the `on` at `offset` ends a function type (`=> T on thread.main`), the
// offset of that `=>`.
function functionTypeArrow(text: string, offset: number): number | null {
  let index = skipSpaceBack(text, offset);
  for (let part = 0; part < 2; part += 1) {
    const typeStart = skipTypeBack(text, index);
    if (typeStart === index) return null;
    index = skipSpaceBack(text, typeStart);
    if (text.slice(index - 2, index) === "=>") return index - 2;
    if (part === 0 && text.slice(index - 6, index) === "throws") {
      index = skipSpaceBack(text, index - 6);
      continue;
    }
    return null;
  }
  return null;
}

// The offset where the function type owning the `=>` at `arrow` starts: its
// `(`, or `async` before it.
function functionTypeStart(text: string, arrow: number): number | null {
  const close = skipSpaceBack(text, arrow) - 1;
  if (text[close] !== ")") return null;
  let depth = 0;
  for (let index = close; index >= 0; index -= 1) {
    if (text[index] === ")") depth += 1;
    else if (text[index] === "(") depth -= 1;
    if (depth === 0) {
      const before = skipSpaceBack(text, index);
      return text.slice(before - 5, before) === "async" && !/\w/.test(text[before - 6] ?? "") ? before - 5 : index;
    }
  }
  return null;
}

// Back over one type: `Name`, `a.B`, `Name<...>`, `T[4]`, `readonly T`.
function skipTypeBack(text: string, end: number): number {
  let index = end;
  while (index > 0) {
    const character = text[index - 1];
    if (/[\w.]/.test(character)) {
      index -= 1;
    } else if (character === "]") {
      const open = text.lastIndexOf("[", index - 1);
      if (open < 0) return index;
      index = open;
    } else if (character === ">" && text[index - 2] !== "=") {
      let depth = 0;
      let cursor = index - 1;
      for (; cursor >= 0; cursor -= 1) {
        if (text[cursor] === ">" && text[cursor - 1] !== "=") depth += 1;
        else if (text[cursor] === "<") depth -= 1;
        if (depth === 0) break;
      }
      if (cursor < 0) return index;
      index = cursor;
    } else {
      break;
    }
  }
  const word = /(?:readonly|view)\s+$/.exec(text.slice(Math.max(0, index - 12), index));
  return word ? index - word[0].length : index;
}

function skipSpaceBack(text: string, end: number): number {
  let index = end;
  while (index > 0 && /\s/.test(text[index - 1])) index -= 1;
  return index;
}

function closingParenthesis(text: string, open: number): number | null {
  let depth = 0;
  for (let index = open; index < text.length; index += 1) {
    if (text[index] === "(") depth += 1;
    else if (text[index] === ")" && (depth -= 1) === 0) return index;
  }
  return null;
}

function calleeMarkedMain(text: string, name: string): boolean {
  const escaped = name.replace(/[$]/g, "\\$");
  return new RegExp(`function\\s+${escaped}\\b[^{;]*?\\bon thread\\.main\\b`).test(text)
    || new RegExp(`@thread\\(main\\)(?:\\s|\\\\n)+(?:(?:export|static|async|override|internal)\\s+)*function\\s+${escaped}\\b`).test(text);
}

function isEscapedNewline(text: string, index: number): boolean {
  if (text[index] !== "n") return false;
  let slashes = 0;
  for (let cursor = index - 1; cursor >= 0 && text[cursor] === "\\"; cursor -= 1) slashes += 1;
  return slashes % 2 === 1;
}

// Where Z source can appear in a file of this kind.
function findSegments(text: string, extension: string): Segment[] {
  if (extension === ".zs") return [{ start: 0, end: text.length, kind: "file", quote: "" }];
  if (extension === ".md" || extension === ".mdx") {
    const segments: Segment[] = [];
    const fence = /^([ \t]*)(```+|~~~+)[^\n]*\n([\s\S]*?)^\1\2[ \t]*$/gm;
    for (const match of text.matchAll(fence)) {
      const start = match.index + match[0].indexOf("\n") + 1;
      segments.push({ start, end: start + match[3].length, kind: "file", quote: "" });
    }
    return segments;
  }
  return scriptStrings(text);
}

// The string literals of a JavaScript or TypeScript file. Regex literals are
// recognized after the tokens that can precede an expression.
function scriptStrings(text: string): Segment[] {
  const segments: Segment[] = [];
  const templateDepths: number[] = [];
  let braceDepth = 0;
  let index = 0;
  let previousSignificant = "";
  const readQuoted = (quote: string, kind: Segment["kind"]): void => {
    const start = index + 1;
    let cursor = start;
    while (cursor < text.length && text[cursor] !== quote) {
      if (text[cursor] === "\\") cursor += 1;
      else if (kind === "template" && text[cursor] === "$" && text[cursor + 1] === "{") break;
      cursor += 1;
    }
    segments.push({ start, end: cursor, kind, quote });
    if (kind === "template" && text[cursor] === "$") {
      templateDepths.push(braceDepth);
      index = cursor + 2;
      braceDepth += 1;
      previousSignificant = "{";
      return;
    }
    index = cursor + 1;
    previousSignificant = quote;
  };
  while (index < text.length) {
    const character = text[index];
    if (character === "/" && text[index + 1] === "/") {
      const end = text.indexOf("\n", index);
      index = end < 0 ? text.length : end;
    } else if (character === "/" && text[index + 1] === "*") {
      const end = text.indexOf("*/", index + 2);
      index = end < 0 ? text.length : end + 2;
    } else if (character === "/" && (previousSignificant === "" || /[(,=:[!&|?{};+]/.test(previousSignificant) || /\breturn$/.test(text.slice(Math.max(0, index - 8), index).trimEnd()))) {
      let cursor = index + 1;
      let inClass = false;
      while (cursor < text.length && text[cursor] !== "\n") {
        if (text[cursor] === "\\") cursor += 1;
        else if (text[cursor] === "[") inClass = true;
        else if (text[cursor] === "]") inClass = false;
        else if (text[cursor] === "/" && !inClass) break;
        cursor += 1;
      }
      index = cursor + 1;
      previousSignificant = "/";
    } else if (character === '"' || character === "'") {
      readQuoted(character, "string");
    } else if (character === "`") {
      readQuoted("`", "template");
    } else if (character === "}" && templateDepths.length > 0 && templateDepths.at(-1) === braceDepth - 1) {
      templateDepths.pop();
      braceDepth -= 1;
      readQuoted("`", "template");
    } else {
      if (character === "{") braceDepth += 1;
      else if (character === "}") braceDepth -= 1;
      if (!/\s/.test(character)) previousSignificant = character;
      index += 1;
    }
  }
  return segments;
}

function lineAndColumn(text: string, offset: number): string {
  const before = text.slice(0, offset);
  const line = before.split("\n").length;
  return `${line}:${offset - before.lastIndexOf("\n")}`;
}

function filesUnder(path: string): string[] {
  if (statSync(path).isFile()) return [path];
  return readdirSync(path, { withFileTypes: true })
    .filter((entry) => !entry.name.startsWith(".") && entry.name !== "node_modules")
    .flatMap((entry) => filesUnder(join(path, entry.name)));
}

function selfTest(): void {
  const cases: [string, string, string][] = [
    [".zs", "class A on thread.main implements X {\n  count: i32;\n  function f(): void on thread.main {}\n}\n",
      "@thread(main)\nclass A implements X {\n  count: i32;\n\n  @thread(main)\n  function f(): void {}\n}\n"],
    [".zs", "type R = () => void on thread.main;\nlet f: (() => void on thread.any) | null = null;\n",
      "type R = @thread(main) () => void;\nlet f: (@thread(any) () => void) | null = null;\n"],
    [".zs", "async function g(in run: async (x: i32) => i32 on thread.main): void {\n  await on thread.main show(x);\n}\n",
      "async function g(in run: @thread(main) async (x: i32) => i32): void {\n  await show(x);\n}\n"],
    [".zs", "export c function add(a: i32): i32 {}\nc struct P { x: i32; }\nexport function f(): i32 on thread.main = raw objc {\n}\n",
      "@abi(c)\nexport function add(a: i32): i32 {}\n@abi(c)\nstruct P { x: i32; }\n@thread(main)\n@raw(objc)\nexport function f(): i32 {\n}\n"],
    [".zs", "function f(\n  a: i32,\n): void on thread.main {\n}\ntest \"x\" on thread.main {}\n",
      "@thread(main)\nfunction f(\n  a: i32,\n): void {\n}\n@thread(main)\ntest \"x\" {}\n"],
    [".ts", 'const a = "class B {\\n  x: i32;\\n  deinit on thread.any {}\\n}";\n',
      'const a = "class B {\\n  x: i32;\\n  @thread(any)\\n  deinit {}\\n}";\n'],
    [".ts", 'const s = [\n  "function main(): i32 on thread.main {",\n  "  return 0;",\n  "}",\n].join("\\n");\n',
      'const s = [\n  "@thread(main)",\n  "function main(): i32 {",\n  "  return 0;",\n  "}",\n].join("\\n");\n'],
    [".md", "Use `on thread.main`.\n\n```z\nfunction f(): void on thread.main {}\n```\n",
      "Use `on thread.main`.\n\n```z\n@thread(main)\nfunction f(): void {}\n```\n"],
  ];
  for (const [extension, input, expected] of cases) {
    const once = migrate(input, extension).text;
    if (once !== expected) throw new Error(`self-test failed:\n${input}\n--- got ---\n${once}\n--- expected ---\n${expected}`);
    if (migrate(once, extension).text !== once) throw new Error(`self-test not idempotent:\n${once}`);
  }
  const report = migrate("async function f(): void {\n  await on thread.main using (in a) { g(a); };\n}\n", ".zs").findings;
  if (!report.some((finding) => finding.message.startsWith("block placement"))) throw new Error("self-test: block placement not reported");
  console.log("self-test passed");
}

if (import.meta.main) {
  const arguments_ = process.argv.slice(2);
  if (arguments_[0] === "--self-test") {
    selfTest();
  } else if (arguments_.length === 0) {
    console.error("usage: bun scripts/migrate-attribute-syntax.ts <file-or-directory>...");
    process.exit(2);
  } else {
    const self = resolve(import.meta.path);
    const extensions = new Set([".zs", ".ts", ".js", ".md", ".mdx"]);
    let changed = 0;
    for (const file of arguments_.flatMap(filesUnder)) {
      if (!extensions.has(extname(file)) || resolve(file) === self) continue;
      const before = readFileSync(file, "utf8");
      const { text, findings } = migrate(before, extname(file));
      if (text !== before) {
        writeFileSync(file, text);
        changed += 1;
      }
      for (const finding of findings) {
        console.log(`${relative(process.cwd(), file)}:${lineAndColumn(before, finding.offset)}: ${finding.message}`);
      }
    }
    console.log(`rewrote ${changed} file(s)`);
  }
}
