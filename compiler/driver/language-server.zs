// `z lsp`: a language server over stdio (JSON-RPC with Content-Length
// framing). Each open source file is checked in process, as `z check` checks
// it, with unsaved editor text standing in for the files it names. Hover and
// go-to-definition answer from the evidence that check records.

import console from "std/console";
import fs from "std/fs";
import io from "std/io";
import json from "std/json";
import { TextBuffer } from "std/text";
import { parseForeignContracts } from "../frontend/foreign-contracts.zs";
import { lowerModules } from "../frontend/lowering-ir.zs";
import { normalizedModulePath } from "../frontend/module-paths.zs";
import { Parameter } from "../frontend/parser.zs";
import { moduleSymbolIndex, reexportSymbolIndex } from "../frontend/module-symbols.zs";
import { collectionMethodSignature } from "../frontend/semantic-intrinsics.zs";
import {
  ModuleCallResolution, ModuleFunctionSignature, ModuleGraph, ModuleSymbol, ModuleSymbolKind,
} from "../frontend/semantic-model.zs";
import { threadAttributedTypeSpelling } from "../frontend/semantic-type-shapes.zs";
import {
  SourceCache, existingForeignContract, readSourceText, removeOverlay, setOverlay,
} from "./foreign-project.zs";
import { NativeProject, loadCachedProject, validateExecutableEntry } from "./project-loader.zs";
import { loadProjectConfig } from "./project-manifest.zs";

struct LspPosition {
  line: u64;
  character: u64;
}

struct LspDocument {
  uri: String;
}

struct LspPositionParams {
  textDocument: LspDocument;
  position: LspPosition;
}

struct LspPositionMessage {
  params: LspPositionParams;
}

struct LspOpenedDocument {
  uri: String;
  text: String;
}

struct LspOpenParams {
  textDocument: LspOpenedDocument;
}

struct LspOpenMessage {
  params: LspOpenParams;
}

struct LspTextChange {
  text: String;
}

struct LspChangeParams {
  textDocument: LspDocument;
  contentChanges: Array<LspTextChange>;
}

struct LspChangeMessage {
  params: LspChangeParams;
}

struct LspSaveParams {
  textDocument: LspDocument;
  text: Option<String> = Option<String>.none;
}

struct LspSaveMessage {
  params: LspSaveParams;
}

struct LspCloseParams {
  textDocument: LspDocument;
}

struct LspCloseMessage {
  params: LspCloseParams;
}

struct OpenDocument {
  uri: String;
  // As fs.realPath gives it: unsaved text is read under this path.
  path: String;
  // As the module graph names it.
  modulePath: String;
  text: String;
  // A `.zd` contract: checked through the Z modules that import its header.
  contract: boolean;
}

// The first error a check reports, on the file it names.
struct FileDiagnostic {
  path: String;
  line: usize;
  column: usize;
  length: usize;
  code: String;
  message: String;
}

// One checked entry module, kept between requests.
struct CheckedEntry {
  entryPath: String;
  stale: boolean;
  project: Option<NativeProject>;
  diagnostic: Option<FileDiagnostic>;
  // What the last check read, so an edit to one of them marks this stale.
  modulePaths: Array<String>;
  contractPaths: Array<String>;
}

struct ServerState {
  documents: Array<OpenDocument>;
  entries: Array<CheckedEntry>;
  cache: SourceCache;
  shutdownRequested: boolean;
  exitRequested: boolean;
}

struct MessageReader {
  pending: Array<u8>;
  start: usize;
  chunk: Array<u8>;
}

// A place in a source file: one-based line and UTF-16 column, as the
// compiler records them, and a length in UTF-16 units.
struct SourceSite {
  path: String;
  line: usize;
  column: usize;
  length: usize;
}

struct Answer {
  markdown: String;
  definition: Option<SourceSite>;
}

// The identifier under the cursor.
struct Word {
  text: String;
  startByte: usize;
  endByte: usize;
  // In UTF-16 units from the start of the file, as evidence is keyed.
  offset: usize;
  line: usize;
  column: usize;
}

// The declaring module and symbol a name ends at, through imports.
struct SymbolTarget {
  moduleIndex: usize;
  symbolIndex: usize;
  reexport: boolean;
}

const READ_CHUNK: usize = 65536;
// How long the editor's changes must pause before a check starts.
const CHECK_DELAY_MILLISECONDS: i32 = 200;
const SIGNATURE_LIMIT: usize = 1000;

// --- transport ---------------------------------------------------------

// Whether standard input has bytes to read within `milliseconds`. No public
// std API waits with a timeout, so this compiler-private helper declares the
// POSIX `poll` it needs, with a `struct pollfd` laid out the same way; the
// prototype takes `void *` so no local type is part of a function type, which
// C++ would reject. A poll failure reports input, so the read that follows
// reports the error.
// shortcut: Windows reports no input, so a check starts as soon as the queued
// messages are handled; wait on the console handle when Windows matters.
@raw(c)
function standardInputReadyWithin(milliseconds: i32): i32 {
#if defined(_WIN32)
  (void)milliseconds;
  return 0;
#else
#if defined(__APPLE__)
  typedef unsigned int z_lsp_descriptor_count;
#else
  typedef unsigned long z_lsp_descriptor_count;
#endif
  struct z_lsp_poll_descriptor { int fd; short events; short revents; };
  extern int poll(void *descriptors, z_lsp_descriptor_count count, int timeout);
  struct z_lsp_poll_descriptor input = { 0, 1, 0 };
  return poll(&input, 1, milliseconds) != 0;
#endif
}

function appendText(inout bytes: Array<u8>, in text: String): void {
  let index: usize = 0;
  while (index < text.byteLength) {
    bytes.push(text.byteAt(index));
    index = index + 1;
  }
}

function send(in body: String): void throws String {
  let bytes = Array<u8>.withCapacity(body.byteLength + 32);
  appendText(inout bytes, `Content-Length: ${body.byteLength}\r\n\r\n`);
  appendText(inout bytes, body);
  try io.stdout.write(bytes);
  try io.stdout.flush();
}

function quoted(in text: String): String {
  const value = json.JsonValue.string(copy text);
  return json.stringify(value);
}

function respond(in id: String, in result: String): void throws String {
  try send(`{"jsonrpc":"2.0","id":${id},"result":${result}}`);
}

function respondError(in id: String, code: i32, in message: String): void throws String {
  try send(`{"jsonrpc":"2.0","id":${id},"error":{"code":${code},"message":${quoted(message)}}}`);
}

function notify(in method: String, in params: String): void throws String {
  try send(`{"jsonrpc":"2.0","method":${quoted(method)},"params":${params}}`);
}

function asciiLower(byte: u8): u8 {
  if (byte >= 65 && byte <= 90) return byte + 32;
  return byte;
}

// The Content-Length a header block names, or none.
function contentLength(in bytes: Array<u8>, start: usize, end: usize): Option<usize> {
  const name = "content-length:";
  let lineStart = start;
  while (lineStart < end) {
    let lineEnd = lineStart;
    while (lineEnd < end && bytes[lineEnd] != 13) {
      lineEnd = lineEnd + 1;
    }
    if (lineEnd - lineStart > name.byteLength) {
      let matches = true;
      let index: usize = 0;
      while (index < name.byteLength) {
        if (asciiLower(bytes[lineStart + index]) != name.byteAt(index)) matches = false;
        index = index + 1;
      }
      if (matches) {
        let cursor = lineStart + name.byteLength;
        while (cursor < lineEnd && bytes[cursor] == 32) {
          cursor = cursor + 1;
        }
        let value: usize = 0;
        let digits: usize = 0;
        while (cursor < lineEnd && bytes[cursor] >= 48 && bytes[cursor] <= 57) {
          value = value * 10 + usize(bytes[cursor] - 48);
          digits = digits + 1;
          cursor = cursor + 1;
        }
        if (digits > 0) return Option.some(value);
      }
    }
    lineStart = lineEnd + 2;
  }
  return Option<usize>.none;
}

// The next complete message already read, or none until more input arrives.
function takeMessage(inout reader: MessageReader): Option<String> throws String {
  let searching = true;
  while (searching) {
    searching = false;
    const length = reader.pending.length;
    let headerEnd = reader.start;
    let headerFound = false;
    while (headerEnd + 3 < length && !headerFound) {
      if (
        reader.pending[headerEnd] == 13 && reader.pending[headerEnd + 1] == 10
        && reader.pending[headerEnd + 2] == 13 && reader.pending[headerEnd + 3] == 10
      ) {
        headerFound = true;
      } else {
        headerEnd = headerEnd + 1;
      }
    }
    if (!headerFound) return Option<String>.none;
    const bodyStart = headerEnd + 4;
    let bodyLength: usize = 0;
    match (contentLength(reader.pending, reader.start, headerEnd)) {
      some(value) => bodyLength = value;
      none => {
        // A header block without a length frames nothing: skip it.
        reader.start = bodyStart;
        searching = true;
      }
    }
    if (!searching) {
      if (length - bodyStart < bodyLength) return Option<String>.none;
      reader.start = bodyStart + bodyLength;
      const decoded = attempt String.fromBytes(reader.pending.slice(bodyStart, bodyStart + bodyLength));
      if (reader.start == reader.pending.length) {
        reader.pending.clear();
        reader.start = 0;
      }
      match (decoded) {
        success(text) => return Option.some(text);
        failure(error) => throw `a message body is not valid UTF-8 at byte ${error.byteOffset}`;
      }
    }
  }
  return Option<String>.none;
}

// Blocks for more input; false at its end.
function fillReader(inout reader: MessageReader): boolean throws String {
  if (reader.start > 0) {
    let rest = Array<u8>.withCapacity(reader.pending.length - reader.start + READ_CHUNK);
    rest.append(reader.pending.slice(reader.start, reader.pending.length));
    reader.pending = move rest;
    reader.start = 0;
  }
  const count = try io.stdin.read(inout reader.chunk);
  if (count == 0) return false;
  reader.pending.append(reader.chunk.slice(0, count));
  return true;
}

// --- JSON members ------------------------------------------------------

function memberText(in message: json.JsonValue, in name: String): String {
  match (in message) {
    object(fields) => {
      match (fields.get(name)) {
        some(member) => {
          match (in member) {
            string(text) => return copy text;
            _ => {}
          }
        }
        none => {}
      }
    }
    _ => {}
  }
  return "";
}

// The request's id as JSON text, or "" for a notification.
function requestId(in message: json.JsonValue): String {
  match (in message) {
    object(fields) => {
      match (fields.get("id")) {
        some(member) => return json.stringify(in member);
        none => {}
      }
    }
    _ => {}
  }
  return "";
}

// --- paths and positions -----------------------------------------------

function hexValue(byte: u8): u8 {
  if (byte >= 48 && byte <= 57) return byte - 48;
  if (byte >= 65 && byte <= 70) return byte - 55;
  if (byte >= 97 && byte <= 102) return byte - 87;
  return 255;
}

// A `file://` URI's path, percent-decoded; other schemes name no file.
function uriPath(in uri: String): Option<String> {
  const scheme = "file://";
  if (!uri.startsWith(scheme)) return Option<String>.none;
  let bytes = Array<u8>.withCapacity(uri.byteLength);
  let index = scheme.byteLength;
  // `file:///C:/...` names a Windows drive path.
  if (index + 2 < uri.byteLength && uri.byteAt(index) == 47 && uri.byteAt(index + 2) == 58) index = index + 1;
  while (index < uri.byteLength) {
    const byte = uri.byteAt(index);
    let decoded = false;
    if (byte == 37 && index + 2 < uri.byteLength) {
      const high = hexValue(uri.byteAt(index + 1));
      const low = hexValue(uri.byteAt(index + 2));
      if (high < 16 && low < 16) {
        bytes.push(high * 16 + low);
        index = index + 3;
        decoded = true;
      }
    }
    if (!decoded) {
      bytes.push(byte);
      index = index + 1;
    }
  }
  return match (attempt String.fromBytes(bytes.slice(0, bytes.length))) {
    success(path) => Option.some(path);
    failure(_) => Option<String>.none;
  };
}

function isUnreservedPathByte(byte: u8): boolean {
  return (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
    || byte == 45 || byte == 46 || byte == 95 || byte == 126 || byte == 47;
}

function pathUri(in path: String): String {
  const digits = "0123456789ABCDEF";
  let output = TextBuffer();
  output.append("file://");
  const drive = path.byteLength >= 2 && path.byteAt(1) == 58;
  if (drive) output.append("/");
  let index: usize = 0;
  while (index < path.byteLength) {
    const byte = path.byteAt(index);
    if (isUnreservedPathByte(byte) || (drive && index == 1)) {
      output.appendAscii(byte);
    } else if (byte == 92) {
      output.appendAscii(47);
    } else {
      output.appendAscii(37);
      output.appendAscii(digits.byteAt(usize(byte >> 4)));
      output.appendAscii(digits.byteAt(usize(byte & 15)));
    }
    index = index + 1;
  }
  return output.finish();
}

// The UTF-16 units of the UTF-8 sequence `byte` starts; zero for a
// continuation byte.
function utf16Units(byte: u8): usize {
  if (byte < 128) return 1;
  if (byte < 192) return 0;
  if (byte >= 240) return 2;
  return 1;
}

function utf8Length(byte: u8): usize {
  if (byte < 192) return 1;
  if (byte < 224) return 2;
  if (byte < 240) return 3;
  return 4;
}

function lineStartByte(in text: String, line: usize): usize {
  let index: usize = 0;
  let current: usize = 1;
  while (current < line && index < text.byteLength) {
    if (text.byteAt(index) == 10) current = current + 1;
    index = index + 1;
  }
  return index;
}

// The byte index of a one-based line and UTF-16 column, within that line.
function byteIndexAt(in text: String, line: usize, column: usize): usize {
  let index = lineStartByte(text, line);
  let units: usize = 1;
  while (units < column && index < text.byteLength && text.byteAt(index) != 10) {
    units = units + utf16Units(text.byteAt(index));
    index = index + utf8Length(text.byteAt(index));
  }
  if (index > text.byteLength) return text.byteLength;
  return index;
}

// UTF-16 units between two byte indices.
function utf16Between(in text: String, start: usize, end: usize): usize {
  let units: usize = 0;
  let index = start;
  while (index < end && index < text.byteLength) {
    units = units + utf16Units(text.byteAt(index));
    index = index + 1;
  }
  return units;
}

function isIdentifierByte(byte: u8): boolean {
  return (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
    || byte == 95 || byte == 36;
}

function isSpaceByte(byte: u8): boolean {
  return byte == 32 || byte == 9 || byte == 10 || byte == 13;
}

// The identifier spanning `[start, end)`, or none if it is not one.
function wordBetween(in text: String, start: usize, end: usize): Option<Word> {
  if (start == end) return Option<Word>.none;
  if (text.byteAt(start) >= 48 && text.byteAt(start) <= 57) return Option<Word>.none;
  let line: usize = 1;
  let lineStart: usize = 0;
  let index: usize = 0;
  while (index < start) {
    if (text.byteAt(index) == 10) {
      line = line + 1;
      lineStart = index + 1;
    }
    index = index + 1;
  }
  return Option.some(Word({
    text: text.copyBytes(start, end),
    startByte: start,
    endByte: end,
    offset: utf16Between(text, 0, start),
    line,
    column: utf16Between(text, lineStart, start) + 1,
  }));
}

function wordAt(in text: String, line: usize, column: usize): Option<Word> {
  const at = byteIndexAt(text, line, column);
  let start = at;
  while (start > 0 && isIdentifierByte(text.byteAt(start - 1))) {
    start = start - 1;
  }
  let end = at;
  while (end < text.byteLength && isIdentifierByte(text.byteAt(end))) {
    end = end + 1;
  }
  return wordBetween(text, start, end);
}

// The UTF-16 offset of the `(` that calls the word (`name(`, `name<T>(`):
// calls are recorded under their `(`.
function callParenthesis(in text: String, in word: Word): Option<usize> {
  let index = word.endByte;
  while (index < text.byteLength && isSpaceByte(text.byteAt(index))) {
    index = index + 1;
  }
  if (index < text.byteLength && text.byteAt(index) == 60) {
    let depth: usize = 0;
    let closed = false;
    while (index < text.byteLength && !closed) {
      const byte = text.byteAt(index);
      if (byte == 59 || byte == 123 || byte == 10) return Option<usize>.none;
      if (byte == 60) depth = depth + 1;
      if (byte == 62) {
        depth = depth - 1;
        if (depth == 0) closed = true;
      }
      index = index + 1;
    }
    while (index < text.byteLength && isSpaceByte(text.byteAt(index))) {
      index = index + 1;
    }
  }
  if (index >= text.byteLength || text.byteAt(index) != 40) return Option<usize>.none;
  return Option.some(utf16Between(text, 0, index));
}

// The identifier before the `.` (or `?.`) that precedes the word.
function receiverWord(in text: String, in word: Word): Option<Word> {
  let index = word.startByte;
  while (index > 0 && isSpaceByte(text.byteAt(index - 1))) {
    index = index - 1;
  }
  if (index == 0 || text.byteAt(index - 1) != 46) return Option<Word>.none;
  index = index - 1;
  if (index > 0 && text.byteAt(index - 1) == 63) index = index - 1;
  while (index > 0 && isSpaceByte(text.byteAt(index - 1))) {
    index = index - 1;
  }
  let start = index;
  while (start > 0 && isIdentifierByte(text.byteAt(start - 1))) {
    start = start - 1;
  }
  return wordBetween(text, start, index);
}

// --- declaration text --------------------------------------------------

function trimmedText(in text: String, start: usize, end: usize): String {
  let first = start;
  while (first < end && isSpaceByte(text.byteAt(first))) {
    first = first + 1;
  }
  let last = end;
  while (last > first && isSpaceByte(text.byteAt(last - 1))) {
    last = last - 1;
  }
  return text.copyBytes(first, last);
}

function isClosingByte(byte: u8, previous: u8): boolean {
  return byte == 41 || byte == 93 || byte == 125 || (byte == 62 && previous != 61);
}

// A declaration as its source spells it: from its first token (after the
// attribute lines above it) to the `{` or `;` that ends its signature, or for
// `stopAtValue` the `=` or `,` before its value, on one line. Its comment
// lines follow the code.
// A line of attributes alone, `@thread(main) @deprecated`, with no
// declaration after them.
function attributesOnly(in line: String): boolean {
  let index: usize = 0;
  let attributes: usize = 0;
  while (index < line.byteLength) {
    if (isSpaceByte(line.byteAt(index))) {
      index = index + 1;
    } else if (line.byteAt(index) == 64) {
      index = index + 1;
      while (index < line.byteLength && isIdentifierByte(line.byteAt(index))) {
        index = index + 1;
      }
      if (index < line.byteLength && line.byteAt(index) == 40) {
        let depth: usize = 0;
        let closed = false;
        while (index < line.byteLength && !closed) {
          if (line.byteAt(index) == 40) depth = depth + 1;
          if (line.byteAt(index) == 41) {
            depth = depth - 1;
            closed = depth == 0;
          }
          index = index + 1;
        }
        if (!closed) return false;
      }
      attributes = attributes + 1;
    } else {
      return false;
    }
  }
  return attributes > 0;
}

function declarationMarkdown(in text: String, line: usize, column: usize, stopAtValue: boolean): String {
  const lineStart = lineStartByte(text, line);
  const at = byteIndexAt(text, line, column);
  let first = lineStart;
  while (first < at && isSpaceByte(text.byteAt(first))) {
    first = first + 1;
  }
  // A declaration after others on its line (`{ x: i32; y: i32 }`) starts at
  // its own column; attributes and modifiers before it on the line stay.
  let ownLine = true;
  let scan = first;
  while (scan < at) {
    const byte = text.byteAt(scan);
    if (byte == 123 || byte == 59 || byte == 44) ownLine = false;
    scan = scan + 1;
  }
  if (!ownLine) first = at;
  let attributes = Array<String>();
  let comments = Array<String>();
  let above = lineStart;
  let reading = ownLine && above > 0;
  let inAttributes = true;
  while (reading) {
    let start = above - 1;
    while (start > 0 && text.byteAt(start - 1) != 10) {
      start = start - 1;
    }
    const previous = trimmedText(text, start, above - 1);
    if (inAttributes && attributesOnly(previous)) {
      attributes.push(previous);
    } else if (previous.startsWith("//")) {
      inAttributes = false;
      let commentStart: usize = 0;
      while (commentStart < previous.byteLength && previous.byteAt(commentStart) == 47) {
        commentStart = commentStart + 1;
      }
      comments.push(trimmedText(previous, commentStart, previous.byteLength));
    } else {
      reading = false;
    }
    if (reading) {
      above = start;
      reading = above > 0;
    }
  }
  let signature = TextBuffer();
  let index = attributes.length;
  while (index > 0) {
    index = index - 1;
    signature.append(attributes[index]);
    signature.append(" ");
  }
  let depth: usize = 0;
  let pendingSpace = false;
  let pendingComma = false;
  let previous: u8 = 0;
  let written: usize = 0;
  let cursor = first;
  reading = true;
  while (reading && cursor < text.byteLength && written < SIGNATURE_LIMIT) {
    const byte = text.byteAt(cursor);
    let next: u8 = 0;
    if (cursor + 1 < text.byteLength) next = text.byteAt(cursor + 1);
    if (byte == 47 && next == 47) {
      while (cursor < text.byteLength && text.byteAt(cursor) != 10) {
        cursor = cursor + 1;
      }
      pendingSpace = true;
    } else if (depth == 0 && (byte == 123 || byte == 125 || byte == 59)) {
      reading = false;
    } else if (depth == 0 && stopAtValue && (byte == 44 || (byte == 61 && next != 62))) {
      reading = false;
    } else if (isSpaceByte(byte)) {
      pendingSpace = true;
      cursor = cursor + 1;
    } else if (byte == 44) {
      pendingComma = true;
      pendingSpace = false;
      cursor = cursor + 1;
    } else {
      const closing = isClosingByte(byte, previous);
      if (pendingComma) {
        // A trailing comma before `)` is layout, not signature.
        if (!closing) signature.append(", ");
      } else if (pendingSpace && written > 0 && !closing && previous != 40 && previous != 91 && previous != 60) {
        signature.append(" ");
      }
      pendingComma = false;
      pendingSpace = false;
      if (byte == 40 || byte == 91 || byte == 123 || byte == 60) depth = depth + 1;
      if (closing && depth > 0) depth = depth - 1;
      const length = utf8Length(byte);
      if (length == 1) signature.appendAscii(byte);
      else signature.append(text.copyBytes(cursor, cursor + length));
      previous = byte;
      written = written + 1;
      cursor = cursor + length;
    }
  }
  let markdown = TextBuffer();
  markdown.append("```z\n");
  markdown.append(signature.finish());
  markdown.append("\n```");
  if (comments.length > 0) {
    markdown.append("\n\n");
    let comment = comments.length;
    while (comment > 0) {
      comment = comment - 1;
      markdown.append(comments[comment]);
      if (comment > 0) markdown.append(" ");
    }
  }
  return markdown.finish();
}

function codeMarkdown(in code: String): String {
  return `\`\`\`z\n${code}\n\`\`\``;
}

// --- what a check knows ------------------------------------------------

function moduleIndexForPath(in graph: ModuleGraph, in modulePath: String): Option<usize> {
  let index: usize = 0;
  while (index < graph.modules.length) {
    if (graph.modules[index].path == modulePath) return Option.some(index);
    index = index + 1;
  }
  return Option<usize>.none;
}

function symbolAt(in graph: ModuleGraph, in target: SymbolTarget): ModuleSymbol {
  if (target.reexport) return copy graph.modules[target.moduleIndex].reexports[target.symbolIndex];
  return copy graph.modules[target.moduleIndex].symbols[target.symbolIndex];
}

function isForwarding(in symbol: ModuleSymbol): boolean {
  return symbol.kind == ModuleSymbolKind.importedSymbol || symbol.kind == ModuleSymbolKind.reexportSymbol;
}

// The declaration a name in a module ends at, through imports and re-exports.
function declaredSymbol(in graph: ModuleGraph, moduleIndex: usize, in name: String): Option<SymbolTarget> {
  let module = moduleIndex;
  let lookup = copy name;
  let hops: usize = 0;
  while (hops < 16) {
    let target = SymbolTarget({ moduleIndex: module, symbolIndex: 0, reexport: false });
    target.symbolIndex = moduleSymbolIndex(graph.modules[module], lookup);
    if (target.symbolIndex >= graph.modules[module].symbols.length) {
      target.symbolIndex = reexportSymbolIndex(graph.modules[module], lookup);
      if (target.symbolIndex >= graph.modules[module].reexports.length) return Option<SymbolTarget>.none;
      target.reexport = true;
    }
    const symbol = symbolAt(graph, target);
    if (!isForwarding(symbol)) return Option.some(target);
    match (in symbol.targetModule) {
      some(next) => {
        module = next;
        lookup = copy symbol.importedName;
      }
      none => return Option<SymbolTarget>.none;
    }
    hops = hops + 1;
  }
  return Option<SymbolTarget>.none;
}

function sourceOf(in cache: SourceCache, in path: String): String {
  return match (attempt readSourceText(cache, path)) {
    success(text) => text;
    failure(_) => "";
  };
}

// Where a declaration's name sits: at `line:column` or later on that line.
function nameSite(in text: String, in path: String, line: usize, column: usize, in name: String): SourceSite {
  const lineStart = lineStartByte(text, line);
  let index = byteIndexAt(text, line, column);
  while (index + name.byteLength <= text.byteLength && text.byteAt(index) != 10) {
    if (
      text.copyBytes(index, index + name.byteLength) == name
      && (index == 0 || !isIdentifierByte(text.byteAt(index - 1)))
      && (index + name.byteLength == text.byteLength || !isIdentifierByte(text.byteAt(index + name.byteLength)))
    ) {
      return SourceSite({
        path: copy path,
        line,
        column: utf16Between(text, lineStart, index) + 1,
        length: utf16Between(text, index, index + name.byteLength),
      });
    }
    index = index + 1;
  }
  return SourceSite({ path: copy path, line, column, length: name.byteLength });
}

function declarationAnswer(in cache: SourceCache, in path: String, line: usize, column: usize, in name: String, stopAtValue: boolean): Answer {
  const text = sourceOf(cache, path);
  return Answer({
    markdown: declarationMarkdown(text, line, column, stopAtValue),
    definition: Option.some(nameSite(text, path, line, column, name)),
  });
}

function symbolAnswer(in cache: SourceCache, in graph: ModuleGraph, in target: SymbolTarget): Answer {
  const symbol = symbolAt(graph, target);
  if (symbol.kind == ModuleSymbolKind.namespaceSymbol) {
    return Answer({
      markdown: codeMarkdown(`import ${symbol.name} from "${symbol.importedName}"`),
      definition: Option<SourceSite>.none,
    });
  }
  if (symbol.line == 0) return Answer({ markdown: codeMarkdown(symbol.name), definition: Option<SourceSite>.none });
  const path = copy graph.modules[target.moduleIndex].path;
  if (symbol.kind == ModuleSymbolKind.constantSymbol && symbol.valueType.byteLength > 0) {
    const text = sourceOf(cache, path);
    return Answer({
      markdown: codeMarkdown(`const ${symbol.name}: ${threadAttributedTypeSpelling(symbol.valueType)}`),
      definition: Option.some(nameSite(text, path, symbol.line, symbol.column, symbol.name)),
    });
  }
  return declarationAnswer(cache, path, symbol.line, symbol.column, symbol.name, false);
}

// A field, method or variant of a type declared in a module.
function memberAnswer(
  in cache: SourceCache,
  in project: NativeProject,
  moduleIndex: usize,
  in typeName: String,
  in memberName: String
): Option<Answer> {
  const path = copy project.graph.modules[moduleIndex].path;
  const program = view project.modules[moduleIndex].program;
  for (const aggregate of program.aggregates) {
    if (aggregate.name != typeName) continue;
    for (const field of aggregate.fields) {
      if (field.name == memberName) {
        return Option.some(declarationAnswer(cache, path, field.line, field.column, memberName, true));
      }
    }
    for (const method of aggregate.methods) {
      if (method.name == memberName) {
        return Option.some(declarationAnswer(cache, path, method.line, method.column, memberName, false));
      }
    }
  }
  for (const declaredTrait of program.traits) {
    if (declaredTrait.name != typeName) continue;
    for (const method of declaredTrait.methods) {
      if (method.name == memberName) {
        return Option.some(declarationAnswer(cache, path, method.line, method.column, memberName, false));
      }
    }
  }
  for (const declaration of program.enums) {
    if (declaration.name != typeName) continue;
    for (const variant of declaration.variants) {
      if (variant.name == memberName) {
        return Option.some(declarationAnswer(cache, path, variant.line, variant.column, memberName, true));
      }
    }
  }
  return Option<Answer>.none;
}

// A member of the type a name in a module refers to, at its declaration.
function typeMemberAnswer(
  in cache: SourceCache,
  in project: NativeProject,
  moduleIndex: usize,
  in typeName: String,
  in memberName: String
): Option<Answer> {
  match (declaredSymbol(project.graph, moduleIndex, typeName)) {
    some(target) => {
      const declared = symbolAt(project.graph, target);
      return memberAnswer(cache, project, target.moduleIndex, declared.name, memberName);
    }
    none => return Option<Answer>.none;
  }
}

// The type a value's type names: without `view`, `readonly`, `Option<>`, or
// type arguments.
function namedType(in typeName: String): String {
  let name = threadAttributedTypeSpelling(typeName);
  let stripping = true;
  while (stripping) {
    stripping = false;
    if (name.startsWith("view ")) {
      name = name.copyBytes(5, name.byteLength);
      stripping = true;
    } else if (name.startsWith("readonly ")) {
      name = name.copyBytes(9, name.byteLength);
      stripping = true;
    } else if (name.startsWith("Option<") && name.endsWith(">")) {
      name = name.copyBytes(7, name.byteLength - 1);
      stripping = true;
    }
  }
  let end: usize = 0;
  while (end < name.byteLength && isIdentifierByte(name.byteAt(end))) {
    end = end + 1;
  }
  return name.copyBytes(0, end);
}

function isParameterMode(in mode: String): boolean {
  return mode == "in" || mode == "inout" || mode == "move" || mode == "out";
}

function parameterList(in modes: Array<String>, in names: Array<String>, in types: Array<String>): String {
  let output = TextBuffer();
  let index: usize = 0;
  while (index < types.length) {
    if (index > 0) output.append(", ");
    if (index < modes.length && isParameterMode(modes[index])) {
      output.append(modes[index]);
      output.append(" ");
    }
    if (index < names.length && names[index].byteLength > 0) {
      output.append(names[index]);
      output.append(": ");
    }
    output.append(threadAttributedTypeSpelling(types[index]));
    index = index + 1;
  }
  return output.finish();
}

function signatureMarkdown(in signature: ModuleFunctionSignature, in displayName: String): String {
  let output = TextBuffer();
  if (signature.asynchronous) output.append("async ");
  output.append("function ");
  output.append(displayName);
  output.append("(");
  output.append(parameterList(signature.parameterModes, Array<String>(), signature.parameterTypes));
  output.append("): ");
  output.append(threadAttributedTypeSpelling(signature.returnType));
  if (signature.errorType.byteLength > 0) {
    output.append(" throws ");
    output.append(threadAttributedTypeSpelling(signature.errorType));
  }
  const code = output.finish();
  return codeMarkdown(code);
}

// A call the compiler provides or a header declares, from its checked shape.
function resolutionMarkdown(in resolution: ModuleCallResolution, in names: Array<String>, in displayName: String): String {
  let output = TextBuffer();
  if (resolution.asynchronous) output.append("async ");
  output.append("function ");
  output.append(displayName);
  output.append("(");
  output.append(parameterList(resolution.parameterModes, names, resolution.parameterTypes));
  output.append("): ");
  output.append(threadAttributedTypeSpelling(resolution.returnType));
  if (resolution.errorType.byteLength > 0) {
    output.append(" throws ");
    output.append(threadAttributedTypeSpelling(resolution.errorType));
  }
  const code = output.finish();
  return codeMarkdown(code);
}

// Where a header import's function is declared in its `.zd`, if it has one.
function contractFunctionSite(
  in cache: SourceCache,
  in project: NativeProject,
  moduleIndex: usize,
  in header: String,
  in name: String
): Option<SourceSite> {
  const contractPath = match (existingForeignContract(project.graph.modules[moduleIndex].path, header, project.config)) {
    some(path) => path;
    none => return Option<SourceSite>.none;
  };
  const text = sourceOf(cache, contractPath);
  const parsed = match (attempt parseForeignContracts(copy text, contractPath)) {
    success(contracts) => contracts;
    failure(_) => return Option<SourceSite>.none;
  };
  for (const declared of parsed.functions) {
    if (declared.name == name) return Option.some(nameSite(text, contractPath, declared.line, declared.column, name));
  }
  return Option<SourceSite>.none;
}

function foreignParameterNames(in project: NativeProject, in header: String, in name: String): Array<String> {
  let names = Array<String>();
  for (const foreign of project.foreignModules) {
    if (foreign.contracts.moduleSpecifier != header) continue;
    for (const declared of foreign.contracts.functions) {
      if (declared.name != name) continue;
      for (const parameter of declared.parameters) {
        names.push(copy parameter.name);
      }
      return names;
    }
  }
  return names;
}

function callAnswer(
  in cache: SourceCache,
  in project: NativeProject,
  moduleIndex: usize,
  in resolution: ModuleCallResolution,
  in word: Word
): Answer {
  const graph = view project.graph;
  let header = copy resolution.foreignHeader;
  if (
    resolution.targetModuleIndex < graph.modules.length
    && resolution.targetSymbolIndex < graph.modules[resolution.targetModuleIndex].symbols.length
  ) {
    const symbol = view graph.modules[resolution.targetModuleIndex].symbols[resolution.targetSymbolIndex];
    if (header.byteLength == 0) header = copy symbol.foreignHeader;
    if (header.byteLength == 0 && resolution.kind != "standard" && resolution.kind != "intrinsic") {
      match (declaredSymbol(graph, resolution.targetModuleIndex, symbol.name)) {
        some(target) => {
          const declared = symbolAt(graph, target);
          if (declared.name == word.text) return symbolAnswer(cache, graph, target);
          match (memberAnswer(cache, project, target.moduleIndex, declared.name, word.text)) {
            some(answer) => return answer;
            none => {}
          }
        }
        none => {}
      }
    }
  }
  if (header.byteLength > 0) {
    const parameterNames = foreignParameterNames(project, header, word.text);
    return Answer({
      markdown: resolutionMarkdown(resolution, parameterNames, word.text),
      definition: contractFunctionSite(cache, project, moduleIndex, header, word.text),
    });
  }
  let displayName = copy resolution.targetName;
  if (displayName.byteLength == 0) displayName = copy word.text;
  return Answer({
    markdown: resolutionMarkdown(resolution, Array<String>(), displayName),
    definition: Option<SourceSite>.none,
  });
}

// The word names a declaration where it is declared.
function declaredHereAnswer(in cache: SourceCache, in project: NativeProject, moduleIndex: usize, in word: Word): Option<Answer> {
  const graph = view project.graph;
  const program = view project.modules[moduleIndex].program;
  for (const declaration of program.imports) {
    for (const binding of declaration.bindings) {
      if (binding.line != word.line || binding.localName != word.text) continue;
      match (declaredSymbol(graph, moduleIndex, binding.localName)) {
        some(target) => return Option.some(symbolAnswer(cache, graph, target));
        none => return Option.some(Answer({
          markdown: codeMarkdown(`import { ${binding.importedName} } from "${declaration.header}"`),
          definition: Option<SourceSite>.none,
        }));
      }
    }
  }
  for (const declaration of program.reexports) {
    for (const binding of declaration.bindings) {
      if (binding.line != word.line || binding.localName != word.text) continue;
      match (declaredSymbol(graph, moduleIndex, binding.localName)) {
        some(target) => return Option.some(symbolAnswer(cache, graph, target));
        none => {}
      }
    }
  }
  for (const declaration of program.declarations) {
    if (declaration.name != word.text || declaration.line != word.line || declaration.column > word.column) continue;
    match (declaredSymbol(graph, moduleIndex, declaration.name)) {
      some(target) => return Option.some(symbolAnswer(cache, graph, target));
      none => {}
    }
  }
  for (const aggregate of program.aggregates) {
    for (const field of aggregate.fields) {
      if (field.name == word.text && field.line == word.line && field.column <= word.column) {
        return memberAnswer(cache, project, moduleIndex, aggregate.name, word.text);
      }
    }
    for (const method of aggregate.methods) {
      if (method.name == word.text && method.line == word.line && method.column <= word.column) {
        return memberAnswer(cache, project, moduleIndex, aggregate.name, word.text);
      }
    }
  }
  for (const declaredTrait of program.traits) {
    for (const method of declaredTrait.methods) {
      if (method.name == word.text && method.line == word.line && method.column <= word.column) {
        return memberAnswer(cache, project, moduleIndex, declaredTrait.name, word.text);
      }
    }
  }
  for (const declaration of program.enums) {
    for (const variant of declaration.variants) {
      if (variant.name == word.text && variant.line == word.line && variant.column <= word.column) {
        return memberAnswer(cache, project, moduleIndex, declaration.name, word.text);
      }
    }
  }
  return Option<Answer>.none;
}

// The start of the function or method whose body holds `offset`: the
// latest one declared before it.
function enclosingFunctionStart(in project: NativeProject, moduleIndex: usize, offset: usize): usize {
  const program = view project.modules[moduleIndex].program;
  let start: usize = 0;
  for (const declared of program.functions) {
    if (declared.offset <= offset && declared.offset > start) start = declared.offset;
  }
  for (const aggregate of program.aggregates) {
    for (const method of aggregate.methods) {
      if (method.offset <= offset && method.offset > start) start = method.offset;
    }
  }
  return start;
}

struct ParameterAnswer {
  site: SourceSite;
  typeName: String;
}

// The parameter of that name of the function or method the word is in.
function parameterAnswer(in project: NativeProject, moduleIndex: usize, in word: Word): Option<ParameterAnswer> {
  const program = view project.modules[moduleIndex].program;
  const path = copy project.graph.modules[moduleIndex].path;
  const start = enclosingFunctionStart(project, moduleIndex, word.offset);
  let parameters = Array<Parameter>();
  for (const declared of program.functions) {
    if (declared.offset == start) parameters = copy declared.parameters;
  }
  for (const aggregate of program.aggregates) {
    for (const method of aggregate.methods) {
      if (method.offset == start) parameters = copy method.parameters;
    }
  }
  for (const parameter of parameters) {
    if (parameter.name == word.text) {
      return Option.some(ParameterAnswer({
        site: SourceSite({
          path: copy path, line: parameter.line, column: parameter.column, length: word.endByte - word.startByte,
        }),
        typeName: copy parameter.type.name,
      }));
    }
  }
  return Option<ParameterAnswer>.none;
}

function typedAnswer(in word: Word, in typeName: String, keyword: String, definition: Option<SourceSite>): Answer {
  let code = `${word.text}: ${threadAttributedTypeSpelling(typeName)}`;
  if (keyword.byteLength > 0) code = `${keyword} ${code}`;
  return Answer({ markdown: codeMarkdown(code), definition });
}

// A member access: of the receiver's checked type, of a type the receiver
// names, or of the module a namespace receiver imports.
function memberAccessAnswer(
  in cache: SourceCache,
  in project: NativeProject,
  moduleIndex: usize,
  in receiver: Word,
  in word: Word
): Option<Answer> {
  const graph = view project.graph;
  const evidence = view graph.modules[moduleIndex].semanticEvidence;
  let ownerType = "";
  match (evidence.expressionResolutionIndices.get(receiver.offset)) {
    some(found) => {
      const index: usize = found;
      const resolution = view evidence.expressionResolutions[index];
      for (const identity of resolution.typeIdentities) {
        if (identity.targetModuleIndex >= graph.modules.length) continue;
        if (identity.targetSymbolIndex >= graph.modules[identity.targetModuleIndex].symbols.length) continue;
        const typeSymbol = view graph.modules[identity.targetModuleIndex].symbols[identity.targetSymbolIndex];
        match (memberAnswer(cache, project, identity.targetModuleIndex, typeSymbol.name, word.text)) {
          some(answer) => return Option.some(answer);
          none => {}
        }
      }
      ownerType = copy resolution.typeName;
    }
    none => {}
  }
  // A read of a local records no expression type; the binding has one.
  if (ownerType.byteLength == 0) {
    match (localName(project, moduleIndex, receiver)) {
      some(local) => ownerType = copy local.typeName;
      none => {}
    }
  }
  if (ownerType.byteLength > 0) {
    const owner = namedType(ownerType);
    match (typeMemberAnswer(cache, project, moduleIndex, owner, word.text)) {
      some(answer) => return Option.some(answer);
      none => {}
    }
    // A method the compiler provides on Array, String, Map, a number, ...
    match (collectionMethodSignature(ownerType, word.text)) {
      some(signature) => {
        const displayName = `${threadAttributedTypeSpelling(ownerType)}.${word.text}`;
        return Option.some(Answer({
          markdown: signatureMarkdown(signature, displayName),
          definition: Option<SourceSite>.none,
        }));
      }
      none => {}
    }
  }
  const receiverSymbol = moduleSymbolIndex(graph.modules[moduleIndex], receiver.text);
  if (receiverSymbol >= graph.modules[moduleIndex].symbols.length) return Option<Answer>.none;
  const symbol = view graph.modules[moduleIndex].symbols[receiverSymbol];
  if (symbol.kind != ModuleSymbolKind.namespaceSymbol) {
    return typeMemberAnswer(cache, project, moduleIndex, receiver.text, word.text);
  }
  match (in symbol.targetModule) {
    some(target) => {
      match (declaredSymbol(graph, target, word.text)) {
        some(declared) => return Option.some(symbolAnswer(cache, graph, declared));
        none => {}
      }
    }
    none => {}
  }
  return Option<Answer>.none;
}

// A local's declaration: the nearest binding of its name before the use,
// unless a parameter of the enclosing function is nearer.
// A local binding or parameter a word names, with its checked or declared type.
struct LocalName {
  typeName: String;
  keyword: String;
  site: SourceSite;
}

function localName(in project: NativeProject, moduleIndex: usize, in word: Word): Option<LocalName> {
  const evidence = view project.graph.modules[moduleIndex].semanticEvidence;
  const path = copy project.graph.modules[moduleIndex].path;
  const start = enclosingFunctionStart(project, moduleIndex, word.offset);
  // shortcut: the nearest earlier binding of the name in the function misses
  // shadowing across sibling blocks; record the binding's offset in
  // expression evidence when that matters.
  let nearest = evidence.bindingResolutions.length;
  let index: usize = 0;
  while (index < evidence.bindingResolutions.length) {
    const binding = view evidence.bindingResolutions[index];
    if (binding.name == word.text && binding.offset >= start && binding.offset < word.offset) {
      if (nearest == evidence.bindingResolutions.length || binding.offset > evidence.bindingResolutions[nearest].offset) {
        nearest = index;
      }
    }
    index = index + 1;
  }
  if (nearest < evidence.bindingResolutions.length) {
    const binding = view evidence.bindingResolutions[nearest];
    return Option.some(LocalName({
      typeName: copy binding.typeName,
      keyword: binding.mutableBinding ? "let" : "const",
      site: SourceSite({
        path: copy path, line: binding.line, column: binding.column, length: word.endByte - word.startByte,
      }),
    }));
  }
  match (parameterAnswer(project, moduleIndex, word)) {
    some(parameter) => return Option.some(LocalName({
      typeName: copy parameter.typeName, keyword: "", site: copy parameter.site,
    }));
    none => return Option<LocalName>.none;
  }
}

function localAnswer(in project: NativeProject, moduleIndex: usize, in word: Word, in expressionType: String): Option<Answer> {
  match (localName(project, moduleIndex, word)) {
    some(local) => {
      let typeName = copy expressionType;
      if (typeName.byteLength == 0) typeName = copy local.typeName;
      const site = copy local.site;
      return Option.some(typedAnswer(word, typeName, copy local.keyword, Option.some(site)));
    }
    none => return Option<Answer>.none;
  }
}

function answerAt(in cache: SourceCache, in project: NativeProject, moduleIndex: usize, in text: String, in word: Word): Option<Answer> {
  match (declaredHereAnswer(cache, project, moduleIndex, word)) {
    some(answer) => return Option.some(answer);
    none => {}
  }
  const graph = view project.graph;
  const evidence = view graph.modules[moduleIndex].semanticEvidence;
  const path = copy graph.modules[moduleIndex].path;
  match (callParenthesis(text, word)) {
    some(offset) => {
      match (evidence.callResolutionIndices.get(offset)) {
        some(found) => {
          const index: usize = found;
          return Option.some(callAnswer(cache, project, moduleIndex, evidence.callResolutions[index], word));
        }
        none => {}
      }
    }
    none => {}
  }
  let expressionType = "";
  match (evidence.expressionResolutionIndices.get(word.offset)) {
    some(found) => {
      const index: usize = found;
      expressionType = copy evidence.expressionResolutions[index].typeName;
    }
    none => {}
  }
  match (receiverWord(text, word)) {
    some(receiver) => {
      match (memberAccessAnswer(cache, project, moduleIndex, receiver, word)) {
        some(answer) => return Option.some(answer);
        none => {}
      }
      if (expressionType.byteLength == 0) return Option<Answer>.none;
      return Option.some(typedAnswer(word, expressionType, "", Option<SourceSite>.none));
    }
    none => {}
  }
  for (const binding of evidence.bindingResolutions) {
    if (binding.offset == word.offset && binding.name == word.text) {
      const site = SourceSite({
        path: copy path, line: binding.line, column: binding.column, length: word.endByte - word.startByte,
      });
      return Option.some(typedAnswer(word, binding.typeName, binding.mutableBinding ? "let" : "const", Option.some(site)));
    }
  }
  match (localAnswer(project, moduleIndex, word, expressionType)) {
    some(answer) => return Option.some(answer);
    none => {}
  }
  match (declaredSymbol(graph, moduleIndex, word.text)) {
    some(target) => return Option.some(symbolAnswer(cache, graph, target));
    none => {}
  }
  if (expressionType.byteLength == 0) return Option<Answer>.none;
  return Option.some(typedAnswer(word, expressionType, "", Option<SourceSite>.none));
}

// The signature a check resolved for a name a `.zd` declares.
function contractSignature(in project: NativeProject, in contractModulePath: String, in name: String): String {
  for (const foreign of project.foreignModules) {
    let reads = false;
    match (existingForeignContract(foreign.modulePath, foreign.contracts.moduleSpecifier, project.config)) {
      some(contractPath) => reads = normalizedModulePath(contractPath) == contractModulePath;
      none => {}
    }
    if (!reads) continue;
    for (const declared of foreign.contracts.functions) {
      if (declared.name != name) continue;
      let modes = Array<String>();
      let names = Array<String>();
      let types = Array<String>();
      for (const parameter of declared.parameters) {
        modes.push(copy parameter.capability);
        names.push(copy parameter.name);
        types.push(copy parameter.typeName);
      }
      let signature = `function ${declared.name}(${parameterList(modes, names, types)}): ${threadAttributedTypeSpelling(declared.returnType)}`;
      match (in declared.errorType) {
        some(error) => signature = `${signature} throws ${threadAttributedTypeSpelling(error)}`;
        none => {}
      }
      return codeMarkdown(signature);
    }
    for (const declared of foreign.contracts.types) {
      if (declared.name == name) return `${codeMarkdown(`type ${declared.name}`)}\n\nNative \`${declared.nativeName}\` (${declared.kind})`;
    }
  }
  return "";
}

// A name in an open `.zd`: its declaration there, with the signature a check
// that read this contract resolved for it.
function contractAnswer(in state: ServerState, in document: OpenDocument, in word: Word): Option<Answer> {
  const parsed = match (attempt parseForeignContracts(copy document.text, document.path)) {
    success(contracts) => contracts;
    failure(_) => return Option<Answer>.none;
  };
  let site = Option<SourceSite>.none;
  for (const declared of parsed.functions) {
    if (declared.name == word.text) site = Option.some(nameSite(document.text, document.path, declared.line, declared.column, word.text));
  }
  for (const declared of parsed.types) {
    if (declared.name == word.text) site = Option.some(nameSite(document.text, document.path, declared.line, declared.column, word.text));
  }
  let markdown = "";
  for (const entry of state.entries) {
    if (markdown.byteLength > 0 || !coversContract(entry, document.modulePath)) continue;
    match (in entry.project) {
      some(project) => markdown = contractSignature(project, document.modulePath, word.text);
      none => {}
    }
  }
  match (in site) {
    some(found) => {
      if (markdown.byteLength == 0) markdown = declarationMarkdown(document.text, found.line, found.column, false);
    }
    none => {}
  }
  if (markdown.byteLength == 0) return Option<Answer>.none;
  return Option.some(Answer({ markdown, definition: site }));
}

// --- checking ----------------------------------------------------------

function digitsEnd(in text: String, start: usize): usize {
  let end = start;
  while (end < text.byteLength && text.byteAt(end) >= 48 && text.byteAt(end) <= 57) {
    end = end + 1;
  }
  return end;
}

function parsedNumber(in text: String, start: usize, end: usize): usize {
  let value: usize = 0;
  let index = start;
  while (index < end) {
    value = value * 10 + usize(text.byteAt(index) - 48);
    index = index + 1;
  }
  return value;
}

// The caret count on a message's third line: the span the error underlines.
function caretLength(in message: String, start: usize): usize {
  let length: usize = 0;
  let cursor = start;
  let lineNumber: usize = 0;
  while (cursor < message.byteLength) {
    if (message.byteAt(cursor) == 10) lineNumber = lineNumber + 1;
    if (lineNumber == 2 && message.byteAt(cursor) == 94) length = length + 1;
    cursor = cursor + 1;
  }
  if (length == 0) return 1;
  return length;
}

// A failed check's message as `z check` prints it: `path:line:column:
// error[code]: message`, the source line, then a caret under each column of
// the span. A message with no position lands at the checked file's start.
function parsedDiagnostic(in message: String, in entryPath: String): FileDiagnostic {
  let firstLineEnd: usize = 0;
  while (firstLineEnd < message.byteLength && message.byteAt(firstLineEnd) != 10) {
    firstLineEnd = firstLineEnd + 1;
  }
  let index: usize = 1;
  while (index < firstLineEnd) {
    if (message.byteAt(index) == 58) {
      const lineEnd = digitsEnd(message, index + 1);
      const columnEnd = digitsEnd(message, lineEnd + 1);
      if (
        lineEnd > index + 1 && lineEnd < firstLineEnd && message.byteAt(lineEnd) == 58
        && columnEnd > lineEnd + 1 && columnEnd + 1 < firstLineEnd
        && message.byteAt(columnEnd) == 58 && message.byteAt(columnEnd + 1) == 32
      ) {
        let rest = message.copyBytes(columnEnd + 2, firstLineEnd);
        let code = "";
        if (rest.startsWith("error[")) {
          let close: usize = 6;
          while (close < rest.byteLength && rest.byteAt(close) != 93) {
            close = close + 1;
          }
          code = rest.copyBytes(6, close);
          if (close + 3 <= rest.byteLength) rest = rest.copyBytes(close + 3, rest.byteLength);
        } else if (rest.startsWith("error: ")) {
          rest = rest.copyBytes(7, rest.byteLength);
        }
        const path = message.copyBytes(0, index);
        return FileDiagnostic({
          path: normalizedModulePath(path),
          line: parsedNumber(message, index + 1, lineEnd),
          column: parsedNumber(message, lineEnd + 1, columnEnd),
          length: caretLength(message, firstLineEnd),
          code,
          message: rest,
        });
      }
    }
    index = index + 1;
  }
  return FileDiagnostic({ path: copy entryPath, line: 1, column: 1, length: 1, code: "", message: copy message });
}

// What `z check` does for one entry module, keeping the checked project.
function checkedProject(in entryPath: String, inout cache: SourceCache): NativeProject throws String {
  const project = try loadCachedProject(entryPath, Option<String>.none, false, inout cache);
  try validateExecutableEntry(project, false);
  const checkedLowering = try lowerModules(project.modules, project.graph);
  return project;
}

function entryIndex(in state: ServerState, in entryPath: String): usize {
  let index: usize = 0;
  while (index < state.entries.length) {
    if (state.entries[index].entryPath == entryPath) return index;
    index = index + 1;
  }
  return state.entries.length;
}

function documentIndex(in state: ServerState, in uri: String): usize {
  let index: usize = 0;
  while (index < state.documents.length) {
    if (state.documents[index].uri == uri) return index;
    index = index + 1;
  }
  return state.documents.length;
}

function rangeJson(line: usize, column: usize, length: usize): String {
  let startLine: usize = 0;
  if (line > 0) startLine = line - 1;
  let startCharacter: usize = 0;
  if (column > 0) startCharacter = column - 1;
  return `{"start":{"line":${startLine},"character":${startCharacter}},"end":{"line":${startLine},"character":${startCharacter + length}}}`;
}

// Every entry's error on `path`, once each.
function diagnosticsJson(in state: ServerState, in path: String): String {
  let output = TextBuffer();
  output.append("[");
  let written = Array<String>();
  for (const entry of state.entries) {
    match (in entry.diagnostic) {
      some(diagnostic) => {
        if (diagnostic.path == path) {
          let item = `{"range":${rangeJson(diagnostic.line, diagnostic.column, diagnostic.length)},"severity":1,"source":"z"`;
          if (diagnostic.code.byteLength > 0) item = `${item},"code":${quoted(diagnostic.code)}`;
          item = `${item},"message":${quoted(diagnostic.message)}}`;
          let repeated = false;
          for (const previous of written) {
            if (previous == item) repeated = true;
          }
          if (!repeated) {
            if (written.length > 0) output.append(",");
            output.append(item);
            written.push(move item);
          }
        }
      }
      none => {}
    }
  }
  output.append("]");
  return output.finish();
}

function uriForPath(in state: ServerState, in path: String): String {
  for (const document of state.documents) {
    if (document.path == path || document.modulePath == path) return copy document.uri;
  }
  return pathUri(path);
}

function publishFor(in state: ServerState, in path: String): void throws String {
  const uri = uriForPath(state, path);
  try notify("textDocument/publishDiagnostics",
    `{"uri":${quoted(uri)},"diagnostics":${diagnosticsJson(state, path)}}`);
}

function diagnosedPath(in entry: CheckedEntry): String {
  match (in entry.diagnostic) {
    some(diagnostic) => return copy diagnostic.path;
    none => return "";
  }
}

// The `.zd` paths a project's header imports read.
function contractPathsOf(in project: NativeProject): Array<String> {
  let paths = Array<String>();
  for (const foreign of project.foreignModules) {
    match (existingForeignContract(foreign.modulePath, foreign.contracts.moduleSpecifier, project.config)) {
      some(path) => paths.push(normalizedModulePath(path));
      none => {}
    }
  }
  return paths;
}

function checkEntry(inout state: ServerState, at: usize): void throws String {
  const entryPath = copy state.entries[at].entryPath;
  const previousPath = diagnosedPath(state.entries[at]);
  state.entries[at].stale = false;
  const outcome = attempt checkedProject(entryPath, inout state.cache);
  match (outcome) {
    success(project) => {
      let modulePaths = Array<String>();
      for (const module of project.graph.modules) {
        modulePaths.push(copy module.path);
      }
      state.entries[at].modulePaths = move modulePaths;
      state.entries[at].contractPaths = contractPathsOf(project);
      state.entries[at].diagnostic = Option<FileDiagnostic>.none;
      state.entries[at].project = Option.some(project);
    }
    failure(message) => {
      // The paths the last good check read are kept: an edit to one of them
      // may fix this.
      state.entries[at].diagnostic = Option.some(parsedDiagnostic(message, entryPath));
      state.entries[at].project = Option<NativeProject>.none;
    }
  }
  // The file with the error, the one that had it, and each open file the
  // check read.
  let paths = Array<String>();
  const newPath = diagnosedPath(state.entries[at]);
  if (newPath.byteLength > 0) paths.push(copy newPath);
  if (previousPath.byteLength > 0) addPath(inout paths, previousPath);
  addPath(inout paths, entryPath);
  for (const document of state.documents) {
    if (!document.contract && readsModule(state.entries[at], document.modulePath)) addPath(inout paths, document.path);
  }
  for (const path of paths) {
    try publishFor(state, path);
  }
}

function addPath(inout paths: Array<String>, in path: String): void {
  for (const present of paths) {
    if (present == path) return;
  }
  paths.push(copy path);
}

// Whether the entry's last good check read the module.
function readsModule(in entry: CheckedEntry, in modulePath: String): boolean {
  if (normalizedModulePath(entry.entryPath) == modulePath) return true;
  for (const path of entry.modulePaths) {
    if (path == modulePath) return true;
  }
  return false;
}

// Whether a check that succeeded covers the module, so it needs no check of
// its own.
function coveredModule(in state: ServerState, in modulePath: String): boolean {
  for (const entry of state.entries) {
    match (in entry.project) {
      some(_) => {
        if (readsModule(entry, modulePath)) return true;
      }
      none => {}
    }
  }
  return false;
}

function hasStaleEntries(in state: ServerState): boolean {
  for (const entry of state.entries) {
    if (entry.stale) return true;
  }
  return false;
}

function checkStaleEntries(inout state: ServerState): void throws String {
  while (hasStaleEntries(state)) {
    let index: usize = 0;
    while (index < state.entries.length) {
      if (state.entries[index].stale) try checkEntry(inout state, index);
      index = index + 1;
    }
    // A module whose covering check failed is checked on its own.
    addDocumentEntries(inout state);
  }
  dropCoveredEntries(inout state);
}

// An entry another succeeded check covers, with the contracts it reads, is
// dropped: an edit is then checked once, from the open module that imports
// the others.
function dropCoveredEntries(inout state: ServerState): void {
  let kept = Array<boolean>();
  kept.appendRepeated(true, state.entries.length);
  let index: usize = 0;
  while (index < state.entries.length) {
    let covered = false;
    match (in state.entries[index].project) {
      some(_) => {
        const modulePath = normalizedModulePath(state.entries[index].entryPath);
        let other: usize = 0;
        while (other < state.entries.length && !covered) {
          if (other != index && kept[other] && entrySucceeded(state.entries[other]) && readsModule(state.entries[other], modulePath)) {
            covered = true;
            for (const contract of state.entries[index].contractPaths) {
              if (!coversContract(state.entries[other], contract)) covered = false;
            }
          }
          other = other + 1;
        }
      }
      none => {}
    }
    if (covered) kept[index] = false;
    index = index + 1;
  }
  let popped = Array<CheckedEntry>();
  let draining = true;
  while (draining) {
    const last = state.entries.pop();
    match (last) {
      some(entry) => popped.push(move entry);
      none => draining = false;
    }
  }
  let position: usize = 0;
  draining = true;
  while (draining) {
    const last = popped.pop();
    match (last) {
      some(entry) => {
        if (kept[position]) state.entries.push(move entry);
        position = position + 1;
      }
      none => draining = false;
    }
  }
}

function entrySucceeded(in entry: CheckedEntry): boolean {
  match (in entry.project) {
    some(_) => return true;
    none => return false;
  }
}

// The module whose check reads an open `.zd` that no open module imports:
// its same-named Z module, else the entry of the z.json project it is in (the
// target's, else the library's).
function contractEntry(in path: String): Option<String> {
  if (!path.endsWith(".zd")) return Option<String>.none;
  const sibling = `${path.copyBytes(0, path.byteLength - 3)}.zs`;
  if (fs.exists(sibling)) return Option.some(sibling);
  const config = match (attempt loadProjectConfig(path)) {
    success(loaded) => loaded;
    failure(_) => return Option<String>.none;
  };
  let relative = "";
  match (in config.entry) {
    some(entry) => relative = copy entry;
    none => {}
  }
  if (relative.byteLength == 0) {
    match (in config.libraryEntry) {
      some(entry) => relative = copy entry;
      none => {}
    }
  }
  if (relative.byteLength == 0) return Option<String>.none;
  const entryPath = normalizedModulePath(`${config.directory}/${relative}`);
  if (!fs.exists(entryPath)) return Option<String>.none;
  return Option.some(entryPath);
}

function coversContract(in entry: CheckedEntry, in modulePath: String): boolean {
  for (const path of entry.contractPaths) {
    if (path == modulePath) return true;
  }
  return false;
}

function addEntry(inout state: ServerState, in entryPath: String): void {
  if (entryIndex(state, entryPath) < state.entries.length) return;
  state.entries.push(CheckedEntry({
    entryPath: copy entryPath,
    stale: true,
    project: Option<NativeProject>.none,
    diagnostic: Option<FileDiagnostic>.none,
    modulePaths: Array<String>(),
    contractPaths: Array<String>(),
  }));
}

function coveredContract(in state: ServerState, in modulePath: String): boolean {
  for (const entry of state.entries) {
    if (coversContract(entry, modulePath)) return true;
  }
  return false;
}

// Each open Z module is an entry; an open `.zd` no entry reads is checked
// through the module contractEntry names.
function addDocumentEntries(inout state: ServerState): void {
  let index: usize = 0;
  while (index < state.documents.length) {
    const path = copy state.documents[index].path;
    if (!state.documents[index].contract) {
      const modulePath = copy state.documents[index].modulePath;
      if (entryIndex(state, path) >= state.entries.length && !coveredModule(state, modulePath)) {
        addEntry(inout state, path);
      }
    } else if (!coveredContract(state, state.documents[index].modulePath)) {
      match (contractEntry(path)) {
        some(sibling) => addEntry(inout state, sibling);
        none => {}
      }
    }
    index = index + 1;
  }
}

// An edit to `modulePath` reaches every entry whose check read it, and every
// entry whose last check failed.
function markDependentsStale(inout state: ServerState, in modulePath: String): void {
  let index: usize = 0;
  while (index < state.entries.length) {
    let reads = state.entries[index].entryPath == modulePath || coversContract(state.entries[index], modulePath);
    match (in state.entries[index].project) {
      some(_) => {}
      none => reads = true;
    }
    for (const path of state.entries[index].modulePaths) {
      if (path == modulePath) reads = true;
    }
    if (reads) state.entries[index].stale = true;
    index = index + 1;
  }
}

// --- requests ----------------------------------------------------------

function initializeResult(): String {
  return "{\"capabilities\":{\"textDocumentSync\":{\"openClose\":true,\"change\":1,\"save\":{\"includeText\":true}},\"hoverProvider\":true,\"definitionProvider\":true},\"serverInfo\":{\"name\":\"z lsp\"}}";
}

function hoverResult(in answer: Answer, in word: Word): String {
  const range = rangeJson(word.line, word.column, utf16Between(word.text, 0, word.text.byteLength));
  return `{"contents":{"kind":"markdown","value":${quoted(answer.markdown)}},"range":${range}}`;
}

function definitionResult(in state: ServerState, in answer: Answer): String {
  match (in answer.definition) {
    some(site) => {
      const uri = uriForPath(state, site.path);
      return `{"uri":${quoted(uri)},"range":${rangeJson(site.line, site.column, site.length)}}`;
    }
    none => return "null";
  }
}

function documentAnswer(in state: ServerState, in document: OpenDocument, in word: Word): Option<Answer> {
  if (document.contract) return contractAnswer(state, document, word);
  // The module's own check, else any check that read it.
  let order = Array<usize>();
  const own = entryIndex(state, document.path);
  if (own < state.entries.length) order.push(own);
  let index: usize = 0;
  while (index < state.entries.length) {
    if (index != own) order.push(index);
    index = index + 1;
  }
  for (const entry of order) {
    match (in state.entries[entry].project) {
      some(project) => {
        match (moduleIndexForPath(project.graph, document.modulePath)) {
          some(moduleIndex) => return answerAt(state.cache, project, moduleIndex, document.text, word);
          none => {}
        }
      }
      none => {}
    }
  }
  return Option<Answer>.none;
}

// The hover or definition result at a position, after checking what changed.
function positionResult(inout state: ServerState, in body: String, hover: boolean): String throws String {
  const message = match (attempt json.decode<LspPositionMessage>(body)) {
    success(decoded) => decoded;
    failure(error) => throw `position request: ${error.message}`;
  };
  const at = documentIndex(state, message.params.textDocument.uri);
  if (at >= state.documents.length) return "null";
  if (hasStaleEntries(state)) try checkStaleEntries(inout state);
  const document = copy state.documents[at];
  const line = usize(message.params.position.line) + 1;
  const column = usize(message.params.position.character) + 1;
  const word = match (wordAt(document.text, line, column)) {
    some(found) => found;
    none => return "null";
  };
  match (documentAnswer(state, document, word)) {
    some(found) => {
      if (hover) return hoverResult(found, word);
      return definitionResult(state, found);
    }
    none => return "null";
  }
}

function canonicalDocumentPath(in uri: String): Option<String> {
  const path = match (uriPath(uri)) {
    some(value) => value;
    none => return Option<String>.none;
  };
  return match (attempt fs.realPath(path)) {
    success(canonical) => Option.some(canonical);
    failure(_) => Option<String>.none;
  };
}

function openDocument(inout state: ServerState, in body: String): void throws String {
  const message = match (attempt json.decode<LspOpenMessage>(body)) {
    success(decoded) => decoded;
    failure(error) => throw `textDocument/didOpen: ${error.message}`;
  };
  const opened = view message.params.textDocument;
  // Only files on disk are checked: their imports are found beside them.
  const path = match (canonicalDocumentPath(opened.uri)) {
    some(value) => value;
    none => return;
  };
  const contract = path.endsWith(".zd");
  if (!contract && !path.endsWith(".zs")) return;
  const modulePath = normalizedModulePath(path);
  setOverlay(inout state.cache, path, opened.text);
  const at = documentIndex(state, opened.uri);
  if (at < state.documents.length) {
    state.documents[at].text = copy opened.text;
  } else {
    state.documents.push(OpenDocument({
      uri: copy opened.uri,
      path: copy path,
      modulePath: copy modulePath,
      text: copy opened.text,
      contract,
    }));
  }
  addDocumentEntries(inout state);
  markDependentsStale(inout state, modulePath);
}

function replaceText(inout state: ServerState, at: usize, in text: String): void {
  const path = copy state.documents[at].path;
  setOverlay(inout state.cache, path, text);
  state.documents[at].text = copy text;
  const modulePath = copy state.documents[at].modulePath;
  markDependentsStale(inout state, modulePath);
}

function changeDocument(inout state: ServerState, in body: String): void throws String {
  const message = match (attempt json.decode<LspChangeMessage>(body)) {
    success(decoded) => decoded;
    failure(error) => throw `textDocument/didChange: ${error.message}`;
  };
  const at = documentIndex(state, message.params.textDocument.uri);
  const changes = view message.params.contentChanges;
  // Full synchronization: the last change is the whole text.
  if (at >= state.documents.length || changes.length == 0) return;
  replaceText(inout state, at, changes[changes.length - 1].text);
}

function saveDocument(inout state: ServerState, in body: String): void throws String {
  const message = match (attempt json.decode<LspSaveMessage>(body)) {
    success(decoded) => decoded;
    failure(error) => throw `textDocument/didSave: ${error.message}`;
  };
  const at = documentIndex(state, message.params.textDocument.uri);
  if (at >= state.documents.length) return;
  match (in message.params.text) {
    some(text) => replaceText(inout state, at, text);
    none => {
      const modulePath = copy state.documents[at].modulePath;
      markDependentsStale(inout state, modulePath);
    }
  }
}

// Whether an open document still needs the entry.
function entryNeeded(in documents: Array<OpenDocument>, in entry: CheckedEntry): boolean {
  for (const document of documents) {
    if (!document.contract && document.path == entry.entryPath) return true;
    if (document.contract && coversContract(entry, document.modulePath)) return true;
    if (document.contract) {
      match (contractEntry(document.path)) {
        some(sibling) => {
          if (sibling == entry.entryPath) return true;
        }
        none => {}
      }
    }
  }
  return false;
}

function closeDocument(inout state: ServerState, in body: String): void throws String {
  const message = match (attempt json.decode<LspCloseMessage>(body)) {
    success(decoded) => decoded;
    failure(error) => throw `textDocument/didClose: ${error.message}`;
  };
  const at = documentIndex(state, message.params.textDocument.uri);
  if (at >= state.documents.length) return;
  const path = copy state.documents[at].path;
  const modulePath = copy state.documents[at].modulePath;
  // Other checks read the file on disk from now on.
  removeOverlay(inout state.cache, path);
  let documents = Array<OpenDocument>();
  let index: usize = 0;
  while (index < state.documents.length) {
    if (index != at) documents.push(copy state.documents[index]);
    index = index + 1;
  }
  state.documents = move documents;
  // Entries are moved out and back, keeping those an open document needs.
  let dropped = Array<String>();
  let popped = Array<CheckedEntry>();
  let draining = true;
  while (draining) {
    const last = state.entries.pop();
    match (last) {
      some(entry) => popped.push(move entry);
      none => draining = false;
    }
  }
  draining = true;
  while (draining) {
    const last = popped.pop();
    match (last) {
      some(entry) => {
        if (entryNeeded(state.documents, entry)) {
          state.entries.push(move entry);
        } else {
          dropped.push(diagnosedPath(entry));
        }
      }
      none => draining = false;
    }
  }
  // Modules the closed one's check covered are checked on their own.
  addDocumentEntries(inout state);
  try notify("textDocument/publishDiagnostics", `{"uri":${quoted(message.params.textDocument.uri)},"diagnostics":[]}`);
  for (const droppedPath of dropped) {
    if (droppedPath.byteLength > 0 && droppedPath != path && droppedPath != modulePath) try publishFor(state, droppedPath);
  }
  markDependentsStale(inout state, modulePath);
}

function handleMessage(inout state: ServerState, in body: String): void throws String {
  const message = match (attempt json.parse(body)) {
    success(value) => value;
    failure(error) => {
      try send(`{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":${quoted(error.message)}}}`);
      return;
    }
  };
  const method = memberText(message, "method");
  const id = requestId(message);
  if (method == "initialize") {
    const capabilities = initializeResult();
    try respond(id, capabilities);
  } else if (method == "shutdown") {
    state.shutdownRequested = true;
    try respond(id, "null");
  } else if (method == "exit") {
    state.exitRequested = true;
  } else if (method == "textDocument/didOpen") {
    try openDocument(inout state, body);
  } else if (method == "textDocument/didChange") {
    try changeDocument(inout state, body);
  } else if (method == "textDocument/didSave") {
    try saveDocument(inout state, body);
  } else if (method == "textDocument/didClose") {
    try closeDocument(inout state, body);
  } else if (method == "textDocument/hover" || method == "textDocument/definition") {
    const outcome = attempt positionResult(inout state, body, method == "textDocument/hover");
    match (outcome) {
      success(result) => try respond(id, result);
      failure(error) => try respondError(id, -32603, error);
    }
  } else if (id.byteLength > 0) {
    try respondError(id, -32601, `z lsp does not handle ${method}`);
  }
}

export function runLanguageServer(): i32 {
  let state = ServerState({
    documents: Array<OpenDocument>(),
    entries: Array<CheckedEntry>(),
    cache: SourceCache({ keepsParses: true }),
    shutdownRequested: false,
    exitRequested: false,
  });
  let reader = MessageReader({
    pending: Array<u8>.withCapacity(READ_CHUNK),
    start: 0,
    chunk: Array<u8>(),
  });
  reader.chunk.appendRepeated(0, READ_CHUNK);
  let open = true;
  while (open && !state.exitRequested) {
    let handled = false;
    const next = attempt takeMessage(inout reader);
    match (next) {
      success(found) => {
        match (found) {
          some(body) => {
            handled = true;
            const outcome = attempt handleMessage(inout state, body);
            match (outcome) {
              success => {}
              failure(error) => console.error(`z lsp: ${error}`);
            }
          }
          none => {}
        }
      }
      failure(error) => {
        handled = true;
        console.error(`z lsp: ${error}`);
      }
    }
    // Every message read so far is handled: once the editor's changes pause,
    // check what they changed.
    let checked = false;
    if (!handled && hasStaleEntries(state) && standardInputReadyWithin(CHECK_DELAY_MILLISECONDS) == 0) {
      checked = true;
      const outcome = attempt checkStaleEntries(inout state);
      match (outcome) {
        success => {}
        failure(error) => console.error(`z lsp: ${error}`);
      }
    }
    if (!handled && !checked) {
      const filled = attempt fillReader(inout reader);
      match (filled) {
        success(more) => open = more;
        failure(error) => {
          console.error(`z lsp: ${error}`);
          open = false;
        }
      }
    }
  }
  if (state.shutdownRequested) return 0;
  return 1;
}
