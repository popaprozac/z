// How a declaration reads in source, and where a module's names are declared:
// what `z lsp` answers hover, definition, and completion from.

import { TextBuffer } from "std/text";
import { Token, TokenKind } from "../frontend/lexer.zs";
import { iterationModulePath, iterationModuleSource } from "../frontend/module-paths.zs";
import { moduleSymbolIndex, reexportSymbolIndex } from "../frontend/module-symbols.zs";
import {
  ModuleComCall, ModuleGraph, ModuleSymbol, ModuleSymbolKind, comHandlerMayBeNull,
} from "../frontend/semantic-model.zs";
import { sourceTypeDisplayName } from "../frontend/semantic-type-identities.zs";
import { SourceCache, readSourceText } from "./foreign-project.zs";

const SIGNATURE_LIMIT: usize = 1000;

// A declaration as written, on one line, and the comments above it.
export struct DeclarationText {
  code: String;
  comment: String;
}

// The declaring module and symbol a name ends at, through imports.
export struct SymbolTarget {
  moduleIndex: usize;
  symbolIndex: usize;
  reexport: boolean;
}

// The UTF-16 units of the UTF-8 sequence `byte` starts; zero for a
// continuation byte.
export function utf16Units(byte: u8): usize {
  if (byte < 128) return 1;
  if (byte < 192) return 0;
  if (byte >= 240) return 2;
  return 1;
}

export function utf8Length(byte: u8): usize {
  if (byte < 192) return 1;
  if (byte < 224) return 2;
  if (byte < 240) return 3;
  return 4;
}

export function lineStartByte(in text: String, line: usize): usize {
  let index: usize = 0;
  let current: usize = 1;
  while (current < line && index < text.byteLength) {
    if (text.byteAt(index) == 10) current = current + 1;
    index = index + 1;
  }
  return index;
}

// The byte index of a one-based line and UTF-16 column, within that line.
export function byteIndexAt(in text: String, line: usize, column: usize): usize {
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
export function utf16Between(in text: String, start: usize, end: usize): usize {
  let units: usize = 0;
  let index = start;
  while (index < end && index < text.byteLength) {
    units = units + utf16Units(text.byteAt(index));
    index = index + 1;
  }
  return units;
}

// Where each token starts in bytes; the lexer counts UTF-16 units.
export function tokenStarts(in text: String, in tokens: Array<Token>): Array<usize> {
  let starts = Array<usize>();
  let byte: usize = 0;
  let units: usize = 0;
  for (const token of tokens) {
    while (units < token.offset && byte < text.byteLength) {
      const lead = text.byteAt(byte);
      units = units + utf16Units(lead);
      byte = byte + utf8Length(lead);
    }
    starts.push(byte);
  }
  return starts;
}

// The innermost bracket open around each token, or the token count.
export function enclosingBrackets(in tokens: Array<Token>): Array<usize> {
  let enclosing = Array<usize>();
  let open = Array<usize>();
  let index: usize = 0;
  while (index < tokens.length) {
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
    index = index + 1;
  }
  return enclosing;
}

export function isIdentifierByte(byte: u8): boolean {
  return (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
    || byte == 95 || byte == 36;
}

export function isSpaceByte(byte: u8): boolean {
  return byte == 32 || byte == 9 || byte == 10 || byte == 13;
}

export function trimmedText(in text: String, start: usize, end: usize): String {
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

export function declarationText(in text: String, line: usize, column: usize, stopAtValue: boolean): DeclarationText {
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

export function moduleIndexForPath(in graph: ModuleGraph, in modulePath: String): Option<usize> {
  let index: usize = 0;
  while (index < graph.modules.length) {
    if (graph.modules[index].path == modulePath) return Option.some(index);
    index = index + 1;
  }
  return Option<usize>.none;
}

export function symbolAt(in graph: ModuleGraph, in target: SymbolTarget): ModuleSymbol {
  if (target.reexport) return copy graph.modules[target.moduleIndex].reexports[target.symbolIndex];
  return copy graph.modules[target.moduleIndex].symbols[target.symbolIndex];
}

function isForwarding(in symbol: ModuleSymbol): boolean {
  return symbol.kind == ModuleSymbolKind.importedSymbol || symbol.kind == ModuleSymbolKind.reexportSymbol;
}

// The declaration a name in a module ends at, through imports and re-exports.
export function declaredSymbol(in graph: ModuleGraph, moduleIndex: usize, in name: String): Option<SymbolTarget> {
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

export function sourceOf(in cache: SourceCache, in path: String): String {
  if (path == iterationModulePath) return copy iterationModuleSource;
  return match (attempt readSourceText(cache, path)) {
    success(text) => text;
    failure(_) => "";
  };
}

export function isParameterMode(in mode: String): boolean {
  return mode == "in" || mode == "inout" || mode == "move" || mode == "out";
}

export function parameterList(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in modes: Array<String>,
  in names: Array<String>,
  in types: Array<String>,
  defaulted: usize,
  in comCall: ModuleComCall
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
    const type = sourceTypeDisplayName(graph.modules, moduleIndex, types[index]);
    // A closure's type has no null of its own; the call takes it.
    if (comHandlerMayBeNull(comCall, index)) output.append(`(${type}) | null`);
    else output.append(type);
    // The last `defaulted` ones may be left off. Only methods that Z provides
    // are shown this way, and each of their defaults is 0.
    if (index + defaulted >= types.length) output.append(" = 0");
    index = index + 1;
  }
  return output.finish();
}
