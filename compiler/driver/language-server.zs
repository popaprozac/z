// `z lsp`: a language server over stdio (JSON-RPC with Content-Length
// framing). Each open source file is checked in process, as `z check` checks
// it, with unsaved editor text standing in for the files it names. Hover and
// go-to-definition answer from the evidence that check records.

import console from "std/console";
import fs from "std/fs";
import io from "std/io";
import json from "std/json";
import { Map } from "std/collections";
import { TextBuffer } from "std/text";
import { parseForeignContracts } from "../frontend/foreign-contracts.zs";
import { Token, TokenKind, keywordKind, tokenize } from "../frontend/lexer.zs";
import { lowerModules } from "../frontend/lowering-ir.zs";
import { canonicalModulePath, iterationModulePath, iterationModuleSource, normalizedModulePath } from "../frontend/module-paths.zs";
import { DeclarationKind, Parameter, Program, TypeParameter } from "../frontend/parser.zs";
import { functionSymbolIndexAt, moduleSymbolIndex, reexportSymbolIndex } from "../frontend/module-symbols.zs";
import { collectionHasCapacity, collectionHasLength, collectionMethodSignature } from "../frontend/semantic-intrinsics.zs";
import { staticMethodValueAt, symbolVisibleToModule } from "../frontend/semantic-evidence.zs";
import { resolvedMember } from "../frontend/program-metadata.zs";
import { declaredMethodName, samePrefix } from "../frontend/semantic-overloads.zs";
import {
  ModuleCallResolution, ModuleFunctionSignature, ModuleGraph, ModuleResolveNote, ModuleSymbol, ModuleSymbolKind,
} from "../frontend/semantic-model.zs";
import { sourceTypeDisplayName } from "../frontend/semantic-type-identities.zs";
import { isIntrinsicTypeName, threadAttributedTypeSpelling } from "../frontend/semantic-type-shapes.zs";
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
  // The tokens the last check classified, and the text they describe; until
  // the next one finishes, those outside the edited span still apply.
  tokenText: String = "";
  tokens: Array<SemanticToken> = Array<SemanticToken>();
}

// An error a check reports, on the file it names.
struct FileDiagnostic {
  path: String;
  line: usize;
  column: usize;
  length: usize;
  code: String;
  message: String;
  // Published as the diagnostic's related information.
  notes: Array<ModuleResolveNote> = Array<ModuleResolveNote>();
  help: String = "";
}

// One checked entry module, kept between requests.
struct CheckedEntry {
  entryPath: String;
  stale: boolean;
  // Kept with its errors, so a file that has one still answers; none when it
  // could not be loaded.
  project: Option<NativeProject>;
  diagnostics: Array<FileDiagnostic>;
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
  // The rest of an overload set, when the name stands for all of it.
  others: Array<SourceSite> = Array<SourceSite>();
}

// A declaration as written, on one line, and the comments above it.
struct DeclarationText {
  code: String;
  comment: String;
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

// Where `new` is, when the word is the class it builds.
function newExpression(in text: String, in word: Word): Option<usize> {
  let start = word.startByte;
  match (receiverWord(text, word)) {
    some(receiver) => start = receiver.startByte;
    none => {}
  }
  let end = start;
  while (end > 0 && isSpaceByte(text.byteAt(end - 1))) {
    end = end - 1;
  }
  if (end == start || end < 3 || text.copyBytes(end - 3, end) != "new") return Option<usize>.none;
  if (end > 3 && isIdentifierByte(text.byteAt(end - 4))) return Option<usize>.none;
  return Option.some(utf16Between(text, 0, end - 3));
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

function declarationText(in text: String, line: usize, column: usize, stopAtValue: boolean): DeclarationText {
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
  let comment = TextBuffer();
  index = comments.length;
  while (index > 0) {
    index = index - 1;
    comment.append(comments[index]);
    if (index > 0) comment.append(" ");
  }
  return DeclarationText({ code: signature.finish(), comment: comment.finish() });
}

function codeMarkdown(in code: String): String {
  return `\`\`\`z\n${code}\n\`\`\``;
}

function declarationMarkdown(in text: String, line: usize, column: usize, stopAtValue: boolean): String {
  const declaration = declarationText(text, line, column, stopAtValue);
  const code = codeMarkdown(declaration.code);
  return declaration.comment.byteLength > 0 ? `${code}\n\n${declaration.comment}` : code;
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
  if (path == iterationModulePath) return copy iterationModuleSource;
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
    // The built-in module has no file to open.
    definition: path == iterationModulePath
      ? Option<SourceSite>.none
      : Option.some(nameSite(text, path, line, column, name)),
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
      markdown: codeMarkdown(`const ${symbol.name}: ${sourceTypeDisplayName(graph.modules, target.moduleIndex, symbol.valueType)}`),
      definition: Option.some(nameSite(text, path, symbol.line, symbol.column, symbol.name)),
    });
  }
  return declarationAnswer(cache, path, symbol.line, symbol.column, symbol.name, false);
}

// A name with no call or type to choose by, as an import has: every member of
// an overload set, or the one declaration.
function nameAnswer(in cache: SourceCache, in graph: ModuleGraph, moduleIndex: usize, in target: SymbolTarget): Answer {
  if (target.reexport || !graph.modules[target.moduleIndex].symbols[target.symbolIndex].overloaded) {
    return symbolAnswer(cache, graph, target);
  }
  const owner = view graph.modules[target.moduleIndex];
  const name = view owner.symbols[target.symbolIndex].name;
  const text = sourceOf(cache, owner.path);
  let code = TextBuffer();
  let sites = Array<SourceSite>();
  for (const symbol of owner.symbols) {
    if (!symbol.overloaded || symbol.name != name) continue;
    if (target.moduleIndex != moduleIndex
      && !symbolVisibleToModule(graph.modules, target.moduleIndex, moduleIndex, symbol)) continue;
    if (sites.length > 0) code.append("\n");
    const declared = declarationText(text, symbol.line, symbol.column, false);
    code.append(declared.code);
    sites.push(nameSite(text, owner.path, symbol.line, symbol.column, name));
  }
  if (sites.length < 2) return symbolAnswer(cache, graph, target);
  const listed = code.finish();
  const members = codeMarkdown(listed);
  const markdown = `${members}\n\n${sites.length} overloads`;
  const first = copy sites[0];
  let others = Array<SourceSite>();
  let index: usize = 1;
  while (index < sites.length) {
    others.push(copy sites[index]);
    index = index + 1;
  }
  return Answer({ markdown, definition: Option.some(first), others });
}

// A name read as a value: the member of its overload set its type chose.
function valueAnswer(
  in cache: SourceCache,
  in graph: ModuleGraph,
  moduleIndex: usize,
  in target: SymbolTarget,
  offset: usize
): Answer {
  const chosen = graph.modules[moduleIndex].semanticEvidence.overloadValueChoices.get(offset);
  match (in chosen) {
    some(member) => {
      if (!target.reexport && graph.modules[target.moduleIndex].symbols[target.symbolIndex].overloaded) {
        return symbolAnswer(cache, graph, SymbolTarget({
          moduleIndex: target.moduleIndex, symbolIndex: member, reexport: false,
        }));
      }
    }
    none => {}
  }
  return nameAnswer(cache, graph, moduleIndex, target);
}

// A field, method or variant of a type declared in a module. `chosen` ends
// with the emitted name of the overload a use reached, and is empty when none
// is known: the first declaration of the name answers then.
function memberAnswer(
  in cache: SourceCache,
  in project: NativeProject,
  moduleIndex: usize,
  in typeName: String,
  in memberName: String,
  in chosen: String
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
        const emitted = declaredMethodName(project.graph.modules[moduleIndex], typeName, method);
        if (method.overloaded && chosen.byteLength > 0 && !chosen.endsWith(emitted)) continue;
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
  in memberName: String,
  in chosen: String
): Option<Answer> {
  match (declaredSymbol(project.graph, moduleIndex, typeName)) {
    some(target) => {
      const declared = symbolAt(project.graph, target);
      return memberAnswer(cache, project, target.moduleIndex, declared.name, memberName, chosen);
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

function parameterList(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in modes: Array<String>,
  in names: Array<String>,
  in types: Array<String>
): String {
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
    output.append(sourceTypeDisplayName(graph.modules, moduleIndex, types[index]));
    index = index + 1;
  }
  return output.finish();
}

function signatureMarkdown(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in signature: ModuleFunctionSignature,
  in displayName: String
): String {
  let output = TextBuffer();
  if (signature.asynchronous) output.append("async ");
  output.append("function ");
  output.append(displayName);
  output.append("(");
  output.append(parameterList(graph, moduleIndex, signature.parameterModes, Array<String>(), signature.parameterTypes));
  output.append("): ");
  output.append(sourceTypeDisplayName(graph.modules, moduleIndex, signature.returnType));
  if (signature.errorType.byteLength > 0) {
    output.append(" throws ");
    output.append(sourceTypeDisplayName(graph.modules, moduleIndex, signature.errorType));
  }
  const code = output.finish();
  return codeMarkdown(code);
}

// A call the compiler provides or a header declares, from its checked shape.
function resolutionMarkdown(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in resolution: ModuleCallResolution,
  in names: Array<String>,
  in displayName: String
): String {
  let output = TextBuffer();
  if (resolution.asynchronous) output.append("async ");
  output.append("function ");
  output.append(displayName);
  output.append("(");
  output.append(parameterList(graph, moduleIndex, resolution.parameterModes, names, resolution.parameterTypes));
  output.append("): ");
  output.append(sourceTypeDisplayName(graph.modules, moduleIndex, resolution.returnType));
  if (resolution.errorType.byteLength > 0) {
    output.append(" throws ");
    output.append(sourceTypeDisplayName(graph.modules, moduleIndex, resolution.errorType));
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

// The names a header gives the parameters of the function or C++ method a
// call reached; overloads differ in their parameter types.
function foreignParameterNames(in symbol: ModuleSymbol, in resolution: ModuleCallResolution, in name: String): Array<String> {
  match (in symbol.functionSignature) {
    some(signature) => return copy signature.parameterNames;
    none => {}
  }
  match (in symbol.typeSignature) {
    some(signature) => {
      for (const method of signature.methods) {
        const types = view method.signature.parameterTypes;
        if (method.name == name && types.length == resolution.parameterTypes.length
          && samePrefix(types, resolution.parameterTypes, types.length)) {
          return copy method.signature.parameterNames;
        }
      }
    }
    none => {}
  }
  return Array<String>();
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
  let parameterNames = Array<String>();
  if (
    resolution.targetModuleIndex < graph.modules.length
    && resolution.targetSymbolIndex < graph.modules[resolution.targetModuleIndex].symbols.length
  ) {
    const symbol = view graph.modules[resolution.targetModuleIndex].symbols[resolution.targetSymbolIndex];
    if (header.byteLength == 0) header = copy symbol.foreignHeader;
    if (header.byteLength > 0) parameterNames = foreignParameterNames(symbol, resolution, word.text);
    if (header.byteLength == 0 && resolution.kind != "standard" && resolution.kind != "intrinsic") {
      // A member of an overload set is the one the call reached, not the
      // last declaration of its name.
      const resolved = symbol.overloaded
        ? Option.some(SymbolTarget({
          moduleIndex: resolution.targetModuleIndex,
          symbolIndex: resolution.targetSymbolIndex,
          reexport: false,
        }))
        : declaredSymbol(graph, resolution.targetModuleIndex, symbol.name);
      match (resolved) {
        some(target) => {
          const declared = symbolAt(graph, target);
          // The word is the function's own name or an import's name for it.
          if (declared.name == word.text || declared.kind == ModuleSymbolKind.functionSymbol) {
            return symbolAnswer(cache, graph, target);
          }
          match (memberAnswer(cache, project, target.moduleIndex, declared.name, word.text, resolution.targetName)) {
            some(answer) => return answer;
            none => {}
          }
        }
        none => {}
      }
    }
  }
  if (header.byteLength > 0) {
    return Answer({
      markdown: resolutionMarkdown(graph, moduleIndex, resolution, parameterNames, word.text),
      definition: contractFunctionSite(cache, project, moduleIndex, header, word.text),
    });
  }
  let displayName = copy resolution.targetName;
  if (displayName.byteLength == 0) displayName = copy word.text;
  return Answer({
    markdown: resolutionMarkdown(graph, moduleIndex, resolution, Array<String>(), displayName),
    definition: Option<SourceSite>.none,
  });
}

// The overloaded constructor a `new` expression at `offset` runs.
function constructorAnswer(in cache: SourceCache, in graph: ModuleGraph, moduleIndex: usize, offset: usize): Option<Answer> {
  const evidence = view graph.modules[moduleIndex].semanticEvidence;
  const recorded = evidence.callResolutionIndices.get(offset);
  const index: usize = match (in recorded) {
    some(found) => found;
    none => return Option<Answer>.none;
  };
  const resolution = view evidence.callResolutions[index];
  if (resolution.kind != "constructor" || resolution.targetModuleIndex >= graph.modules.length) return Option<Answer>.none;
  const owner = view graph.modules[resolution.targetModuleIndex];
  if (resolution.targetSymbolIndex >= owner.symbols.length) return Option<Answer>.none;
  match (resolvedMember(owner.symbols[resolution.targetSymbolIndex], resolution)) {
    some(member) => {
      if (!member.overloaded) return Option<Answer>.none;
      return Option.some(declarationAnswer(cache, owner.path, member.line, member.column, "constructor", false));
    }
    none => return Option<Answer>.none;
  }
}

// The word names a declaration where it is declared.
function declaredHereAnswer(in cache: SourceCache, in project: NativeProject, moduleIndex: usize, in word: Word): Option<Answer> {
  const graph = view project.graph;
  const program = view project.modules[moduleIndex].program;
  for (const declaration of program.imports) {
    for (const binding of declaration.bindings) {
      if (binding.line != word.line || binding.localName != word.text) continue;
      match (declaredSymbol(graph, moduleIndex, binding.localName)) {
        some(target) => return Option.some(nameAnswer(cache, graph, moduleIndex, target));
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
        some(target) => return Option.some(nameAnswer(cache, graph, moduleIndex, target));
        none => {}
      }
    }
  }
  for (const declaration of program.declarations) {
    if (declaration.name != word.text || declaration.line != word.line || declaration.column > word.column) continue;
    if (declaration.overloaded) {
      const member = functionSymbolIndexAt(graph.modules[moduleIndex], declaration.name, declaration.offset);
      if (member < graph.modules[moduleIndex].symbols.length) {
        return Option.some(symbolAnswer(cache, graph, SymbolTarget({ moduleIndex, symbolIndex: member, reexport: false })));
      }
    }
    match (declaredSymbol(graph, moduleIndex, declaration.name)) {
      some(target) => return Option.some(symbolAnswer(cache, graph, target));
      none => {}
    }
  }
  for (const aggregate of program.aggregates) {
    for (const field of aggregate.fields) {
      if (field.name == word.text && field.line == word.line && field.column <= word.column) {
        return memberAnswer(cache, project, moduleIndex, aggregate.name, word.text, "");
      }
    }
    for (const method of aggregate.methods) {
      if (method.name == word.text && method.line == word.line && method.column <= word.column) {
        const declared = declaredMethodName(graph.modules[moduleIndex], aggregate.name, method);
        return memberAnswer(cache, project, moduleIndex, aggregate.name, word.text, declared);
      }
    }
  }
  for (const declaredTrait of program.traits) {
    for (const method of declaredTrait.methods) {
      if (method.name == word.text && method.line == word.line && method.column <= word.column) {
        return memberAnswer(cache, project, moduleIndex, declaredTrait.name, word.text, "");
      }
    }
  }
  for (const declaration of program.enums) {
    for (const variant of declaration.variants) {
      if (variant.name == word.text && variant.line == word.line && variant.column <= word.column) {
        return memberAnswer(cache, project, moduleIndex, declaration.name, word.text, "");
      }
    }
  }
  return Option<Answer>.none;
}

// The start of the function, method or constructor whose body holds
// `offset`: the latest one declared before it.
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
    for (const initializer of aggregate.constructors) {
      if (initializer.offset <= offset && initializer.offset > start) start = initializer.offset;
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
    for (const initializer of aggregate.constructors) {
      if (initializer.offset == start) parameters = copy initializer.parameters;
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

function typedAnswer(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in word: Word,
  in typeName: String,
  keyword: String,
  definition: Option<SourceSite>
): Answer {
  let code = `${word.text}: ${sourceTypeDisplayName(graph.modules, moduleIndex, typeName)}`;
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
  const chosen = match (staticMethodValueAt(evidence, word.offset)) {
    some(value) => copy value.name;
    none => "";
  };
  let ownerType = "";
  match (evidence.expressionResolutionIndices.get(receiver.offset)) {
    some(found) => {
      const index: usize = found;
      const resolution = view evidence.expressionResolutions[index];
      for (const identity of resolution.typeIdentities) {
        if (identity.targetModuleIndex >= graph.modules.length) continue;
        if (identity.targetSymbolIndex >= graph.modules[identity.targetModuleIndex].symbols.length) continue;
        const typeSymbol = view graph.modules[identity.targetModuleIndex].symbols[identity.targetSymbolIndex];
        match (memberAnswer(cache, project, identity.targetModuleIndex, typeSymbol.name, word.text, chosen)) {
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
    match (typeMemberAnswer(cache, project, moduleIndex, owner, word.text, chosen)) {
      some(answer) => return Option.some(answer);
      none => {}
    }
    // A method the compiler provides on Array, String, Map, a number, ...
    match (collectionMethodSignature(ownerType, word.text)) {
      some(signature) => {
        const displayName = `${sourceTypeDisplayName(graph.modules, moduleIndex, ownerType)}.${word.text}`;
        return Option.some(Answer({
          markdown: signatureMarkdown(graph, moduleIndex, signature, displayName),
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
    return typeMemberAnswer(cache, project, moduleIndex, receiver.text, word.text, chosen);
  }
  match (in symbol.targetModule) {
    some(target) => {
      match (declaredSymbol(graph, target, word.text)) {
        some(declared) => return Option.some(valueAnswer(cache, graph, moduleIndex, declared, word.offset));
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
  // A parameter of the innermost closure around the word that names it hides
  // what is bound outside that closure.
  let closure = evidence.closureScopes.length;
  let parameter: usize = 0;
  let candidate: usize = 0;
  while (candidate < evidence.closureScopes.length) {
    const extent = view evidence.closureScopes[candidate];
    if (
      extent.offset < word.offset && word.offset < extent.endOffset
      && (closure == evidence.closureScopes.length || extent.offset > evidence.closureScopes[closure].offset)
    ) {
      let named: usize = 0;
      while (named < extent.parameterNames.length && named < extent.parameterTypes.length) {
        if (extent.parameterNames[named] == word.text) {
          closure = candidate;
          parameter = named;
        }
        named = named + 1;
      }
    }
    candidate = candidate + 1;
  }
  if (
    closure < evidence.closureScopes.length
    && (nearest == evidence.bindingResolutions.length
      || evidence.bindingResolutions[nearest].offset < evidence.closureScopes[closure].offset)
  ) {
    const extent = view evidence.closureScopes[closure];
    return Option.some(LocalName({
      typeName: copy extent.parameterTypes[parameter],
      keyword: "",
      site: SourceSite({
        path: copy path,
        line: extent.parameterLines[parameter],
        column: extent.parameterColumns[parameter],
        length: word.endByte - word.startByte,
      }),
    }));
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
      return Option.some(typedAnswer(project.graph, moduleIndex, word, typeName, copy local.keyword, Option.some(site)));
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
  match (newExpression(text, word)) {
    some(offset) => {
      match (constructorAnswer(cache, graph, moduleIndex, offset)) {
        some(answer) => return Option.some(answer);
        none => {}
      }
    }
    none => {}
  }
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
      return Option.some(typedAnswer(graph, moduleIndex, word, expressionType, "", Option<SourceSite>.none));
    }
    none => {}
  }
  for (const binding of evidence.bindingResolutions) {
    if (binding.offset == word.offset && binding.name == word.text) {
      const site = SourceSite({
        path: copy path, line: binding.line, column: binding.column, length: word.endByte - word.startByte,
      });
      return Option.some(typedAnswer(graph, moduleIndex, word, binding.typeName, binding.mutableBinding ? "let" : "const", Option.some(site)));
    }
  }
  match (localAnswer(project, moduleIndex, word, expressionType)) {
    some(answer) => return Option.some(answer);
    none => {}
  }
  match (declaredSymbol(graph, moduleIndex, word.text)) {
    some(target) => {
      return Option.some(valueAnswer(cache, graph, moduleIndex, target, word.offset));
    }
    none => {}
  }
  if (expressionType.byteLength == 0) return Option<Answer>.none;
  return Option.some(typedAnswer(graph, moduleIndex, word, expressionType, "", Option<SourceSite>.none));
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
      // A contract spells its types itself, so any module of the graph displays them.
      const graph = view project.graph;
      let signature = `function ${declared.name}(${parameterList(graph, graph.entry, modes, names, types)}): ${sourceTypeDisplayName(graph.modules, graph.entry, declared.returnType)}`;
      match (in declared.errorType) {
        some(error) => signature = `${signature} throws ${sourceTypeDisplayName(graph.modules, graph.entry, error)}`;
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

// The caret count two lines past the line ending at `start`: the span a
// located line underlines. 1 when that line is not a caret line.
function caretLength(in message: String, start: usize): usize {
  let cursor = start;
  let lineNumber: usize = 0;
  while (cursor < message.byteLength && lineNumber < 2) {
    if (message.byteAt(cursor) == 10) lineNumber = lineNumber + 1;
    cursor = cursor + 1;
  }
  const caretLine = message.copyBytes(cursor, message.byteLength);
  if (lineNumber < 2 || !caretLine.startsWith("  | ")) return 1;
  let length: usize = 0;
  cursor = cursor + 4;
  while (cursor < message.byteLength && message.byteAt(cursor) != 10) {
    if (message.byteAt(cursor) == 94) length = length + 1;
    cursor = cursor + 1;
  }
  if (length == 0) return 1;
  return length;
}

// A `path:line:column: text` line of a check's message.
struct LocatedLine {
  path: String;
  line: usize;
  column: usize;
  text: String;
}

// The line of `message` from `start` to `end`, when it starts at a location.
function locatedLine(in message: String, start: usize, end: usize): Option<LocatedLine> {
  let index = start + 1;
  while (index < end) {
    if (message.byteAt(index) == 58) {
      const lineEnd = digitsEnd(message, index + 1);
      const columnEnd = digitsEnd(message, lineEnd + 1);
      if (
        lineEnd > index + 1 && lineEnd < end && message.byteAt(lineEnd) == 58
        && columnEnd > lineEnd + 1 && columnEnd + 1 < end
        && message.byteAt(columnEnd) == 58 && message.byteAt(columnEnd + 1) == 32
      ) {
        return Option.some(LocatedLine({
          path: message.copyBytes(start, index),
          line: parsedNumber(message, index + 1, lineEnd),
          column: parsedNumber(message, lineEnd + 1, columnEnd),
          text: message.copyBytes(columnEnd + 2, end),
        }));
      }
    }
    index = index + 1;
  }
  return Option<LocatedLine>.none;
}

// A source line (`12 | ...`) or caret line (`  | ^^^`) under a located line.
function isExcerptLine(in text: String): boolean {
  if (text.startsWith("  | ")) return true;
  const digits = digitsEnd(text, 0);
  return digits > 0 && digits + 3 <= text.byteLength && text.byteAt(digits) == 32
    && text.byteAt(digits + 1) == 124 && text.byteAt(digits + 2) == 32;
}

function lineEndAt(in message: String, start: usize): usize {
  let end = start;
  while (end < message.byteLength && message.byteAt(end) != 10) {
    end = end + 1;
  }
  return end;
}

// A failed check's message as `z check` prints it: `path:line:column:
// error[code]: message`, the source line, then a caret under each column of
// the span. Each `path:line:column: note: message` after it, in the same
// shape, and a `help: ` line are kept. A message with no position lands at
// the checked file's start.
function parsedDiagnostic(in message: String, in entryPath: String): FileDiagnostic {
  const firstLineEnd = lineEndAt(message, 0);
  match (locatedLine(message, 0, firstLineEnd)) {
    some(located) => {
      let rest = copy located.text;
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
      let diagnostic = FileDiagnostic({
        path: normalizedModulePath(located.path),
        line: located.line,
        column: located.column,
        length: caretLength(message, firstLineEnd),
        code,
        message: rest,
      });
      let start = firstLineEnd;
      while (start < message.byteLength) {
        start = start + 1;
        const end = lineEndAt(message, start);
        const text = message.copyBytes(start, end);
        if (text.startsWith("help: ")) {
          diagnostic.help = text.copyBytes(6, text.byteLength);
        } else if (!isExcerptLine(text)) {
          match (locatedLine(message, start, end)) {
            some(note) => {
              if (note.text.startsWith("note: ")) diagnostic.notes.push(ModuleResolveNote({
                path: normalizedModulePath(note.path),
                line: note.line,
                column: note.column,
                length: caretLength(message, end),
                message: note.text.copyBytes(6, note.text.byteLength),
              }));
            }
            none => {}
          }
        }
        start = end;
      }
      return diagnostic;
    }
    none => {}
  }
  return FileDiagnostic({ path: copy entryPath, line: 1, column: 1, length: 1, code: "", message: copy message });
}

// What `z check` does for one entry module, keeping the checked project with
// its errors.
function checkedProject(in entryPath: String, inout cache: SourceCache): NativeProject throws String {
  let project = try loadCachedProject(entryPath, Option<String>.none, false, inout cache);
  if (project.errors.length > 0) return project;
  match (attempt validateExecutableEntry(project, false)) {
    success => {}
    failure(message) => {
      project.errors.push(message);
      return project;
    }
  }
  match (attempt lowerModules(project.modules, project.graph)) {
    success(_) => {}
    failure(message) => project.errors.push(message);
  }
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

// Every entry's errors on `path`, once each.
function diagnosticsJson(in state: ServerState, in path: String): String {
  let output = TextBuffer();
  output.append("[");
  let written = Array<String>();
  for (const entry of state.entries) {
    for (const diagnostic of entry.diagnostics) {
      if (diagnostic.path != path) continue;
      let item = `{"range":${rangeJson(diagnostic.line, diagnostic.column, diagnostic.length)},"severity":1,"source":"z"`;
      if (diagnostic.code.byteLength > 0) item = `${item},"code":${quoted(diagnostic.code)}`;
      // As Stage 0's server: the help follows the message, and is data too.
      if (diagnostic.help.byteLength > 0) {
        const shown = `${diagnostic.message}\nhelp: ${diagnostic.help}`;
        item = `${item},"message":${quoted(shown)}`;
        item = `${item},"data":{"helps":[${quoted(diagnostic.help)}]}`;
      } else {
        item = `${item},"message":${quoted(diagnostic.message)}`;
      }
      if (diagnostic.notes.length > 0) {
        let related = TextBuffer();
        let separator = "";
        for (const note of diagnostic.notes) {
          related.append(separator);
          separator = ",";
          const noteUri = uriForPath(state, note.path);
          related.append(`{"location":{"uri":${quoted(noteUri)},"range":${rangeJson(note.line, note.column, note.length)}},"message":${quoted(note.message)}}`);
        }
        item = `${item},"relatedInformation":[${related.finish()}]`;
      }
      item = `${item}}`;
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

function addDiagnosedPaths(inout paths: Array<String>, in entry: CheckedEntry): void {
  for (const diagnostic of entry.diagnostics) { addPath(inout paths, diagnostic.path); }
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
  // The files that had an error, those that have one, and each open file the
  // check read.
  let paths = Array<String>();
  addDiagnosedPaths(inout paths, state.entries[at]);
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
      let diagnostics = Array<FileDiagnostic>();
      for (const message of project.errors) { diagnostics.push(parsedDiagnostic(message, entryPath)); }
      state.entries[at].diagnostics = diagnostics;
      state.entries[at].project = Option.some(project);
    }
    failure(message) => {
      // The paths the last check that loaded read are kept: an edit to one of
      // them may fix this.
      let diagnostics = Array<FileDiagnostic>();
      diagnostics.push(parsedDiagnostic(message, entryPath));
      state.entries[at].diagnostics = diagnostics;
      state.entries[at].project = Option<NativeProject>.none;
    }
  }
  addDiagnosedPaths(inout paths, state.entries[at]);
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

// Whether the entry's last check that loaded read the module.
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
    if (entrySucceeded(entry) && readsModule(entry, modulePath)) return true;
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
    if (entrySucceeded(state.entries[index])) {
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
  if (entry.diagnostics.length > 0) return false;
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
    diagnostics: Array<FileDiagnostic>(),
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
// entry that could not be loaded.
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

// --- semantic tokens ---------------------------------------------------

// Stage 0's legend (compiler/src/language-service.ts), so the editor colors
// either server's tokens alike.
const TOKEN_NAMESPACE: usize = 0;
const TOKEN_TYPE: usize = 1;
const TOKEN_CLASS: usize = 2;
const TOKEN_ENUM: usize = 3;
const TOKEN_FUNCTION: usize = 4;
const TOKEN_METHOD: usize = 5;
const TOKEN_PROPERTY: usize = 6;
const TOKEN_VARIABLE: usize = 7;
const TOKEN_PARAMETER: usize = 8;
const TOKEN_INTERFACE: usize = 9;
const TOKEN_ENUM_MEMBER: usize = 10;
const TOKEN_KEYWORD: usize = 11;
const TOKEN_MODIFIER: usize = 12;
const TOKEN_TYPE_PARAMETER: usize = 13;
const NO_TOKEN: usize = 255;
const NO_MODIFIERS: usize = 0;
const DECLARATION: usize = 1;
const READONLY: usize = 2;
const DEFAULT_LIBRARY: usize = 4;

struct TokenClass {
  kind: usize;
  modifiers: usize;
}

// A classified name: its first byte in the document, its length in bytes,
// and its legend type and modifier bits.
struct SemanticToken {
  start: usize;
  length: usize;
  kind: usize;
  modifiers: usize;
}

// One document's tokens and what is known of each so far.
struct TokenTable {
  tokens: Array<Token>;
  starts: Array<usize>;
  // The first token on or after each one-based line.
  lineStarts: Array<usize>;
  // The innermost bracket open around each token, or the token count.
  enclosing: Array<usize>;
  kinds: Array<usize>;
  modifiers: Array<usize>;
}

function tokenClass(kind: usize, modifiers: usize): Option<TokenClass> {
  return Option.some(TokenClass({ kind, modifiers }));
}

function tokenTable(in text: String, in tokens: Array<Token>): TokenTable {
  let starts = Array<usize>();
  let lineStarts = Array<usize>();
  let enclosing = Array<usize>();
  let open = Array<usize>();
  let kinds = Array<usize>();
  let modifiers = Array<usize>();
  // The lexer counts offsets in UTF-16 units.
  let byte: usize = 0;
  let units: usize = 0;
  let index: usize = 0;
  while (index < tokens.length) {
    while (units < tokens[index].offset && byte < text.byteLength) {
      const lead = text.byteAt(byte);
      units = units + utf16Units(lead);
      byte = byte + utf8Length(lead);
    }
    starts.push(byte);
    while (lineStarts.length <= tokens[index].line) {
      lineStarts.push(index);
    }
    enclosing.push(open.length > 0 ? open[open.length - 1] : tokens.length);
    const kind = tokens[index].kind;
    if (kind == TokenKind.leftParen || kind == TokenKind.leftBrace || kind == TokenKind.leftBracket) {
      open.push(index);
    } else if (
      (kind == TokenKind.rightParen || kind == TokenKind.rightBrace || kind == TokenKind.rightBracket)
      && open.length > 0
    ) {
      open.pop();
    }
    kinds.push(NO_TOKEN);
    modifiers.push(0);
    index = index + 1;
  }
  return TokenTable({ tokens: copy tokens, starts, lineStarts, enclosing, kinds, modifiers });
}

function classify(inout table: TokenTable, index: usize, kind: usize, modifiers: usize): void {
  if (table.kinds[index] != NO_TOKEN) return;
  table.kinds[index] = kind;
  table.modifiers[index] = modifiers;
}

// `@thread(main)`, `@abi(c, name: "f")`, `@raw(c)` and `@if(target.macos)`,
// read as Stage 0 reads them: the attribute as a modifier, a thread as the
// `thread.main` property it names, a language as a keyword, `name:` as a
// label, and an `@if` fact as a property of `target`.
function classifyAttributes(inout table: TokenTable): void {
  let index: usize = 0;
  while (index + 2 < table.tokens.length) {
    const name = copy table.tokens[index + 1].text;
    const attribute = name == "thread" || name == "abi" || name == "raw" || name == "if";
    if (table.tokens[index].kind != TokenKind.at || table.tokens[index + 2].kind != TokenKind.leftParen || !attribute) {
      index = index + 1;
      continue;
    }
    classify(inout table, index, TOKEN_MODIFIER, 0);
    classify(inout table, index + 1, TOKEN_MODIFIER, 0);
    const line = table.tokens[index].line;
    let depth: usize = 0;
    let cursor = index + 2;
    while (cursor < table.tokens.length && table.tokens[cursor].line == line) {
      const kind = table.tokens[cursor].kind;
      const text = copy table.tokens[cursor].text;
      const next = cursor + 1 < table.tokens.length ? table.tokens[cursor + 1].kind : TokenKind.eof;
      if (kind == TokenKind.leftParen) {
        depth = depth + 1;
      } else if (kind == TokenKind.rightParen) {
        depth = depth - 1;
        if (depth == 0) break;
      } else if (name == "thread" && (text == "main" || text == "any")) {
        classify(inout table, cursor, TOKEN_PROPERTY, READONLY + DEFAULT_LIBRARY);
      } else if (name == "if" && text == "target" && next == TokenKind.dot) {
        classify(inout table, cursor, TOKEN_NAMESPACE, DEFAULT_LIBRARY);
      } else if (name == "if" && cursor >= 2 && table.tokens[cursor - 1].kind == TokenKind.dot
        && table.tokens[cursor - 2].text == "target") {
        classify(inout table, cursor, TOKEN_PROPERTY, READONLY + DEFAULT_LIBRARY);
      } else if ((name == "raw" && (text == "c" || text == "cpp" || text == "objc")) || (name == "abi" && text == "c")) {
        classify(inout table, cursor, TOKEN_KEYWORD, 0);
      } else if (name == "abi" && text == "name" && next == TokenKind.colon) {
        classify(inout table, cursor, TOKEN_PARAMETER, 0);
      }
      cursor = cursor + 1;
    }
    index = cursor;
  }
}

function isDeclarationKeyword(in text: String): boolean {
  return text == "function" || text == "struct" || text == "class" || text == "enum" || text == "trait"
    || text == "constructor";
}

function isModifierKeyword(in text: String): boolean {
  return text == "public" || text == "internal" || text == "private" || text == "readonly" || text == "static";
}

// `move (...)` before a closure's `=>`, return type or `throws`.
function isCaptureList(in tokens: Array<Token>, index: usize): boolean {
  let cursor = index + 2;
  let depth: usize = 1;
  while (cursor < tokens.length && depth > 0) {
    if (tokens[cursor].kind == TokenKind.leftParen) depth = depth + 1;
    if (tokens[cursor].kind == TokenKind.rightParen) depth = depth - 1;
    cursor = cursor + 1;
  }
  if (cursor >= tokens.length) return false;
  const after = tokens[cursor].kind;
  return after == TokenKind.fatArrow || after == TokenKind.colon || after == TokenKind.throwsKeyword;
}

// Keywords as Stage 0 colors them: reserved words but the declaration ones,
// which keep their grammar scopes; visibility and storage words as
// modifiers; and identifiers their context makes keywords.
function classifyKeywords(inout table: TokenTable): void {
  let index: usize = 0;
  while (index < table.tokens.length) {
    const previous = index > 0 ? table.tokens[index - 1].kind : TokenKind.eof;
    if (previous == TokenKind.dot) {
      index = index + 1;
      continue;
    }
    const text = copy table.tokens[index].text;
    const next = index + 1 < table.tokens.length ? table.tokens[index + 1].kind : TokenKind.eof;
    let nextText = "";
    if (index + 1 < table.tokens.length) nextText = copy table.tokens[index + 1].text;
    let previousText = "";
    if (index > 0) previousText = copy table.tokens[index - 1].text;
    if (table.tokens[index].kind != TokenKind.identifier) {
      match (keywordKind(text)) {
        some(_) => {
          if (isModifierKeyword(text)) {
            classify(inout table, index, TOKEN_MODIFIER, 0);
          } else if (!isDeclarationKeyword(text) && text != "true" && text != "false" && text != "null") {
            classify(inout table, index, TOKEN_KEYWORD, 0);
          }
        }
        none => {}
      }
    } else if (text == "move" && next == TokenKind.leftParen && isCaptureList(table.tokens, index)) {
      classify(inout table, index, TOKEN_MODIFIER, 0);
    } else if (
      text == "this"
      || (text == "super" && next == TokenKind.dot)
      || ((text == "copy" || text == "move" || text == "view") && (next == TokenKind.identifier || next == TokenKind.ellipsis))
      || (text == "type" && next == TokenKind.identifier)
      || (text == "test" && next == TokenKind.string)
      || (text == "task" && next == TokenKind.identifier)
      || (text == "on" && previousText == "task")
      || (text == "raw" && (nextText == "c" || nextText == "cpp" || nextText == "objc"))
      || ((text == "c" || text == "cpp" || text == "objc") && previousText == "raw")
      || (text == "extends" && previous == TokenKind.identifier && next == TokenKind.identifier)
      || (text == "override" && (next == TokenKind.functionKeyword || next == TokenKind.asyncKeyword || next == TokenKind.staticKeyword))
      || (text == "declare" && nextText == "module")
      || (text == "module" && previousText == "declare")
      // A match's wildcard arm, or a discarded element of an array pattern.
      || (text == "_" && next == TokenKind.fatArrow)
      || (
        text == "_"
        && (next == TokenKind.comma || next == TokenKind.rightBracket)
        && table.enclosing[index] < table.tokens.length
        && table.tokens[table.enclosing[index]].kind == TokenKind.leftBracket
      )
    ) {
      classify(inout table, index, TOKEN_KEYWORD, 0);
    }
    index = index + 1;
  }
}

// The first unclassified identifier named `name` at or after a declaration's
// line and column: the parser records where a declaration starts, which can
// be its `export` or keyword.
function classifyDeclared(inout table: TokenTable, line: usize, column: usize, in name: String, kind: usize, modifiers: usize): void {
  if (line >= table.lineStarts.length) return;
  let index = table.lineStarts[line];
  while (index < table.tokens.length && table.tokens[index].line == line) {
    if (
      table.kinds[index] == NO_TOKEN
      && table.tokens[index].kind == TokenKind.identifier
      && table.tokens[index].column >= column
      && table.tokens[index].text == name
    ) {
      table.kinds[index] = kind;
      table.modifiers[index] = modifiers;
      return;
    }
    index = index + 1;
  }
}

function classifyParts(inout table: TokenTable, in parameters: Array<Parameter>, in typeParameters: Array<TypeParameter>): void {
  for (const parameter of typeParameters) {
    classifyDeclared(inout table, parameter.line, parameter.column, parameter.name, TOKEN_TYPE_PARAMETER, DECLARATION);
  }
  for (const parameter of parameters) {
    // A method's receiver is the keyword `this`.
    if (parameter.name == "this") continue;
    classifyDeclared(inout table, parameter.line, parameter.column, parameter.name, TOKEN_PARAMETER, DECLARATION);
  }
}

function symbolClass(in symbol: ModuleSymbol): Option<TokenClass> {
  if (symbol.kind == ModuleSymbolKind.constantSymbol) return tokenClass(TOKEN_VARIABLE, READONLY);
  if (symbol.kind == ModuleSymbolKind.functionSymbol) return tokenClass(TOKEN_FUNCTION, 0);
  if (symbol.kind == ModuleSymbolKind.classSymbol) return tokenClass(TOKEN_CLASS, 0);
  if (symbol.kind == ModuleSymbolKind.traitSymbol) return tokenClass(TOKEN_INTERFACE, 0);
  if (symbol.kind == ModuleSymbolKind.enumSymbol) return tokenClass(TOKEN_ENUM, 0);
  if (symbol.kind == ModuleSymbolKind.namespaceSymbol) return tokenClass(TOKEN_NAMESPACE, 0);
  if (symbol.kind == ModuleSymbolKind.structSymbol || symbol.kind == ModuleSymbolKind.typeAliasSymbol) {
    return tokenClass(TOKEN_TYPE, 0);
  }
  return Option<TokenClass>.none;
}

function isUppercase(in name: String): boolean {
  return name.byteLength > 0 && name.byteAt(0) >= 65 && name.byteAt(0) <= 90;
}

// A std module or value imported by name: no Z module, header or signature
// stands behind it.
function isStandardValueImport(in symbol: ModuleSymbol): boolean {
  const forwarded = match (in symbol.targetModule) {
    some(_) => true;
    none => false;
  };
  if (forwarded || symbol.kind != ModuleSymbolKind.importedSymbol || symbol.foreignHeader.byteLength > 0) return false;
  const callable = match (in symbol.functionSignature) {
    some(_) => true;
    none => false;
  };
  const typed = match (in symbol.typeSignature) {
    some(_) => true;
    none => false;
  };
  return !callable && !typed && symbol.valueType.byteLength == 0 && !isUppercase(symbol.name);
}

// A name a module declares or imports, through imports and re-exports, or a
// type the compiler provides.
function moduleNameClass(in graph: ModuleGraph, moduleIndex: usize, in name: String): Option<TokenClass> {
  const own = moduleSymbolIndex(graph.modules[moduleIndex], name);
  if (own < graph.modules[moduleIndex].symbols.length) {
    const symbol = view graph.modules[moduleIndex].symbols[own];
    if (symbol.kind == ModuleSymbolKind.namespaceSymbol) {
      return tokenClass(TOKEN_NAMESPACE, symbol.importedName.startsWith("std/") ? DEFAULT_LIBRARY : NO_MODIFIERS);
    }
    if (symbol.standardTypeName.byteLength > 0) return tokenClass(TOKEN_TYPE, DEFAULT_LIBRARY);
    // A std or header import ends outside the program's Z modules.
    const external = match (in symbol.targetModule) {
      some(_) => false;
      none => symbol.kind == ModuleSymbolKind.importedSymbol;
    };
    if (external) {
      const bits = symbol.foreignHeader.byteLength == 0 ? DEFAULT_LIBRARY : NO_MODIFIERS;
      match (in symbol.functionSignature) {
        some(_) => return tokenClass(TOKEN_FUNCTION, bits);
        none => {}
      }
      match (in symbol.typeSignature) {
        some(_) => return tokenClass(TOKEN_TYPE, bits);
        none => {}
      }
      if (symbol.valueType.byteLength > 0) return tokenClass(TOKEN_VARIABLE, READONLY + bits);
      if (bits == DEFAULT_LIBRARY) {
        // A std type, such as `TaskScope`, or module value, such as `thread`.
        return tokenClass(isUppercase(name) ? TOKEN_TYPE : TOKEN_NAMESPACE, DEFAULT_LIBRARY);
      }
    }
  }
  match (declaredSymbol(graph, moduleIndex, name)) {
    some(target) => {
      const symbol = symbolAt(graph, target);
      return symbolClass(symbol);
    }
    none => {}
  }
  if (
    isIntrinsicTypeName(name) || name == "Array" || name == "Option" || name == "Result" || name == "Slice"
    || name == "Task" || name == "Weak"
  ) {
    return tokenClass(TOKEN_TYPE, DEFAULT_LIBRARY);
  }
  return Option<TokenClass>.none;
}

// A field, method or variant a module's source declares on a type.
function declaredMemberClass(in program: Program, in typeName: String, in memberName: String): Option<TokenClass> {
  for (const aggregate of program.aggregates) {
    if (aggregate.name != typeName) continue;
    for (const field of aggregate.fields) {
      if (field.name == memberName) return tokenClass(TOKEN_PROPERTY, field.readonlyField ? READONLY : NO_MODIFIERS);
    }
    for (const method of aggregate.methods) {
      if (method.name == memberName) return tokenClass(TOKEN_METHOD, 0);
    }
  }
  for (const declaredTrait of program.traits) {
    if (declaredTrait.name != typeName) continue;
    for (const method of declaredTrait.methods) {
      if (method.name == memberName) return tokenClass(TOKEN_METHOD, 0);
    }
  }
  for (const declaration of program.enums) {
    if (declaration.name != typeName) continue;
    for (const variant of declaration.variants) {
      if (variant.name == memberName) return tokenClass(TOKEN_ENUM_MEMBER, 0);
    }
  }
  return Option<TokenClass>.none;
}

// A member of the type a name refers to in a module: in its source, or in the
// signature its header gives it.
function typeMemberClass(in project: NativeProject, moduleIndex: usize, in typeName: String, in memberName: String): Option<TokenClass> {
  match (declaredSymbol(project.graph, moduleIndex, typeName)) {
    some(target) => {
      const declared = symbolAt(project.graph, target);
      match (declaredMemberClass(project.modules[target.moduleIndex].program, declared.name, memberName)) {
        some(found) => return Option.some(found);
        none => {}
      }
      match (in declared.typeSignature) {
        some(signature) => {
          for (const field of signature.fields) {
            if (field.name == memberName) return tokenClass(TOKEN_PROPERTY, 0);
          }
          for (const method of signature.methods) {
            if (method.name == memberName) return tokenClass(TOKEN_METHOD, 0);
          }
          for (const variant of signature.variants) {
            if (variant.name == memberName) return tokenClass(TOKEN_ENUM_MEMBER, 0);
          }
        }
        none => {}
      }
    }
    none => {}
  }
  return Option<TokenClass>.none;
}

// The type whose method or constructor holds `offset`, for `this`.
function enclosingTypeName(in project: NativeProject, moduleIndex: usize, offset: usize): String {
  const start = enclosingFunctionStart(project, moduleIndex, offset);
  for (const aggregate of project.modules[moduleIndex].program.aggregates) {
    for (const method of aggregate.methods) {
      if (method.offset == start) return copy aggregate.name;
    }
    for (const initializer of aggregate.constructors) {
      if (initializer.offset == start) return copy aggregate.name;
    }
  }
  return "";
}

function namesTypeParameter(in parameters: Array<TypeParameter>, in name: String): boolean {
  for (const parameter of parameters) {
    if (parameter.name == name) return true;
  }
  return false;
}

// Whether `name` is a type parameter of the function, method or type that
// holds `offset`.
function isTypeParameterAt(in project: NativeProject, moduleIndex: usize, offset: usize, in name: String): boolean {
  const program = view project.modules[moduleIndex].program;
  const start = enclosingFunctionStart(project, moduleIndex, offset);
  for (const declared of program.functions) {
    if (declared.offset == start && namesTypeParameter(declared.typeParameters, name)) return true;
  }
  // The top-level declaration that starts latest before `offset` holds it.
  let latest = program.declarations.length;
  let index: usize = 0;
  while (index < program.declarations.length) {
    const declaration = view program.declarations[index];
    if (
      declaration.offset <= offset
      && (latest == program.declarations.length || declaration.offset > program.declarations[latest].offset)
    ) {
      latest = index;
    }
    index = index + 1;
  }
  if (latest == program.declarations.length) return false;
  const holder = copy program.declarations[latest].name;
  for (const aggregate of program.aggregates) {
    if (aggregate.name != holder) continue;
    if (namesTypeParameter(aggregate.typeParameters, name)) return true;
    for (const method of aggregate.methods) {
      if (method.offset == start && namesTypeParameter(method.typeParameters, name)) return true;
    }
  }
  for (const declaredTrait of program.traits) {
    if (declaredTrait.name != holder) continue;
    if (namesTypeParameter(declaredTrait.typeParameters, name)) return true;
    for (const method of declaredTrait.methods) {
      if (method.offset == start && namesTypeParameter(method.typeParameters, name)) return true;
    }
  }
  return false;
}

function isStandardVariant(in name: String): boolean {
  return name == "some" || name == "none" || name == "success" || name == "failure";
}

// Whether a Z enum anywhere in the program declares a variant of this name.
function declaresVariant(in project: NativeProject, in name: String): boolean {
  for (const module of project.modules) {
    for (const declaration of module.program.enums) {
      for (const variant of declaration.variants) {
        if (variant.name == name) return true;
      }
    }
  }
  return false;
}

// A match pattern's variant: `name =>` or `name(...) =>`.
function isArmVariant(in tokens: Array<Token>, index: usize): boolean {
  if (index + 1 >= tokens.length) return false;
  if (tokens[index + 1].kind == TokenKind.fatArrow) return true;
  if (tokens[index + 1].kind != TokenKind.leftParen) return false;
  let cursor = index + 2;
  let depth: usize = 1;
  while (cursor < tokens.length && depth > 0) {
    if (tokens[cursor].kind == TokenKind.leftParen) depth = depth + 1;
    if (tokens[cursor].kind == TokenKind.rightParen) depth = depth - 1;
    cursor = cursor + 1;
  }
  return cursor < tokens.length && tokens[cursor].kind == TokenKind.fatArrow;
}

// `name:` opening a field of a struct literal, as in `Point({ x: 1 })`.
function isFieldKey(in table: TokenTable, index: usize): boolean {
  if (index == 0 || index + 1 >= table.tokens.length || table.tokens[index + 1].kind != TokenKind.colon) return false;
  const previous = table.tokens[index - 1].kind;
  if (previous != TokenKind.leftBrace && previous != TokenKind.comma) return false;
  const open = table.enclosing[index];
  if (open == 0 || open >= table.tokens.length || table.tokens[open].kind != TokenKind.leftBrace) return false;
  const before = table.tokens[open - 1].kind;
  return before == TokenKind.leftParen || before == TokenKind.comma || before == TokenKind.leftBracket
    || before == TokenKind.equal || before == TokenKind.colon || before == TokenKind.returnKeyword
    || before == TokenKind.question || before == TokenKind.questionQuestion;
}

// A member of a std module: a function it calls, a type, or a value it
// provides, such as `thread.main` or `io.stdout`.
function standardMemberClass(in name: String, in callKind: String, objectiveC: boolean): Option<TokenClass> {
  if (callKind.byteLength > 0) return tokenClass(TOKEN_FUNCTION, DEFAULT_LIBRARY);
  if (isUppercase(name)) return tokenClass(objectiveC ? TOKEN_CLASS : TOKEN_TYPE, DEFAULT_LIBRARY);
  return tokenClass(TOKEN_PROPERTY, READONLY + DEFAULT_LIBRARY);
}

// A member after `.`: of a namespace's module, of a type the receiver names,
// or of the receiver's checked type.
function memberClass(
  in project: NativeProject,
  moduleIndex: usize,
  in tokens: Array<Token>,
  index: usize,
  in word: Word,
  in callKind: String
): Option<TokenClass> {
  // `Option<T>.none` names its member on `Option`.
  let receiverIndex: usize = 0;
  if (index >= 2) receiverIndex = index - 2;
  if (index >= 2 && tokens[receiverIndex].kind == TokenKind.greater) {
    let depth: usize = 0;
    let cursor = receiverIndex + 1;
    while (cursor > 0) {
      cursor = cursor - 1;
      if (tokens[cursor].kind == TokenKind.greater) depth = depth + 1;
      if (tokens[cursor].kind == TokenKind.less) {
        depth = depth - 1;
        if (depth == 0) break;
      }
    }
    if (cursor > 0 && depth == 0) receiverIndex = cursor - 1;
  }
  if (index < 2 || tokens[receiverIndex].kind != TokenKind.identifier) {
    if (callKind == "method" || callKind == "staticMethod") return tokenClass(TOKEN_METHOD, 0);
    if (callKind == "standard") return tokenClass(TOKEN_FUNCTION, DEFAULT_LIBRARY);
    if (callKind == "intrinsic") return tokenClass(TOKEN_METHOD, DEFAULT_LIBRARY);
    return Option<TokenClass>.none;
  }
  const graph = view project.graph;
  const receiver = Word({
    text: copy tokens[receiverIndex].text,
    startByte: 0,
    endByte: tokens[receiverIndex].text.byteLength,
    offset: tokens[receiverIndex].offset,
    line: tokens[receiverIndex].line,
    column: tokens[receiverIndex].column,
  });
  const own = moduleSymbolIndex(graph.modules[moduleIndex], receiver.text);
  if (own < graph.modules[moduleIndex].symbols.length && isStandardValueImport(graph.modules[moduleIndex].symbols[own])) {
    return standardMemberClass(word.text, callKind, false);
  }
  if (
    own < graph.modules[moduleIndex].symbols.length
    && graph.modules[moduleIndex].symbols[own].kind == ModuleSymbolKind.namespaceSymbol
  ) {
    match (in graph.modules[moduleIndex].symbols[own].targetModule) {
      some(target) => {
        match (declaredSymbol(graph, target, word.text)) {
          some(declared) => {
            const symbol = symbolAt(graph, declared);
            return symbolClass(symbol);
          }
          none => return Option<TokenClass>.none;
        }
      }
      none => {
        const namespace = view graph.modules[moduleIndex].symbols[own];
        if (!namespace.importedName.startsWith("std/")) {
          // A header's function; its other members are not recorded by name.
          if (callKind == "foreign" || callKind == "function") return tokenClass(TOKEN_FUNCTION, 0);
          return Option<TokenClass>.none;
        }
        return standardMemberClass(word.text, callKind, namespace.importedName == "std/objc");
      }
    }
  }
  if ((receiver.text == "Option" || receiver.text == "Result") && isStandardVariant(word.text)) {
    return tokenClass(TOKEN_ENUM_MEMBER, DEFAULT_LIBRARY);
  }
  if (callKind == "standard") return tokenClass(TOKEN_FUNCTION, DEFAULT_LIBRARY);
  if (callKind == "intrinsic") return tokenClass(TOKEN_METHOD, DEFAULT_LIBRARY);
  if (callKind == "function" || callKind == "foreign") return tokenClass(TOKEN_FUNCTION, 0);
  match (typeMemberClass(project, moduleIndex, receiver.text, word.text)) {
    some(found) => return Option.some(found);
    none => {}
  }
  const evidence = view graph.modules[moduleIndex].semanticEvidence;
  let ownerType = "";
  match (evidence.expressionResolutionIndices.get(receiver.offset)) {
    some(found) => {
      const at: usize = found;
      const resolution = view evidence.expressionResolutions[at];
      for (const identity of resolution.typeIdentities) {
        if (identity.targetModuleIndex >= graph.modules.length) continue;
        if (identity.targetSymbolIndex >= graph.modules[identity.targetModuleIndex].symbols.length) continue;
        const typeSymbol = view graph.modules[identity.targetModuleIndex].symbols[identity.targetSymbolIndex];
        match (declaredMemberClass(project.modules[identity.targetModuleIndex].program, typeSymbol.name, word.text)) {
          some(member) => return Option.some(member);
          none => {}
        }
      }
      ownerType = copy resolution.typeName;
    }
    none => {}
  }
  if (ownerType.byteLength == 0 && receiver.text == "this") {
    ownerType = enclosingTypeName(project, moduleIndex, receiver.offset);
  }
  if (ownerType.byteLength == 0) {
    match (localName(project, moduleIndex, receiver)) {
      some(local) => ownerType = copy local.typeName;
      none => {}
    }
  }
  if (ownerType.byteLength == 0) {
    if (callKind == "method" || callKind == "staticMethod") return tokenClass(TOKEN_METHOD, 0);
    return Option<TokenClass>.none;
  }
  const owner = namedType(ownerType);
  match (typeMemberClass(project, moduleIndex, owner, word.text)) {
    some(found) => return Option.some(found);
    none => {}
  }
  if (
    (word.text == "length" && collectionHasLength(ownerType))
    || (word.text == "capacity" && collectionHasCapacity(ownerType))
    || (word.text == "byteLength" && owner == "String")
  ) {
    return tokenClass(TOKEN_PROPERTY, READONLY + DEFAULT_LIBRARY);
  }
  // A method the compiler provides on Array, String, Map, a number, ...
  match (collectionMethodSignature(ownerType, word.text)) {
    some(_) => return tokenClass(TOKEN_METHOD, DEFAULT_LIBRARY);
    none => {}
  }
  if (callKind == "method" || callKind == "staticMethod") return tokenClass(TOKEN_METHOD, 0);
  return Option<TokenClass>.none;
}

// What a name the check resolved is, as hover resolves it; none when the
// check recorded nothing for it.
function nameClass(
  in project: NativeProject,
  moduleIndex: usize,
  in table: TokenTable,
  in bindingIndices: Map<usize, usize>,
  index: usize,
  in word: Word
): Option<TokenClass> {
  const graph = view project.graph;
  const evidence = view graph.modules[moduleIndex].semanticEvidence;
  let callKind = "";
  if (index + 1 < table.tokens.length && table.tokens[index + 1].kind == TokenKind.leftParen) {
    match (evidence.callResolutionIndices.get(table.tokens[index + 1].offset)) {
      some(found) => {
        const at: usize = found;
        callKind = copy evidence.callResolutions[at].kind;
      }
      none => {}
    }
  }
  if (index > 0 && table.tokens[index - 1].kind == TokenKind.dot) {
    return memberClass(project, moduleIndex, table.tokens, index, word, callKind);
  }
  if (isFieldKey(table, index)) return tokenClass(TOKEN_PROPERTY, 0);
  match (bindingIndices.get(word.offset)) {
    some(found) => {
      const at: usize = found;
      if (evidence.bindingResolutions[at].name == word.text) {
        return tokenClass(TOKEN_VARIABLE, evidence.bindingResolutions[at].mutableBinding ? DECLARATION : DECLARATION + READONLY);
      }
    }
    none => {}
  }
  if (index > 0 && table.tokens[index - 1].kind == TokenKind.letKeyword) return tokenClass(TOKEN_VARIABLE, DECLARATION);
  if (index > 0 && table.tokens[index - 1].kind == TokenKind.constKeyword) {
    return tokenClass(TOKEN_VARIABLE, DECLARATION + READONLY);
  }
  match (localName(project, moduleIndex, word)) {
    some(local) => {
      if (local.keyword.byteLength == 0) return tokenClass(TOKEN_PARAMETER, 0);
      return tokenClass(TOKEN_VARIABLE, local.keyword == "const" ? READONLY : NO_MODIFIERS);
    }
    none => {}
  }
  if (isTypeParameterAt(project, moduleIndex, word.offset, word.text)) return tokenClass(TOKEN_TYPE_PARAMETER, 0);
  if (isArmVariant(table.tokens, index)) {
    if (isStandardVariant(word.text)) return tokenClass(TOKEN_ENUM_MEMBER, DEFAULT_LIBRARY);
    if (declaresVariant(project, word.text)) return tokenClass(TOKEN_ENUM_MEMBER, 0);
  }
  match (moduleNameClass(graph, moduleIndex, word.text)) {
    some(found) => return Option.some(found);
    none => {}
  }
  if (callKind == "function" || callKind == "foreign") return tokenClass(TOKEN_FUNCTION, 0);
  return Option<TokenClass>.none;
}

// Whether the parenthesized list opening at `open` is a closure's or a
// function type's parameters: `(...) =>`, or `(...): Type =>`.
function isCallableParameterList(in tokens: Array<Token>, open: usize): boolean {
  let cursor = open + 1;
  let depth: usize = 1;
  while (cursor < tokens.length && depth > 0) {
    if (tokens[cursor].kind == TokenKind.leftParen) depth = depth + 1;
    if (tokens[cursor].kind == TokenKind.rightParen) depth = depth - 1;
    cursor = cursor + 1;
  }
  if (cursor >= tokens.length) return false;
  if (tokens[cursor].kind == TokenKind.fatArrow) return true;
  if (tokens[cursor].kind != TokenKind.colon) return false;
  // A return type, then the arrow before any body, statement end or list end.
  depth = 0;
  while (cursor < tokens.length) {
    const kind = tokens[cursor].kind;
    if (kind == TokenKind.fatArrow && depth == 0) return true;
    if (kind == TokenKind.leftParen || kind == TokenKind.leftBracket || kind == TokenKind.less) depth = depth + 1;
    if ((kind == TokenKind.rightParen || kind == TokenKind.rightBracket || kind == TokenKind.greater) && depth > 0) {
      depth = depth - 1;
    } else if (kind == TokenKind.rightParen || kind == TokenKind.rightBracket) {
      return false;
    }
    if (kind == TokenKind.leftBrace || kind == TokenKind.semicolon || (kind == TokenKind.comma && depth == 0)) return false;
    cursor = cursor + 1;
  }
  return false;
}

// The parameters of closures and function types, `(in value: T) => ...`,
// which the parse tree keeps inside expressions and types.
function classifyCallableParameters(inout table: TokenTable): void {
  let index: usize = 1;
  while (index + 1 < table.tokens.length) {
    const open = table.enclosing[index];
    if (
      table.kinds[index] == NO_TOKEN
      && table.tokens[index].kind == TokenKind.identifier
      && table.tokens[index + 1].kind == TokenKind.colon
      && open < table.tokens.length
      && table.tokens[open].kind == TokenKind.leftParen
      && isCallableParameterList(table.tokens, open)
    ) {
      classify(inout table, index, TOKEN_PARAMETER, DECLARATION);
    }
    index = index + 1;
  }
}

// Declarations by their parse-tree positions; their kinds need no analysis.
function classifyDeclarations(inout table: TokenTable, in project: NativeProject, moduleIndex: usize): void {
  const program = view project.modules[moduleIndex].program;
  for (const declared of program.functions) {
    classifyDeclared(inout table, declared.line, declared.column, declared.name, TOKEN_FUNCTION, DECLARATION);
    classifyParts(inout table, declared.parameters, declared.typeParameters);
  }
  for (const aggregate of program.aggregates) {
    const kind = aggregate.kind == DeclarationKind.classDeclaration ? TOKEN_CLASS : TOKEN_TYPE;
    classifyDeclared(inout table, aggregate.line, aggregate.column, aggregate.name, kind, DECLARATION);
    for (const parameter of aggregate.typeParameters) {
      classifyDeclared(inout table, parameter.line, parameter.column, parameter.name, TOKEN_TYPE_PARAMETER, DECLARATION);
    }
    for (const field of aggregate.fields) {
      classifyDeclared(inout table, field.line, field.column, field.name, TOKEN_PROPERTY, field.readonlyField ? DECLARATION + READONLY : DECLARATION);
    }
    for (const method of aggregate.methods) {
      classifyDeclared(inout table, method.line, method.column, method.name, TOKEN_METHOD, DECLARATION);
      classifyParts(inout table, method.parameters, method.typeParameters);
    }
    for (const initializer of aggregate.constructors) {
      const noTypeParameters = Array<TypeParameter>();
      classifyParts(inout table, initializer.parameters, noTypeParameters);
    }
  }
  for (const declaredTrait of program.traits) {
    classifyDeclared(inout table, declaredTrait.line, declaredTrait.column, declaredTrait.name, TOKEN_INTERFACE, DECLARATION);
    for (const parameter of declaredTrait.typeParameters) {
      classifyDeclared(inout table, parameter.line, parameter.column, parameter.name, TOKEN_TYPE_PARAMETER, DECLARATION);
    }
    for (const method of declaredTrait.methods) {
      classifyDeclared(inout table, method.line, method.column, method.name, TOKEN_METHOD, DECLARATION);
      classifyParts(inout table, method.parameters, method.typeParameters);
    }
  }
  for (const declaration of program.enums) {
    classifyDeclared(inout table, declaration.line, declaration.column, declaration.name, TOKEN_ENUM, DECLARATION);
    for (const variant of declaration.variants) {
      classifyDeclared(inout table, variant.line, variant.column, variant.name, TOKEN_ENUM_MEMBER, DECLARATION);
    }
  }
  for (const alias of program.typeAliases) {
    classifyDeclared(inout table, alias.line, alias.column, alias.name, TOKEN_TYPE, DECLARATION);
  }
  for (const constant of program.constants) {
    classifyDeclared(inout table, constant.line, constant.column, constant.name, TOKEN_VARIABLE, DECLARATION + READONLY);
  }
  // The `?` of an optional field, `name?: Type`.
  let marker: usize = 1;
  while (marker + 1 < table.tokens.length) {
    if (
      table.tokens[marker].kind == TokenKind.question
      && table.tokens[marker + 1].kind == TokenKind.colon
      && table.kinds[marker - 1] == TOKEN_PROPERTY
      && (table.modifiers[marker - 1] & DECLARATION) != 0
    ) {
      classify(inout table, marker, TOKEN_KEYWORD, 0);
    }
    marker = marker + 1;
  }
  // An imported name is what it ends at.
  for (const declaration of program.imports) {
    for (const binding of declaration.bindings) {
      match (moduleNameClass(project.graph, moduleIndex, binding.localName)) {
        some(found) => {
          classifyDeclared(inout table, binding.line, binding.column, binding.importedName, found.kind, found.modifiers);
          if (binding.localName != binding.importedName) {
            classifyDeclared(inout table, binding.line, binding.column, binding.localName, found.kind, found.modifiers);
          }
        }
        none => {}
      }
    }
  }
  for (const declaration of program.reexports) {
    for (const binding of declaration.bindings) {
      match (moduleNameClass(project.graph, moduleIndex, binding.localName)) {
        some(found) => {
          classifyDeclared(inout table, binding.line, binding.column, binding.importedName, found.kind, found.modifiers);
          if (binding.localName != binding.importedName) {
            classifyDeclared(inout table, binding.line, binding.column, binding.localName, found.kind, found.modifiers);
          }
        }
        none => {}
      }
    }
  }
}

// A `.zd` declares what its header gives: color its top-level names.
function classifyContractDeclarations(inout table: TokenTable): void {
  let index: usize = 1;
  while (index < table.tokens.length) {
    if (table.tokens[index].kind == TokenKind.identifier && table.enclosing[index] == table.tokens.length) {
      const before = table.tokens[index - 1].kind;
      if (before == TokenKind.functionKeyword) classify(inout table, index, TOKEN_FUNCTION, DECLARATION);
      if (before == TokenKind.structKeyword) classify(inout table, index, TOKEN_TYPE, DECLARATION);
      if (before == TokenKind.classKeyword) classify(inout table, index, TOKEN_CLASS, DECLARATION);
      if (before == TokenKind.enumKeyword) classify(inout table, index, TOKEN_ENUM, DECLARATION);
      if (before == TokenKind.traitKeyword) classify(inout table, index, TOKEN_INTERFACE, DECLARATION);
    }
    index = index + 1;
  }
}

function classifiedOf(in table: TokenTable): Array<SemanticToken> {
  let classified = Array<SemanticToken>();
  let index: usize = 0;
  while (index < table.tokens.length) {
    if (table.kinds[index] != NO_TOKEN) {
      classified.push(SemanticToken({
        start: table.starts[index],
        length: table.tokens[index].text.byteLength,
        kind: table.kinds[index],
        modifiers: table.modifiers[index],
      }));
    }
    index = index + 1;
  }
  return classified;
}

// Classifies a document's names from a check that read it, its own module's
// or else any, and gives whether that check was clean: one with errors leaves
// some names out. None when no check holds the document.
function classifyChecked(in state: ServerState, at: usize, inout table: TokenTable): Option<boolean> {
  const document = view state.documents[at];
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
          some(moduleIndex) => {
            classifyDeclarations(inout table, project, moduleIndex);
            classifyCallableParameters(inout table);
            const evidence = view project.graph.modules[moduleIndex].semanticEvidence;
            let bindingIndices = Map<usize, usize>();
            let binding: usize = 0;
            while (binding < evidence.bindingResolutions.length) {
              const offset = evidence.bindingResolutions[binding].offset;
              if (!bindingIndices.has(offset)) bindingIndices.set(offset, binding);
              binding = binding + 1;
            }
            let token: usize = 0;
            while (token < table.tokens.length) {
              const named = table.tokens[token].kind == TokenKind.identifier
                || (token > 0 && table.tokens[token - 1].kind == TokenKind.dot);
              if (table.kinds[token] == NO_TOKEN && named) {
                const word = Word({
                  text: copy table.tokens[token].text,
                  startByte: table.starts[token],
                  endByte: table.starts[token] + table.tokens[token].text.byteLength,
                  offset: table.tokens[token].offset,
                  line: table.tokens[token].line,
                  column: table.tokens[token].column,
                });
                match (nameClass(project, moduleIndex, table, bindingIndices, token, word)) {
                  some(found) => {
                    table.kinds[token] = found.kind;
                    table.modifiers[token] = found.modifiers;
                  }
                  none => {}
                }
              }
              token = token + 1;
            }
            return Option.some(entrySucceeded(state.entries[entry]));
          }
          none => {}
        }
      }
      none => {}
    }
  }
  return Option<boolean>.none;
}

// Two token lists in document order as one; at a shared start, the first's.
function mergedTokens(in first: Array<SemanticToken>, in second: Array<SemanticToken>): Array<SemanticToken> {
  let merged = Array<SemanticToken>();
  let left: usize = 0;
  let right: usize = 0;
  while (left < first.length || right < second.length) {
    if (right >= second.length || (left < first.length && first[left].start <= second[right].start)) {
      if (right < second.length && second[right].start == first[left].start) right = right + 1;
      merged.push(copy first[left]);
      left = left + 1;
    } else {
      merged.push(copy second[right]);
      right = right + 1;
    }
  }
  return merged;
}

// The tokens of an earlier text that lie outside the span an edit changed,
// moved to where they now are. A token touching the span is dropped: the
// edit may have changed the name itself.
function keptTokens(in earlier: String, in text: String, in tokens: Array<SemanticToken>): Array<SemanticToken> {
  const shorter = earlier.byteLength < text.byteLength ? earlier.byteLength : text.byteLength;
  let prefix: usize = 0;
  while (prefix < shorter && earlier.byteAt(prefix) == text.byteAt(prefix)) {
    prefix = prefix + 1;
  }
  let suffix: usize = 0;
  while (
    suffix < shorter - prefix
    && earlier.byteAt(earlier.byteLength - 1 - suffix) == text.byteAt(text.byteLength - 1 - suffix)
  ) {
    suffix = suffix + 1;
  }
  const changedEnd = earlier.byteLength - suffix;
  let kept = Array<SemanticToken>();
  for (const token of tokens) {
    if (token.start + token.length < prefix) {
      kept.push(copy token);
    } else if (token.start > changedEnd) {
      kept.push(SemanticToken({
        start: token.start + text.byteLength - earlier.byteLength,
        length: token.length,
        kind: token.kind,
        modifiers: token.modifiers,
      }));
    }
  }
  return kept;
}

// LSP's relative encoding: line and UTF-16 start deltas, length, type, bits.
function encodedTokens(in text: String, in tokens: Array<SemanticToken>): String {
  let output = TextBuffer();
  output.append("{\"data\":[");
  let byte: usize = 0;
  let line: usize = 0;
  let column: usize = 0;
  let previousLine: usize = 0;
  let previousColumn: usize = 0;
  let first = true;
  for (const token of tokens) {
    while (byte < token.start && byte < text.byteLength) {
      const lead = text.byteAt(byte);
      if (lead == 10) {
        line = line + 1;
        column = 0;
        byte = byte + 1;
      } else {
        column = column + utf16Units(lead);
        byte = byte + utf8Length(lead);
      }
    }
    if (!first) output.append(",");
    first = false;
    const deltaColumn = line == previousLine ? column - previousColumn : column;
    output.append(`${line - previousLine},${deltaColumn},${token.length},${token.kind},${token.modifiers}`);
    previousLine = line;
    previousColumn = column;
  }
  output.append("]}");
  return output.finish();
}

// A document's tokens, without waiting for a check: from the last check when
// it is current, else the keywords and attributes of the text. Unless that
// check was clean, the earlier tokens outside what was edited since fill in
// the rest. Each finished check publishes diagnostics, after which the editor
// asks again.
function semanticTokensResult(inout state: ServerState, in body: String): String throws String {
  const message = match (attempt json.decode<LspCloseMessage>(body)) {
    success(decoded) => decoded;
    failure(error) => throw `semantic tokens request: ${error.message}`;
  };
  const at = documentIndex(state, message.params.textDocument.uri);
  if (at >= state.documents.length) return "{\"data\":[]}";
  const text = copy state.documents[at].text;
  let fresh = Array<SemanticToken>();
  const lexed = attempt tokenize(text);
  match (lexed) {
    success(tokens) => {
      let table = tokenTable(text, tokens);
      classifyAttributes(inout table);
      classifyKeywords(inout table);
      let checked = Option<boolean>.none;
      if (state.documents[at].contract) {
        classifyContractDeclarations(inout table);
        checked = Option.some(true);
      } else if (!hasStaleEntries(state)) {
        checked = classifyChecked(state, at, inout table);
      }
      fresh = classifiedOf(table);
      match (checked) {
        some(clean) => {
          if (!clean) {
            const earlier = keptTokens(state.documents[at].tokenText, text, state.documents[at].tokens);
            fresh = mergedTokens(fresh, earlier);
          }
          const result = encodedTokens(text, fresh);
          state.documents[at].tokenText = copy text;
          state.documents[at].tokens = fresh;
          return result;
        }
        none => {}
      }
    }
    failure(_) => {}
  }
  const kept = keptTokens(state.documents[at].tokenText, text, state.documents[at].tokens);
  const merged = mergedTokens(fresh, kept);
  return encodedTokens(text, merged);
}

function initializeResult(): String {
  return "{\"capabilities\":{\"textDocumentSync\":{\"openClose\":true,\"change\":1,\"save\":{\"includeText\":true}},\"hoverProvider\":true,\"definitionProvider\":true,\"semanticTokensProvider\":{\"legend\":{\"tokenTypes\":[\"namespace\",\"type\",\"class\",\"enum\",\"function\",\"method\",\"property\",\"variable\",\"parameter\",\"interface\",\"enumMember\",\"keyword\",\"modifier\",\"typeParameter\"],\"tokenModifiers\":[\"declaration\",\"readonly\",\"defaultLibrary\"]},\"full\":true}},\"serverInfo\":{\"name\":\"z lsp\"}}";
}

function hoverResult(in answer: Answer, in word: Word): String {
  const range = rangeJson(word.line, word.column, utf16Between(word.text, 0, word.text.byteLength));
  return `{"contents":{"kind":"markdown","value":${quoted(answer.markdown)}},"range":${range}}`;
}

function locationJson(in state: ServerState, in site: SourceSite): String {
  const uri = uriForPath(state, site.path);
  return `{"uri":${quoted(uri)},"range":${rangeJson(site.line, site.column, site.length)}}`;
}

function definitionResult(in state: ServerState, in answer: Answer): String {
  match (in answer.definition) {
    some(site) => {
      const first = locationJson(state, site);
      if (answer.others.length == 0) return first;
      let locations = TextBuffer();
      locations.append("[");
      locations.append(first);
      for (const other of answer.others) {
        locations.append(",");
        locations.append(locationJson(state, other));
      }
      locations.append("]");
      return locations.finish();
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
  return match (attempt canonicalModulePath(path)) {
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
          addDiagnosedPaths(inout dropped, entry);
        }
      }
      none => draining = false;
    }
  }
  // Modules the closed one's check covered are checked on their own.
  addDocumentEntries(inout state);
  try notify("textDocument/publishDiagnostics", `{"uri":${quoted(message.params.textDocument.uri)},"diagnostics":[]}`);
  for (const droppedPath of dropped) {
    if (droppedPath != path && droppedPath != modulePath) try publishFor(state, droppedPath);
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
  } else if (method == "textDocument/semanticTokens/full") {
    const outcome = attempt semanticTokensResult(inout state, body);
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
