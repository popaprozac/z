// What an editor offers at a position: the members after a dot, or the names
// in scope. The document is read with a marker in place of the word being
// typed; the type check of the declaration around it, against the last check
// of its project, says what is known there.

import { Set } from "std/collections";
import { TextBuffer } from "std/text";
import { Token, TokenKind, keywordKind, tokenizeAll } from "../frontend/lexer.zs";
import { intrinsicStandardExports } from "../frontend/module-graph.zs";
import { completionAt } from "../frontend/module-resolver.zs";
import { importTarget, moduleSymbolIndex } from "../frontend/module-symbols.zs";
import { AggregateDeclaration, Program } from "../frontend/parser.zs";
import { symbolVisibleToModule } from "../frontend/semantic-evidence.zs";
import { collectionHasCapacity, collectionHasLength, collectionMethodSignature } from "../frontend/semantic-intrinsics.zs";
import { aggregateFieldShape, memberTypeSymbolLocation } from "../frontend/semantic-member-lookups.zs";
import {
  CompletionProbe, ModuleFunctionSignature, ModuleGraph, ModuleMethodSignature, ModuleSymbol, ModuleSymbolKind,
  ModuleTypeSignature,
} from "../frontend/semantic-model.zs";
import {
  ModuleSymbolLocation, objcProtocolChain, objectiveCSuperclass, sourceTypeDisplayName, transparentTypeName,
} from "../frontend/semantic-type-identities.zs";
import {
  arrayElementType, genericTypeShape, isFloatTypeName, isIntegerTypeName, isNumericTypeName, nullableTargetType,
  qualifiedTypeMember, vectorElementType,
} from "../frontend/semantic-type-shapes.zs";
import {
  SymbolTarget, declarationText, declaredSymbol, enclosingBrackets, isIdentifierByte, isParameterMode, isSpaceByte,
  parameterList, sourceOf, symbolAt, tokenStarts, trimmedText, utf16Between,
} from "./declaration-text.zs";
import { SourceCache } from "./foreign-project.zs";
import { NativeProject, editedModule } from "./project-loader.zs";

// The kinds the Language Server Protocol numbers.
const METHOD: usize = 2;
export const FUNCTION: usize = 3;
export const FIELD: usize = 5;
export const VARIABLE: usize = 6;
export const CLASS: usize = 7;
const INTERFACE: usize = 8;
const MODULE: usize = 9;
const PROPERTY: usize = 10;
const ENUM: usize = 13;
export const KEYWORD: usize = 14;
const ENUM_MEMBER: usize = 20;
export const CONSTANT: usize = 21;
export const STRUCT: usize = 22;
const TYPE_PARAMETER: usize = 25;

// The most items one answer holds; typing more of the name asks again.
const ITEM_LIMIT: usize = 2500;

export struct CompletionItem {
  label: String;
  kind: usize;
  detail: String;
  insertText: String = "";
  sortText: String = "";
  // `insertText` has `${1:name}` places to fill in.
  snippet: boolean = false;
}

// The items whose label starts with what is typed so far.
export struct Matches {
  prefix: String;
  items: Array<CompletionItem> = Array<CompletionItem>();
}

// The document with the marker in place of the word at the position.
export struct Cursor {
  text: String;
  prefix: String;
  // The marker's bytes, and its token.
  start: usize;
  end: usize;
  at: usize;
  tokens: Array<Token>;
  starts: Array<usize>;
  enclosing: Array<usize>;
}

function markerName(): String {
  return "zCompletionMarker";
}

function lowerByte(byte: u8): u8 {
  return byte >= 65 && byte <= 90 ? byte + 32 : byte;
}

function hasPrefix(in label: String, in prefix: String): boolean {
  if (label.byteLength < prefix.byteLength) return false;
  let index: usize = 0;
  while (index < prefix.byteLength) {
    if (lowerByte(label.byteAt(index)) != lowerByte(prefix.byteAt(index))) return false;
    index = index + 1;
  }
  return true;
}

function wanted(in matches: Matches, in label: String): boolean {
  return matches.items.length < ITEM_LIMIT && hasPrefix(label, matches.prefix);
}

export function offer(inout matches: Matches, in label: String, kind: usize, in detail: String, in insertText: String, in sortText: String): void {
  if (!wanted(matches, label)) return;
  matches.items.push(CompletionItem({
    label: copy label,
    kind,
    detail: copy detail,
    insertText: copy insertText,
    sortText: copy sortText,
  }));
}

function offerNamed(inout matches: Matches, in label: String, kind: usize, in detail: String): void {
  offer(inout matches, label, kind, detail, "", "");
}

function offerMethod(inout matches: Matches, in label: String, in detail: String): void {
  const call = `${label}()`;
  offer(inout matches, label, METHOD, detail, call, "");
}

// --- the position ------------------------------------------------------

export function cursorAt(in text: String, at: usize): Option<Cursor> {
  let start = at;
  while (start > 0 && isIdentifierByte(text.byteAt(start - 1))) { start = start - 1; }
  let end = at;
  while (end < text.byteLength && isIdentifierByte(text.byteAt(end))) { end = end + 1; }
  if (start < end && text.byteAt(start) >= 48 && text.byteAt(start) <= 57) return Option<Cursor>.none;
  const marker = markerName();
  const before = text.copyBytes(0, start);
  const after = text.copyBytes(end, text.byteLength);
  const marked = `${before}${marker}${after}`;
  const tokens = tokenizeAll(marked);
  const starts = tokenStarts(marked, tokens);
  const enclosing = enclosingBrackets(tokens);
  let index: usize = 0;
  while (index < tokens.length && (starts[index] != start || tokens[index].kind != TokenKind.identifier)) {
    index = index + 1;
  }
  // The position is in a comment, a string, or other text.
  if (index == tokens.length) return Option<Cursor>.none;
  return Option.some(Cursor({
    text: marked,
    prefix: text.copyBytes(start, at),
    start,
    end: start + marker.byteLength,
    at: index,
    tokens,
    starts,
    enclosing,
  }));
}

export function kindBefore(in cursor: Cursor, index: usize): TokenKind {
  return index > 0 ? cursor.tokens[index - 1].kind : TokenKind.eof;
}

function opens(kind: TokenKind): boolean {
  return kind == TokenKind.leftParen || kind == TokenKind.leftBrace || kind == TokenKind.leftBracket;
}

function closes(kind: TokenKind): boolean {
  return kind == TokenKind.rightParen || kind == TokenKind.rightBrace || kind == TokenKind.rightBracket;
}

// Whether the `{` at `index` holds fields or names, not statements.
function holdsFields(in cursor: Cursor, index: usize): boolean {
  const before = kindBefore(cursor, index);
  return before == TokenKind.leftParen || before == TokenKind.comma || before == TokenKind.colon
    || before == TokenKind.constKeyword || before == TokenKind.letKeyword || before == TokenKind.importKeyword;
}

// Whether the token at `index` is the `of` of a loop's head, not a name.
export function isLoopOf(in tokens: Array<Token>, in enclosing: Array<usize>, index: usize): boolean {
  if (index < 2 || tokens[index].kind != TokenKind.identifier || tokens[index].text != "of") return false;
  const open = enclosing[index];
  if (open >= tokens.length || tokens[open].kind != TokenKind.leftParen) return false;
  const before = tokens[index - 1].kind;
  return before == TokenKind.rightBrace || before == TokenKind.rightBracket
    || (before == TokenKind.identifier && tokens[index - 2].kind == TokenKind.constKeyword);
}

// The first token of the value before the dot at `dot`: `a.b(c)[d]` starts
// at `a`.
function receiverStart(in cursor: Cursor, dot: usize): usize {
  let index = dot;
  if (kindBefore(cursor, index) == TokenKind.question) index = index - 1;
  let reading = true;
  while (reading && index > 0) {
    const kind = cursor.tokens[index - 1].kind;
    reading = false;
    if (kind == TokenKind.rightParen || kind == TokenKind.rightBracket) {
      const open = cursor.enclosing[index - 1];
      if (open < index) {
        index = open;
        // A call or an index of what comes before; otherwise a group.
        const before = kindBefore(cursor, index);
        const loops = index > 0 && isLoopOf(cursor.tokens, cursor.enclosing, index - 1);
        reading = (before == TokenKind.identifier && !loops) || before == TokenKind.greater
          || before == TokenKind.rightParen || before == TokenKind.rightBracket;
      }
    } else if (kind == TokenKind.greater) {
      let depth: usize = 0;
      let at = index;
      while (at > 0 && !reading) {
        at = at - 1;
        const inner = cursor.tokens[at].kind;
        if (inner == TokenKind.greater) depth = depth + 1;
        if (inner == TokenKind.shiftRight) depth = depth + 2;
        if (inner == TokenKind.semicolon || inner == TokenKind.leftBrace) return index;
        if (inner == TokenKind.less) {
          depth = depth - 1;
          if (depth == 0) {
            index = at;
            reading = true;
          }
        }
      }
    } else if (kind == TokenKind.identifier || kind == TokenKind.string) {
      index = index - 1;
      if (kindBefore(cursor, index) == TokenKind.dot) {
        index = index - 1;
        if (kindBefore(cursor, index) == TokenKind.question) index = index - 1;
        reading = true;
      }
    }
  }
  return index;
}

// --- what the check knows there ----------------------------------------

function blockAround(in cursor: Cursor): usize {
  let open = cursor.enclosing[cursor.at];
  while (open < cursor.tokens.length) {
    if (cursor.tokens[open].kind == TokenKind.leftBrace && !holdsFields(cursor, open)) return open;
    open = cursor.enclosing[open];
  }
  return open;
}

// The byte the statement holding the marker starts at.
function statementStart(in cursor: Cursor, block: usize): usize {
  let index = cursor.at;
  while (index > 0) {
    const previous = index - 1;
    if (previous == block) return cursor.starts[index];
    const kind = cursor.tokens[previous].kind;
    if (cursor.enclosing[previous] == block && kind == TokenKind.semicolon) return cursor.starts[index];
    // A block's `}` ends a statement; a literal's does not.
    if (kind == TokenKind.rightBrace && cursor.enclosing[previous] < cursor.tokens.length
      && cursor.enclosing[cursor.enclosing[previous]] == block && !holdsFields(cursor, cursor.enclosing[previous])) {
      return cursor.starts[index];
    }
    index = previous;
  }
  return 0;
}

// What closes the brackets opened since the statement began.
function closers(in cursor: Cursor, block: usize): String {
  let output = TextBuffer();
  let open = cursor.enclosing[cursor.at];
  while (open < cursor.tokens.length && open != block) {
    const kind = cursor.tokens[open].kind;
    if (kind == TokenKind.leftParen) output.append(")");
    else if (kind == TokenKind.leftBracket) output.append("]");
    else output.append("}");
    open = cursor.enclosing[open];
  }
  return output.finish();
}

// The document as it may read once the statement is finished: as it stands,
// then ended where the marker or its line is, with its brackets closed or not,
// and last with the value before the marker alone.
function finishedTexts(in cursor: Cursor): Array<String> {
  const before = cursor.text.copyBytes(0, cursor.end);
  const after = cursor.text.copyBytes(cursor.end, cursor.text.byteLength);
  let lineEnd: usize = 0;
  while (lineEnd < after.byteLength && after.byteAt(lineEnd) != 10) { lineEnd = lineEnd + 1; }
  const rest = after.copyBytes(0, lineEnd);
  const below = after.copyBytes(lineEnd, after.byteLength);
  const block = blockAround(cursor);
  const closing = closers(cursor, block);
  let texts = Array<String>();
  texts.push(copy cursor.text);
  texts.push(`${before};${after}`);
  texts.push(`${before}${rest};${below}`);
  texts.push(`${before}${rest} {}${below}`);
  if (closing.byteLength > 0) {
    texts.push(`${before}${closing};${after}`);
    texts.push(`${before}${closing} {}${after}`);
  }
  let value = cursor.at;
  if (kindBefore(cursor, cursor.at) == TokenKind.dot) value = receiverStart(cursor, cursor.at - 1);
  const start = statementStart(cursor, block);
  const above = cursor.text.copyBytes(0, start);
  const alone = cursor.text.copyBytes(cursor.starts[value], cursor.end);
  texts.push(`${above}${alone};${below}`);
  return texts;
}

// Where the marker starts, in UTF-16 units.
function markerOffset(in text: String): usize {
  const marker = markerName();
  let index: usize = 0;
  while (index + marker.byteLength <= text.byteLength) {
    if (text.byteAt(index) == 122 && text.copyBytes(index, index + marker.byteLength) == marker) {
      return utf16Between(text, 0, index);
    }
    index = index + 1;
  }
  return 0;
}

function probeText(in project: NativeProject, moduleIndex: usize, in text: String): CompletionProbe {
  const module = editedModule(project, moduleIndex, text);
  const offset = markerOffset(text);
  const marker = markerName();
  return completionAt(module, project.graph.modules, moduleIndex, marker, offset);
}

function probeAt(in project: NativeProject, moduleIndex: usize, in cursor: Cursor): CompletionProbe {
  let best = CompletionProbe({});
  const texts = finishedTexts(cursor);
  for (const text of texts) {
    const probe = probeText(project, moduleIndex, text);
    if (!probe.reached) continue;
    if (!probe.member || probe.receiverType.byteLength > 0) return probe;
    if (!best.reached) best = probe;
  }
  return best;
}

// --- members -----------------------------------------------------------

function withoutPrefix(in text: String, in prefix: String): String {
  return text.startsWith(prefix) ? text.copyBytes(prefix.byteLength, text.byteLength) : copy text;
}

function labelsOf(in selector: String): Array<String> {
  let labels = Array<String>();
  let start: usize = 0;
  let index: usize = 0;
  while (index < selector.byteLength) {
    if (selector.byteAt(index) == 58) {
      labels.push(selector.copyBytes(start, index));
      start = index + 1;
    }
    index = index + 1;
  }
  return labels;
}

// `name(first: A, label: B): R throws E`, the parameters after an Objective-C
// method's first under their selector's labels.
function signatureText(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in name: String,
  in signature: ModuleFunctionSignature,
  in selector: String
): String {
  let names = copy signature.parameterNames;
  const labels = labelsOf(selector);
  let index: usize = 1;
  while (index < labels.length && index < signature.parameterTypes.length) {
    while (names.length <= index) { names.push(""); }
    if (labels[index].byteLength > 0) names[index] = copy labels[index];
    index = index + 1;
  }
  let output = TextBuffer();
  if (signature.asynchronous) output.append("async ");
  output.append(name);
  if (signature.typeParameters.length > 0) {
    output.append("<");
    index = 0;
    while (index < signature.typeParameters.length) {
      if (index > 0) output.append(", ");
      output.append(signature.typeParameters[index]);
      index = index + 1;
    }
    output.append(">");
  }
  output.append("(");
  output.append(parameterList(graph, moduleIndex, signature.parameterModes, names, signature.parameterTypes, signature.defaultedParameters, signature.comCall));
  output.append("): ");
  output.append(sourceTypeDisplayName(graph.modules, moduleIndex, signature.returnType));
  if (signature.errorType.byteLength > 0) {
    output.append(" throws ");
    output.append(sourceTypeDisplayName(graph.modules, moduleIndex, signature.errorType));
  }
  return output.finish();
}

// `setFrame(${1:frameRect}, display: ${2:flag})`.
function callSnippet(in name: String, in signature: ModuleFunctionSignature, in selector: String): String {
  const labels = labelsOf(selector);
  let output = TextBuffer();
  output.append(name);
  output.append("(");
  let index: usize = 0;
  while (index < signature.parameterTypes.length) {
    if (index > 0) output.append(", ");
    if (index > 0 && index < labels.length && labels[index].byteLength > 0) {
      output.append(labels[index]);
      output.append(": ");
    }
    const place = index + 1;
    let hint = `argument${place}`;
    if (index < signature.parameterNames.length && signature.parameterNames[index].byteLength > 0) {
      hint = copy signature.parameterNames[index];
    }
    output.append(`\${${place}:${hint}}`);
    index = index + 1;
  }
  output.append(")");
  return output.finish();
}

function offerDeclaredMethod(
  in cache: SourceCache,
  in graph: ModuleGraph,
  moduleIndex: usize,
  owner: usize,
  in method: ModuleMethodSignature,
  inout matches: Matches
): void {
  if (!wanted(matches, method.name)) return;
  if (method.line > 0) {
    const source = sourceOf(cache, graph.modules[owner].path);
    const declaration = declarationText(source, method.line, method.column, false);
    offerMethod(inout matches, method.name, declaration.code);
    return;
  }
  const signature = signatureText(graph, moduleIndex, method.name, method.signature, method.objectiveCSelector);
  if (method.objectiveCSelector.byteLength == 0) {
    offerMethod(inout matches, method.name, signature);
    return;
  }
  const affinity = method.signature.executorAffinity == "thread.main" ? "@thread(main) " : "";
  matches.items.push(CompletionItem({
    label: copy method.name,
    kind: METHOD,
    detail: `${affinity}${signature}  // ${method.objectiveCSelector}`,
    insertText: callSnippet(method.name, method.signature, method.objectiveCSelector),
    snippet: true,
  }));
}

// Whether code in `moduleIndex`, in the type itself when `inside`, may name a
// member of a type `owner` declares.
function memberVisible(in graph: ModuleGraph, moduleIndex: usize, owner: usize, inside: boolean, in visibility: String): boolean {
  if (visibility == "private") return inside;
  if (visibility != "internal") return true;
  return owner == moduleIndex || (graph.modules[owner].packageIdentity.byteLength > 0
    && graph.modules[owner].packageIdentity == graph.modules[moduleIndex].packageIdentity);
}

function typeAt(in graph: ModuleGraph, in location: ModuleSymbolLocation): Option<ModuleTypeSignature> {
  return copy graph.modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature;
}

// What `location`'s type declares itself: instance members, or those named
// on the type.
function offerDeclaredMembers(
  in cache: SourceCache,
  in graph: ModuleGraph,
  moduleIndex: usize,
  in location: ModuleSymbolLocation,
  in typeName: String,
  statics: boolean,
  inside: boolean,
  inout matches: Matches
): void {
  const type = match (typeAt(graph, location)) {
    some(found) => found;
    none => return;
  };
  const owner = location.moduleIndex;
  const objectiveC = type.foreignKind.startsWith("objc");
  for (const field of type.fields) {
    if (field.classProperty != statics || !wanted(matches, field.name)) continue;
    if (!memberVisible(graph, moduleIndex, owner, inside, field.visibility)) continue;
    let fieldType = copy field.typeName;
    match (aggregateFieldShape(graph.modules, moduleIndex, typeName, field.name)) {
      some(shape) => fieldType = copy shape.typeName;
      none => {}
    }
    const shown = sourceTypeDisplayName(graph.modules, moduleIndex, fieldType);
    const mark = field.readonlyField ? "readonly " : "";
    const detail = `${mark}${field.name}: ${shown}`;
    offerNamed(inout matches, field.name, objectiveC ? PROPERTY : FIELD, detail);
  }
  for (const method of type.methods) {
    if (method.staticMethod != statics) continue;
    if (!memberVisible(graph, moduleIndex, owner, inside, method.visibility)) continue;
    offerDeclaredMethod(cache, graph, moduleIndex, owner, method, inout matches);
  }
  if (!statics) return;
  for (const variant of type.variants) {
    if (!wanted(matches, variant.name)) continue;
    const payload = sourceTypeDisplayName(graph.modules, moduleIndex, variant.payloadType);
    const detail = payload.byteLength > 0 ? `${typeName}.${variant.name}(${payload})` : `${typeName}.${variant.name}`;
    const call = payload.byteLength > 0 ? `${variant.name}()` : "";
    offer(inout matches, variant.name, ENUM_MEMBER, detail, call, "");
  }
}

// The members of the type at `location`, of its Objective-C superclasses, and
// of the protocols a protocol adopts.
function offerTypeMembers(
  in cache: SourceCache,
  in graph: ModuleGraph,
  moduleIndex: usize,
  in typeName: String,
  statics: boolean,
  inside: boolean,
  inout matches: Matches
): void {
  let current = copy typeName;
  let depth: usize = 0;
  while (current.byteLength > 0 && depth < 64) {
    const location = match (memberTypeSymbolLocation(graph.modules, moduleIndex, current)) {
      some(found) => found;
      none => return;
    };
    const symbol = view graph.modules[location.moduleIndex].symbols[location.symbolIndex];
    const protocol = match (in symbol.typeSignature) {
      some(type) => type.foreignKind == "objcProtocol";
      none => false;
    };
    if (protocol) {
      const chain = objcProtocolChain(graph.modules, location);
      for (const adopted of chain) {
        offerDeclaredMembers(cache, graph, moduleIndex, adopted, current, statics, false, inout matches);
      }
      return;
    }
    offerDeclaredMembers(cache, graph, moduleIndex, location, current, statics, inside && depth == 0, inout matches);
    current = objectiveCSuperclass(graph.modules, moduleIndex, current, location);
    depth = depth + 1;
  }
}

// The methods the compiler gives its own collection, text, and number types;
// each type answers which it has.
function builtInMethodNames(): Array<String> {
  return Array<String>(
    "uncheckedAt", "uncheckedSet", "slice", "push", "clear", "pop", "reserveCapacity", "append", "appendRepeated",
    "copyWithin", "appendBytes", "appendAscii", "appendCodePoint", "finish", "byteAt", "copyBytes", "viewBytes", "startsWith",
    "endsWith", "contains", "byteIndexOf", "lastByteIndexOf", "split",
    "byteToUtf16", "utf16ToByte", "utf16IndexOf", "has", "get", "set", "update", "add", "remove", "delete",
    "initialize", "state", "reset", "upgrade", "next", "unlock",
    "wrappingAdd", "wrappingSubtract", "wrappingMultiply", "wrappingShiftLeft", "saturatingAdd", "saturatingSubtract",
    "saturatingMultiply", "toBits", "freeze", "store", "sum", "any", "all"
  );
}

function offerBuiltInMembers(in graph: ModuleGraph, moduleIndex: usize, in typeName: String, inout matches: Matches): void {
  const viewed = withoutPrefix(typeName, "view ");
  const plain = withoutPrefix(viewed, "readonly ");
  if (collectionHasLength(plain) || arrayElementType(plain).byteLength > 0) {
    offerNamed(inout matches, "length", PROPERTY, "length: usize");
  }
  if (collectionHasCapacity(plain)) offerNamed(inout matches, "capacity", PROPERTY, "capacity: usize");
  if (plain == "String" || plain == "TextBuffer") {
    offerNamed(inout matches, "byteLength", PROPERTY, "byteLength: usize");
    offerNamed(inout matches, "isEmpty", PROPERTY, "isEmpty: boolean");
  }
  const readonlyOwner = viewed.startsWith("readonly ");
  const names = builtInMethodNames();
  for (const name of names) {
    if (!wanted(matches, name)) continue;
    // A frozen collection keeps only what reads it.
    if (readonlyOwner && (name == "freeze" || name == "uncheckedSet" || mutates(name))) continue;
    match (collectionMethodSignature(typeName, name)) {
      some(signature) => {
        const detail = signatureText(graph, moduleIndex, name, signature, "");
        offerMethod(inout matches, name, detail);
      }
      none => {}
    }
  }
  const compared = vectorElementType(plain);
  if (compared == "boolean") {
    offerMethod(inout matches, "select", "select<V>(a: V, b: V): V  // a where the comparison holds, b where it does not");
  }
  match (genericTypeShape(plain)) {
    some(shape) => {
      offerStandardMembers(shape.base, inout matches);
      if (shape.base == "Map.Entry" && shape.arguments.length == 2) offerEntryFields(shape.arguments, inout matches);
    }
    none => offerStandardMembers(plain, inout matches);
  }
}

// What each step of a loop over a Map has.
function offerEntryFields(in arguments: Array<String>, inout matches: Matches): void {
  offer(inout matches, "key", FIELD, `key: ${arguments[0]}`, "", "0-key");
  offer(inout matches, "value", FIELD, `value: ${arguments[1]}`, "", "0-value");
}

function plainTypeName(in typeName: String): String {
  const viewed = withoutPrefix(typeName, "view ");
  return withoutPrefix(viewed, "readonly ");
}

function mutates(in name: String): boolean {
  return name == "push" || name == "clear" || name == "pop" || name == "reserveCapacity" || name == "append"
    || name == "appendRepeated" || name == "copyWithin" || name == "set" || name == "update" || name == "add"
    || name == "remove" || name == "delete";
}

// The members of a std type whose calls the compiler checks by name.
// shortcut: this list and offerStandardModule's are kept by hand; read them
// from the checker once it has a table of these calls.
function offerStandardMembers(in base: String, inout matches: Matches): void {
  if (base == "Arena") {
    offerMethod(inout matches, "create", "create<T>(value: T): view T  // moves the value into the arena");
  } else if (base == "Hasher") {
    offerMethod(inout matches, "add", "add<T>(in value: T): void  // feeds one part of the hash");
  } else if (base == "Task") {
    offerMethod(inout matches, "cancel", "async cancel(): void  // asks the task to stop and waits for it");
  } else if (base == "TaskScope") {
    offerMethod(inout matches, "schedule", "schedule(target: thread.main, operation: () => void): TaskControl  // starts work the scope owns");
    offerMethod(inout matches, "cancel", "async cancel(): void  // asks every child to stop and waits for them");
    offerMethod(inout matches, "close", "async close(): void  // waits for every child");
  } else if (base == "TaskControl") {
    offerMethod(inout matches, "requestCancel", "requestCancel(): void  // asks the work to stop without waiting");
  } else if (base == "Mutex") {
    offerMethod(inout matches, "withLock", "withLock<R>(operation: (inout value: T) => R): R  // runs with the lock held");
  } else if (base == "Sender") {
    offerMethod(inout matches, "send", "async send(value: T): void throws ChannelClosed<T>");
    offerMethod(inout matches, "close", "close(): void");
    offerMethod(inout matches, "sync", "sync(): SyncSender<T>  // the same end for blocking code");
  } else if (base == "Receiver") {
    offerMethod(inout matches, "receive", "async receive(): Option<T>  // none once the channel is closed and empty");
    offerMethod(inout matches, "close", "close(): void");
    offerMethod(inout matches, "sync", "sync(): SyncReceiver<T>  // the same end for blocking code");
  } else if (base == "SyncSender") {
    offerMethod(inout matches, "send", "send(value: T): void throws ChannelClosed<T>  // blocks the thread");
    offerMethod(inout matches, "close", "close(): void");
  } else if (base == "SyncReceiver") {
    offerMethod(inout matches, "receive", "receive(): Option<T>  // blocks the thread");
    offerMethod(inout matches, "close", "close(): void");
  } else if (base == "OneshotSender") {
    offerMethod(inout matches, "send", "send(value: T): void throws ChannelClosed<T>  // sends the one value");
  } else if (base == "ChannelClosed") {
    offerNamed(inout matches, "value", FIELD, "value: T  // the value that was not sent");
  } else if (base == "Utf8Error" || base == "__z_std_text_Utf8Error") {
    offerNamed(inout matches, "byteOffset", FIELD, "readonly byteOffset: usize");
  } else if (base == "Generator") {
    offerMethod(inout matches, "next", "next(): Option<T>  // runs to the next yield");
  } else if (base == "AsyncGenerator") {
    offerMethod(inout matches, "next", "async next(): Option<T>  // runs to the next yield");
  }
}

// Drops what an earlier list already offered the same way.
function withoutRepeats(inout matches: Matches): void {
  let seen = Set<String>();
  let kept = Array<CompletionItem>();
  for (const item of matches.items) {
    const key = `${item.label}\n${item.detail}`;
    if (seen.has(key)) continue;
    seen.add(copy key);
    kept.push(copy item);
  }
  matches.items = kept;
}

function offerInstanceMembers(
  in cache: SourceCache,
  in graph: ModuleGraph,
  moduleIndex: usize,
  in probe: CompletionProbe,
  inout matches: Matches
): void {
  let typeName = transparentTypeName(graph.modules, moduleIndex, probe.receiverType);
  const target = nullableTargetType(typeName);
  if (target.byteLength > 0) typeName = target;
  if (probe.optionalAccess) {
    match (genericTypeShape(typeName)) {
      some(shape) => if (shape.base == "Option" && shape.arguments.length == 1) typeName = copy shape.arguments[0];
      none => {}
    }
  }
  if (probe.receiverTraits.length > 0) {
    for (const bound of probe.receiverTraits) {
      offerTypeMembers(cache, graph, moduleIndex, bound, false, false, inout matches);
    }
    return;
  }
  offerBuiltInMembers(graph, moduleIndex, typeName, inout matches);
  const declared = plainTypeName(typeName);
  let inside = false;
  for (const name of probe.names) {
    if (name.name == "this" && name.typeName == declared) inside = true;
  }
  offerTypeMembers(cache, graph, moduleIndex, declared, false, inside, inout matches);
}

// --- members of a name -------------------------------------------------

function offerCall(inout matches: Matches, in name: String, in signature: String): void {
  const detail = `${name}${signature}`;
  offerMethod(inout matches, name, detail);
}

function offerStandardModule(in header: String, inout matches: Matches): void {
  if (header == "std/console") {
    offerCall(inout matches, "log", "(...values): void  // stdout, with a newline");
    offerCall(inout matches, "write", "(...values): void  // stdout, without one");
    offerCall(inout matches, "error", "(...values): void  // stderr, with a newline");
    offerCall(inout matches, "debug", "(...values): void  // stderr, in debug builds");
  } else if (header == "std/fs") {
    offerCall(inout matches, "readText", "(in path: String): String throws String");
    offerCall(inout matches, "readBytes", "(in path: String): Array<u8> throws String");
    offerCall(inout matches, "writeText", "(in path: String, in text: String): void throws String");
    offerCall(inout matches, "writeBytes", "(in path: String, in bytes: Slice<u8>): void throws String");
    offerCall(inout matches, "saveText", "(in path: String, in text: String): void throws String  // over a file, keeping its permissions");
    offerCall(inout matches, "saveBytes", "(in path: String, in bytes: Array<u8>): void throws String  // over a file, keeping its permissions");
    offerCall(inout matches, "replace", "(in source: String, in destination: String): void throws String  // atomic");
    offerCall(inout matches, "exists", "(in path: String): boolean");
    offerCall(inout matches, "isDirectory", "(in path: String): boolean");
    offerCall(inout matches, "createDirectories", "(in path: String): void throws String");
    offerCall(inout matches, "list", "(in path: String): Array<String> throws String");
    offerCall(inout matches, "delete", "(in path: String): void throws String");
    offerCall(inout matches, "deleteTree", "(in path: String): void throws String");
    offerCall(inout matches, "realPath", "(in path: String): String throws String");
    offerCall(inout matches, "lock", "(in path: String): fs.Lock throws String");
    offerNamed(inout matches, "Lock", STRUCT, "fs.Lock  // an exclusive lock between processes");
  } else if (header == "std/process") {
    offerCall(inout matches, "args", "(): Array<String>");
    offerCall(inout matches, "executablePath", "(): String throws String  // the running program's real path");
    offerCall(inout matches, "environment", "(in name: String): Option<String> throws String  // none when it is not set");
    offerCall(inout matches, "run", "(in program: String, arguments: Slice<String>): i32 throws String  // its exit code");
  } else if (header == "std/io") {
    offerNamed(inout matches, "stdin", PROPERTY, "stdin.read(inout bytes: Array<u8>): usize throws String");
    offerNamed(inout matches, "stdout", PROPERTY, "stdout.write(bytes), stdout.flush()");
  } else if (header == "std/math") {
    offerCall(inout matches, "trunc", "(value: f64): f64  // toward zero; also f32");
    offerCall(inout matches, "toF32", "(value: f64): f32  // to the nearest");
  } else if (header == "std/embed") {
    offerCall(inout matches, "bytes", "(path): embed.StaticBytes  // a file's bytes, read when compiling");
    offerNamed(inout matches, "StaticBytes", STRUCT, "embed.StaticBytes  // bytes that live as long as the program");
  } else if (header == "std/thread") {
    offerCall(inout matches, "spawn", "<T, E?>(operation: () => T throws E?): Task<T, E?>  // starts one thread");
    offerNamed(inout matches, "main", PROPERTY, "thread.main  // the main thread, as a place to run");
    offerCall(inout matches, "drainMain", "(): Option<u64>  // runs what waits for the main thread");
  } else if (header == "std/objc") {
    offerNamed(inout matches, "Object", CLASS, "objc.Object  // any Objective-C object; narrow it with instanceof");
    offerCall(inout matches, "selector", "(Type.method): objc.Selector");
    offerCall(inout matches, "optionalCall", "(super.method(...)): Option<T>  // none when it is not implemented");
    offerCall(inout matches, "pool", "<T, E?>(operation: () => T throws E?): T throws E?  // an autorelease pool");
    offerCall(inout matches, "connect", "(control, operation: move () => void): objc.Connection");
    offerCall(inout matches, "bind", "(object, protocols: { property: controller }): objc.Binding");
    offerCall(inout matches, "register", "({ add, remove }): objc.Registration");
    offer(inout matches, "adapt", METHOD, "adapt<P>(controller): objc.Adapter<P>", "adapt<>()", "");
    offerNamed(inout matches, "Connection", CLASS, "objc.Connection  // a target and action, until released");
    offerNamed(inout matches, "Binding", CLASS, "objc.Binding  // a protocol binding, until released");
    offerNamed(inout matches, "Registration", CLASS, "objc.Registration  // a registration, until released");
    offer(inout matches, "Adapter", CLASS, "objc.Adapter<P>  // carries a protocol implementation", "Adapter<>", "");
  } else if (header == "std/build") {
    offerNamed(inout matches, "release", PROPERTY, "build.release: boolean");
  } else if (header == "std/target") {
    offerTargetFacts(inout matches);
  }
}

function offerTargetFacts(inout matches: Matches): void {
  offer(inout matches, "macos", PROPERTY, "target.macos: boolean  // compiling for macOS", "", "0-macos");
  offer(inout matches, "linux", PROPERTY, "target.linux: boolean  // compiling for Linux", "", "0-linux");
  offer(inout matches, "windows", PROPERTY, "target.windows: boolean  // compiling for Windows", "", "0-windows");
  offer(inout matches, "arm64", PROPERTY, "target.arm64: boolean  // compiling for arm64", "", "0-arm64");
  offer(inout matches, "x64", PROPERTY, "target.x64: boolean  // compiling for x64", "", "0-x64");
}

// The std header that gives `name` in the program, as a module or a value
// taken from one, or "".
function standardHeaderOf(in program: Program, in name: String): String {
  for (const declaration of program.imports) {
    if (!declaration.header.startsWith("std/")) continue;
    if (!declaration.selective) {
      if (declaration.moduleName == name) return copy declaration.header;
      continue;
    }
    for (const binding of declaration.bindings) {
      if (binding.localName != name) continue;
      if (binding.importedName == "thread" || binding.importedName == "build" || binding.importedName == "target"
        || binding.importedName == "scheduler") return copy declaration.header;
    }
  }
  return "";
}

function standardKind(in name: String): usize {
  return name.byteAt(0) >= 65 && name.byteAt(0) <= 90 ? STRUCT : FUNCTION;
}

function symbolKind(in symbol: ModuleSymbol): usize {
  if (symbol.kind == ModuleSymbolKind.functionSymbol) return FUNCTION;
  if (symbol.kind == ModuleSymbolKind.classSymbol) return CLASS;
  if (symbol.kind == ModuleSymbolKind.structSymbol) return STRUCT;
  if (symbol.kind == ModuleSymbolKind.enumSymbol) return ENUM;
  if (symbol.kind == ModuleSymbolKind.traitSymbol) return INTERFACE;
  if (symbol.kind == ModuleSymbolKind.typeAliasSymbol) return TYPE_PARAMETER;
  if (symbol.kind == ModuleSymbolKind.namespaceSymbol) return MODULE;
  match (in symbol.functionSignature) {
    some(_) => return FUNCTION;
    none => {}
  }
  match (in symbol.typeSignature) {
    some(type) => {
      if (type.foreignKind == "objcInterface") return CLASS;
      if (type.foreignKind == "objcProtocol") return INTERFACE;
      return type.variants.length > 0 || type.foreignKind == "enum" ? ENUM : STRUCT;
    }
    none => {}
  }
  if (symbol.foreignHeader.byteLength > 0) return CONSTANT;
  return VARIABLE;
}

// How a header's name, `name` being what is left of it after a namespace,
// reads in a list.
export function foreignDetail(in graph: ModuleGraph, moduleIndex: usize, in symbol: ModuleSymbol, in name: String): String {
  match (in symbol.functionSignature) {
    some(shared) => {
      const text = signatureText(graph, moduleIndex, name, shared.signature, "");
      return `function ${text}`;
    }
    none => {}
  }
  match (in symbol.typeSignature) {
    some(type) => {
      if (type.foreignKind == "objcInterface") {
        const affinity = type.executorAffinity == "thread.main" ? "@thread(main) " : "";
        return `${affinity}Objective-C class ${name}`;
      }
      if (type.foreignKind == "objcProtocol") return `Objective-C protocol ${name}`;
      return type.variants.length > 0 || type.foreignKind == "enum" ? `enum ${name}` : `struct ${name}`;
    }
    none => {}
  }
  if (symbol.kind == ModuleSymbolKind.typeAliasSymbol) {
    return `type ${name} = ${sourceTypeDisplayName(graph.modules, moduleIndex, symbol.importedName)}`;
  }
  return `${name}: ${sourceTypeDisplayName(graph.modules, moduleIndex, symbol.valueType)}`;
}

// A symbol as its declaration reads, found through imports.
function symbolDetail(in cache: SourceCache, in graph: ModuleGraph, moduleIndex: usize, in name: String, in symbol: ModuleSymbol): String {
  match (declaredSymbol(graph, moduleIndex, name)) {
    some(target) => {
      const declared = symbolAt(graph, target);
      if (declared.foreignHeader.byteLength == 0 && declared.line > 0) {
        const source = sourceOf(cache, graph.modules[target.moduleIndex].path);
        const constant = declared.kind == ModuleSymbolKind.constantSymbol;
        const text = declarationText(source, declared.line, declared.column, constant);
        return copy text.code;
      }
    }
    none => {}
  }
  if (symbol.foreignHeader.byteLength > 0) return foreignDetail(graph, moduleIndex, symbol, name);
  if (symbol.kind == ModuleSymbolKind.namespaceSymbol) return `import ${name} from "${symbol.importedName}"`;
  return copy name;
}

// The declaration's kind behind an imported name.
function declaredKind(in graph: ModuleGraph, moduleIndex: usize, in name: String, in symbol: ModuleSymbol): usize {
  match (declaredSymbol(graph, moduleIndex, name)) {
    some(target) => {
      const declared = symbolAt(graph, target);
      return symbolKind(declared);
    }
    none => return symbolKind(symbol);
  }
}

// What a Z module gives a module that imports it whole.
function offerModuleExports(in cache: SourceCache, in graph: ModuleGraph, moduleIndex: usize, target: usize, inout matches: Matches): void {
  for (const symbol of graph.modules[target].symbols) {
    if (!wanted(matches, symbol.name) || !symbolVisibleToModule(graph.modules, target, moduleIndex, symbol)) continue;
    const detail = symbolDetail(cache, graph, target, symbol.name, symbol);
    const kind = declaredKind(graph, target, symbol.name, symbol);
    offerNamed(inout matches, symbol.name, kind, detail);
  }
  for (const symbol of graph.modules[target].reexports) {
    if (!wanted(matches, symbol.name)) continue;
    const detail = symbolDetail(cache, graph, target, symbol.name, symbol);
    const kind = declaredKind(graph, target, symbol.name, symbol);
    offerNamed(inout matches, symbol.name, kind, detail);
  }
}

// The names a header puts under `path`, and the namespaces nested in it.
function offerForeignNames(in graph: ModuleGraph, moduleIndex: usize, in path: String, inout matches: Matches): void {
  // A framework has more names than one list holds: what programs use most
  // comes first.
  let nested = Set<String>();
  let rank: usize = 0;
  while (rank < 4) {
    offerForeignRank(graph, moduleIndex, path, rank, inout nested, inout matches);
    rank = rank + 1;
  }
}

function foreignRank(in symbol: ModuleSymbol): usize {
  const kind = symbolKind(symbol);
  if (kind == CLASS || kind == INTERFACE) return 0;
  if (kind == ENUM) return 1;
  return kind == FUNCTION ? 2 : 3;
}

function offerForeignRank(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in path: String,
  rank: usize,
  inout nested: Set<String>,
  inout matches: Matches
): void {
  const prefix = `${path}.`;
  for (const symbol of graph.modules[moduleIndex].symbols) {
    if (foreignRank(symbol) != rank || !symbol.name.startsWith(prefix)) continue;
    let end = prefix.byteLength;
    while (end < symbol.name.byteLength && symbol.name.byteAt(end) != 46) { end = end + 1; }
    const name = symbol.name.copyBytes(prefix.byteLength, end);
    if (!wanted(matches, name)) continue;
    if (end == symbol.name.byteLength) {
      const detail = foreignDetail(graph, moduleIndex, symbol, name);
      const kind = symbolKind(symbol);
      offerNamed(inout matches, name, kind, detail);
      continue;
    }
    const full = symbol.name.copyBytes(0, end);
    const own = moduleSymbolIndex(graph.modules[moduleIndex], full);
    if (own < graph.modules[moduleIndex].symbols.length || nested.has(name)) continue;
    nested.add(copy name);
    const detail = `native namespace ${name}`;
    offerNamed(inout matches, name, MODULE, detail);
  }
}

// What follows a dot after a type, a module, or a namespace.
function offerNameMembers(
  in cache: SourceCache,
  in project: NativeProject,
  moduleIndex: usize,
  in receiver: String,
  inside: boolean,
  inout matches: Matches
): void {
  const graph = view project.graph;
  if (receiver == "Option" || receiver.startsWith("Option<")) {
    offer(inout matches, "some", ENUM_MEMBER, "some(value: T): Option<T>", "some()", "");
    offerNamed(inout matches, "none", ENUM_MEMBER, "none: Option<T>");
    offerMethod(inout matches, "fromNullable", "fromNullable(value: T | null): Option<T>");
    return;
  }
  if (receiver == "OnceState") {
    offerNamed(inout matches, "empty", ENUM_MEMBER, "OnceState.empty");
    offerNamed(inout matches, "initialized", ENUM_MEMBER, "OnceState.initialized");
    offerNamed(inout matches, "closed", ENUM_MEMBER, "OnceState.closed");
    return;
  }
  if (receiver == "String") {
    offerMethod(inout matches, "from", "from(value: cstring): String  // copies C text");
    offerMethod(inout matches, "fromBytes", "fromBytes(value: Slice<u8>): String throws Utf8Error  // checks and copies UTF-8");
    return;
  }
  if (isNumericTypeName(receiver)) {
    if (isFloatTypeName(receiver) || (isIntegerTypeName(receiver) && receiver.startsWith("i"))) {
      const detail = `fromBits(bits): ${receiver}  // the value with these bits`;
      offerMethod(inout matches, "fromBits", detail);
    }
    return;
  }
  const header = standardHeaderOf(project.modules[moduleIndex].program, receiver);
  if (header == "std/async") {
    offerMethod(inout matches, "yield", "async yield(): void  // lets other tasks run");
    return;
  }
  if (header.byteLength > 0) offerStandardModule(header, inout matches);
  const transparent = transparentTypeName(graph.modules, moduleIndex, receiver);
  if (arrayElementType(transparent).byteLength > 0) {
    const detail = `withCapacity(minimumCapacity: usize): ${receiver}  // empty, with room`;
    offerMethod(inout matches, "withCapacity", detail);
    return;
  }
  const vectorItem = vectorElementType(transparent);
  if (vectorItem.byteLength > 0 && vectorItem != "boolean") {
    offer(inout matches, "zero", FIELD, `zero: ${receiver}  // all zeros`, "", "0-zero");
    const loads = `load(values: Slice<${vectorItem}>, start: usize): ${receiver}  // reads from start on`;
    offerMethod(inout matches, "load", loads);
    const fills = `fill(value: ${vectorItem}): ${receiver}  // the same value in every place`;
    offerMethod(inout matches, "fill", fills);
    return;
  }
  match (genericTypeShape(transparent)) {
    some(shape) => if (shape.base == "Channel") {
      offerMethod(inout matches, "bounded", "bounded(capacity: usize): { sender: Sender<T>, receiver: Receiver<T> }");
      offerMethod(inout matches, "oneshot", "oneshot(): { sender: OneshotSender<T>, receiver: Receiver<T> }  // one value");
      return;
    }
    none => {}
  }
  const own = moduleSymbolIndex(graph.modules[moduleIndex], receiver);
  if (own < graph.modules[moduleIndex].symbols.length
    && graph.modules[moduleIndex].symbols[own].kind == ModuleSymbolKind.namespaceSymbol) {
    match (in graph.modules[moduleIndex].symbols[own].targetModule) {
      some(target) => {
        offerModuleExports(cache, graph, moduleIndex, target, inout matches);
        return;
      }
      none => {}
    }
  }
  if (qualifiedTypeMember(transparent) == "NSData") {
    const data = sourceTypeDisplayName(graph.modules, moduleIndex, transparent);
    offerMethod(inout matches, "copy", `copy(in bytes: Slice<u8>): ${data}  // copies the bytes`);
    offerMethod(inout matches, "borrow", `borrow(bytes: embed.StaticBytes): ${data}  // no copy`);
  }
  offerTypeMembers(cache, graph, moduleIndex, transparent, true, inside, inout matches);
  offerForeignNames(graph, moduleIndex, receiver, inout matches);
}

// Whether `text` can name a type, a module, or a member of one: a string or
// another value cannot.
function spellsName(in text: String): boolean {
  let index: usize = 0;
  while (index < text.byteLength) {
    const byte = text.byteAt(index);
    const joins = byte == 32 || byte == 44 || byte == 46 || byte == 60 || byte == 62 || byte == 124;
    if (!joins && !isIdentifierByte(byte)) return false;
    index = index + 1;
  }
  return text.byteLength > 0;
}

function receiverText(in cursor: Cursor): String {
  const dot = cursor.at - 1;
  let index = receiverStart(cursor, dot);
  let output = TextBuffer();
  while (index < dot) {
    output.append(cursor.tokens[index].text);
    if (cursor.tokens[index].kind == TokenKind.comma) output.append(" ");
    index = index + 1;
  }
  return output.finish();
}

function offerMembers(
  in cache: SourceCache,
  in project: NativeProject,
  moduleIndex: usize,
  in cursor: Cursor,
  inout matches: Matches
): void {
  const spelled = receiverText(cursor);
  if (spelled.startsWith("expect(")) {
    offerMethod(inout matches, "toEqual", "toEqual(expected: T): void  // fails the test when the two differ");
    return;
  }
  const probe = probeAt(project, moduleIndex, cursor);
  if (probe.receiverType.byteLength > 0) {
    offerInstanceMembers(cache, project.graph, moduleIndex, probe, inout matches);
    return;
  }
  let inside = false;
  for (const name of probe.names) {
    // A local whose type is not known: its name is not a type's.
    if (name.name == spelled) return;
    if (name.name == "this" && name.typeName == spelled) inside = true;
  }
  if (spellsName(spelled)) offerNameMembers(cache, project, moduleIndex, spelled, inside, inout matches);
}

// --- names in scope ----------------------------------------------------

function keywords(): Array<String> {
  return Array<String>(
    "as", "async", "attempt", "await", "break", "class", "const", "constructor", "continue", "copy", "deinit", "else",
    "enum", "export", "false", "for", "from", "function", "if", "implements", "import", "in", "inout", "instanceof",
    "internal", "let", "match", "move", "new", "null", "of", "out", "overload", "private", "public", "readonly",
    "return", "scope", "select", "static", "struct", "task", "test", "throw", "throws", "trait", "true", "try", "type",
    "unsafe", "view", "weak", "while", "yield"
  );
}

function builtInTypes(): Array<String> {
  return Array<String>(
    "void", "boolean", "String", "cstring", "Slice", "Array", "Option", "Result", "Task", "Weak", "i8", "i16", "i32",
    "i64", "u8", "u16", "u32", "u64", "f32", "f64", "usize", "isize"
  );
}

function offerKeywords(inout matches: Matches): void {
  const types = builtInTypes();
  for (const type of types) {
    const sort = `7-${type}`;
    offer(inout matches, type, KEYWORD, "built-in type", "", sort);
  }
  const words = keywords();
  for (const keyword of words) {
    const sort = `8-${keyword}`;
    offer(inout matches, keyword, KEYWORD, "keyword", "", sort);
  }
}

function offerNames(
  in cache: SourceCache,
  in project: NativeProject,
  moduleIndex: usize,
  in cursor: Cursor,
  inout matches: Matches
): void {
  const graph = view project.graph;
  const probe = probeAt(project, moduleIndex, cursor);
  let seen = Set<String>();
  // The binding declared last is the one in scope.
  let index = probe.names.length;
  while (index > 0) {
    index = index - 1;
    const name = view probe.names[index];
    if (seen.has(name.name) || !wanted(matches, name.name)) continue;
    seen.add(copy name.name);
    const type = sourceTypeDisplayName(graph.modules, moduleIndex, name.typeName);
    const mark = name.mutableBinding ? "let " : "const ";
    let detail = type.byteLength > 0 ? `${mark}${name.name}: ${type}` : `${mark}${name.name}`;
    if (name.name == "this") detail = `this: ${type}`;
    const sort = `0-${name.name}`;
    offer(inout matches, name.name, VARIABLE, detail, "", sort);
  }
  for (const symbol of graph.modules[moduleIndex].symbols) {
    if (!wanted(matches, symbol.name) || seen.has(symbol.name) || symbol.name.startsWith("__z_")) continue;
    if (dotted(symbol.name)) continue;
    // Each member of an overload set has a signature of its own.
    if (!symbol.overloaded) seen.add(copy symbol.name);
    const detail = symbolDetail(cache, graph, moduleIndex, symbol.name, symbol);
    const kind = declaredKind(graph, moduleIndex, symbol.name, symbol);
    const sort = `1-${symbol.name}`;
    offer(inout matches, symbol.name, kind, detail, "", sort);
  }
  // What the compiler provides itself has no symbol.
  for (const declaration of project.modules[moduleIndex].program.imports) {
    for (const binding of declaration.bindings) {
      if (seen.has(binding.localName) || !wanted(matches, binding.localName)) continue;
      seen.add(copy binding.localName);
      const detail = `${binding.importedName} from "${declaration.header}"`;
      const sort = `1-${binding.localName}`;
      offer(inout matches, binding.localName, standardKind(binding.importedName), detail, "", sort);
    }
  }
  offerKeywords(inout matches);
}

function dotted(in name: String): boolean {
  let index: usize = 0;
  while (index < name.byteLength) {
    if (name.byteAt(index) == 46) return true;
    index = index + 1;
  }
  return false;
}

// --- places with names of their own ------------------------------------

// The names already written between the braces opened at `open`.
function writtenNames(in cursor: Cursor, open: usize): Set<String> {
  let names = Set<String>();
  let index = open + 1;
  while (index < cursor.tokens.length && cursor.enclosing[index] >= open) {
    const before = cursor.tokens[index - 1].kind;
    if (cursor.enclosing[index] == open && index != cursor.at
      && (before == TokenKind.leftBrace || before == TokenKind.comma)) names.add(copy cursor.tokens[index].text);
    if (cursor.enclosing[index] == open && cursor.tokens[index].kind == TokenKind.rightBrace) return names;
    index = index + 1;
  }
  return names;
}

// Whether the marker stands where a field or an imported name is written.
function namesEntry(in cursor: Cursor): boolean {
  const before = kindBefore(cursor, cursor.at);
  return before == TokenKind.leftBrace || before == TokenKind.comma;
}

// `import { | } from "header"`.
function offerImports(
  in cache: SourceCache,
  in project: NativeProject,
  moduleIndex: usize,
  in cursor: Cursor,
  open: usize,
  inout matches: Matches
): void {
  if (!namesEntry(cursor)) return;
  let index = cursor.at + 1;
  while (index < cursor.tokens.length && cursor.tokens[index].kind != TokenKind.string) {
    if (cursor.tokens[index].kind == TokenKind.semicolon) return;
    index = index + 1;
  }
  if (index == cursor.tokens.length) return;
  const header = copy cursor.tokens[index].text;
  const written = writtenNames(cursor, open);
  const graph = view project.graph;
  let found = Matches({ prefix: copy matches.prefix });
  const module = editedModule(project, moduleIndex, cursor.text);
  for (const declaration of module.program.imports) {
    if (declaration.header != header) continue;
    match (importTarget(project.modules, module, declaration)) {
      some(target) => offerModuleExports(cache, graph, moduleIndex, target, inout found);
      none => {}
    }
  }
  if (found.items.length == 0) {
    const names = intrinsicStandardExports(header);
    for (const name of names) {
      const detail = `${name} from "${header}"`;
      offerNamed(inout found, name, standardKind(name), detail);
    }
  }
  if (found.items.length == 0) offerHeaderExports(project, header, inout found);
  for (const item of found.items) {
    if (!written.has(item.label)) matches.items.push(copy item);
  }
}

// What a header gives a selective import, once any import has read it.
function offerHeaderExports(in project: NativeProject, in header: String, inout matches: Matches): void {
  for (const foreign of project.foreignModules) {
    if (foreign.contracts.moduleSpecifier != header) continue;
    for (const declaration of foreign.contracts.functions) {
      const detail = `function ${declaration.name}`;
      offerHeaderExport(declaration.name, FUNCTION, detail, inout matches);
    }
    for (const constant of foreign.contracts.constants) {
      const detail = `${constant.name}: ${constant.typeName}`;
      offerHeaderExport(constant.name, CONSTANT, detail, inout matches);
    }
    for (const type of foreign.contracts.types) {
      const detail = `struct ${type.name}`;
      offerHeaderExport(type.name, STRUCT, detail, inout matches);
    }
    for (const type of foreign.contracts.objectiveCInterfaces) {
      const detail = `Objective-C class ${type.name}`;
      offerHeaderExport(type.name, CLASS, detail, inout matches);
    }
    for (const alias of foreign.contracts.objectiveCAliases) {
      const detail = `type ${alias.name} = ${alias.className == "id" ? "objc.Object" : copy alias.className}`;
      offerHeaderExport(alias.name, TYPE_PARAMETER, detail, inout matches);
    }
    for (const type of foreign.contracts.objectiveCProtocols) {
      const detail = `Objective-C protocol ${type.name}`;
      offerHeaderExport(type.name, INTERFACE, detail, inout matches);
    }
  }
  withoutRepeats(inout matches);
}

// A header's name, or the namespace it is in.
function offerHeaderExport(in name: String, kind: usize, in detail: String, inout matches: Matches): void {
  let end: usize = 0;
  while (end < name.byteLength && name.byteAt(end) != 46) { end = end + 1; }
  if (end == name.byteLength) {
    offerNamed(inout matches, name, kind, detail);
    return;
  }
  const namespace = name.copyBytes(0, end);
  const nested = `native namespace ${namespace}`;
  offerNamed(inout matches, namespace, MODULE, nested);
}

// The fields of `typeName`, for a literal of it or a pattern that takes it
// apart.
function offerFields(
  in project: NativeProject,
  moduleIndex: usize,
  in typeName: String,
  in written: Set<String>,
  literal: boolean,
  inout matches: Matches
): void {
  const graph = view project.graph;
  const plain = transparentTypeName(graph.modules, moduleIndex, typeName);
  const location = match (memberTypeSymbolLocation(graph.modules, moduleIndex, plain)) {
    some(found) => found;
    none => return;
  };
  const type = match (typeAt(graph, location)) {
    some(found) => found;
    none => return;
  };
  for (const field of type.fields) {
    if (field.classProperty || written.has(field.name) || !wanted(matches, field.name)) continue;
    if (!memberVisible(graph, moduleIndex, location.moduleIndex, false, field.visibility)) continue;
    let fieldType = copy field.typeName;
    match (aggregateFieldShape(graph.modules, moduleIndex, plain, field.name)) {
      some(shape) => fieldType = copy shape.typeName;
      none => {}
    }
    const shown = sourceTypeDisplayName(graph.modules, moduleIndex, fieldType);
    const mark = field.hasDefault ? "?" : "";
    const detail = `${field.name}${mark}: ${shown}`;
    const insert = literal ? `${field.name}: ` : copy field.name;
    const sort = `0-${field.name}`;
    offer(inout matches, field.name, FIELD, detail, insert, sort);
  }
}

function payloadOf(in project: NativeProject, moduleIndex: usize, in typeName: String, in variant: String): String {
  const graph = view project.graph;
  const plain = transparentTypeName(graph.modules, moduleIndex, typeName);
  match (genericTypeShape(plain)) {
    some(shape) => if (shape.base == "Option" && variant == "some" && shape.arguments.length == 1) {
      return copy shape.arguments[0];
    }
    none => {}
  }
  const location = match (memberTypeSymbolLocation(graph.modules, moduleIndex, plain)) {
    some(found) => found;
    none => return "";
  };
  const type = match (typeAt(graph, location)) {
    some(found) => found;
    none => return "";
  };
  for (const candidate of type.variants) {
    if (candidate.name == variant) return copy candidate.payloadType;
  }
  return "";
}

// The type of `value`, written where the marker's statement starts.
function typeOfText(in project: NativeProject, moduleIndex: usize, in cursor: Cursor, in value: String): String {
  const block = blockAround(cursor);
  const start = statementStart(cursor, block);
  const above = cursor.text.copyBytes(0, start);
  const below = cursor.text.copyBytes(cursor.end, cursor.text.byteLength);
  const marker = markerName();
  const probe = probeText(project, moduleIndex, `${above}${value}.${marker};${below}`);
  return copy probe.receiverType;
}

function textOf(in cursor: Cursor, first: usize, end: usize): String {
  if (first >= end || end >= cursor.starts.length) return "";
  return trimmedText(cursor.text, cursor.starts[first], cursor.starts[end]);
}

// `Point({ | })`, `Shape.box({ | })`, or a match arm's `box({ | })`.
function offerLiteralFields(in project: NativeProject, moduleIndex: usize, in cursor: Cursor, open: usize, inout matches: Matches): boolean {
  if (open < 2 || !namesEntry(cursor) || kindBefore(cursor, open) != TokenKind.leftParen) return false;
  const call = open - 1;
  const first = receiverStart(cursor, call);
  if (first == call) return false;
  let name = TextBuffer();
  let index = first;
  let dot = call;
  while (index < call) {
    if (cursor.tokens[index].kind == TokenKind.dot) dot = index;
    name.append(cursor.tokens[index].text);
    index = index + 1;
  }
  const typeName = name.finish();
  if (!spellsName(typeName)) return false;
  const written = writtenNames(cursor, open);
  if (typeName == "Arena") {
    offer(inout matches, "initialCapacity", FIELD, "initialCapacity?: usize", "initialCapacity: ", "0-initialCapacity");
    return true;
  }
  offerFields(project, moduleIndex, typeName, written, true, inout matches);
  if (matches.items.length > 0) return true;
  if (dot < call) {
    const owner = textOf(cursor, first, dot);
    const payload = payloadOf(project, moduleIndex, owner, cursor.tokens[call - 1].text);
    if (payload.byteLength > 0) offerFields(project, moduleIndex, payload, written, true, inout matches);
    return matches.items.length > 0;
  }
  // An arm: the block around it is a match's, after its subject.
  const block = cursor.enclosing[first];
  if (block >= cursor.tokens.length || block == 0 || kindBefore(cursor, block) != TokenKind.rightParen) return false;
  const subjectOpen = cursor.enclosing[block - 1];
  if (subjectOpen >= block || kindBefore(cursor, subjectOpen) != TokenKind.matchKeyword) return false;
  let subject = subjectOpen + 1;
  if (cursor.tokens[subject].kind == TokenKind.inKeyword || cursor.tokens[subject].kind == TokenKind.inoutKeyword
    || cursor.tokens[subject].text == "move") subject = subject + 1;
  const above = cursor.text.copyBytes(0, cursor.starts[subjectOpen - 1]);
  const value = textOf(cursor, subject, block - 1);
  const below = cursor.text.copyBytes(cursor.end, cursor.text.byteLength);
  const marker = markerName();
  const probe = probeText(project, moduleIndex, `${above}${value}.${marker};${below}`);
  const payload = payloadOf(project, moduleIndex, probe.receiverType, typeName);
  if (payload.byteLength > 0) offerFields(project, moduleIndex, payload, written, false, inout matches);
  return matches.items.length > 0;
}

// `const { | } = value` and `for (const { | } of values)`.
function offerPatternFields(in project: NativeProject, moduleIndex: usize, in cursor: Cursor, open: usize, inout matches: Matches): void {
  if (!namesEntry(cursor)) return;
  let close = cursor.at + 1;
  while (close < cursor.tokens.length && !(cursor.enclosing[close] == open && cursor.tokens[close].kind == TokenKind.rightBrace)) {
    close = close + 1;
  }
  if (close + 2 >= cursor.tokens.length) return;
  const written = writtenNames(cursor, open);
  const after = cursor.tokens[close + 1].kind;
  const loops = after == TokenKind.identifier && cursor.tokens[close + 1].text == "of";
  let typeName = "";
  if (loops) {
    const loopOpen = cursor.enclosing[open];
    if (loopOpen >= cursor.tokens.length) return;
    let end = close + 2;
    while (end < cursor.tokens.length && !(cursor.tokens[end].kind == TokenKind.rightParen && cursor.enclosing[end] == loopOpen)) {
      end = end + 1;
    }
    const values = textOf(cursor, close + 2, end);
    const above = cursor.text.copyBytes(0, cursor.starts[loopOpen]);
    const below = end + 1 < cursor.starts.length ? cursor.text.copyBytes(cursor.starts[end + 1], cursor.text.byteLength) : "";
    const marker = markerName();
    const probe = probeText(project, moduleIndex, `${above}(const zEntry of ${values}) { zEntry.${marker}; }\n${below}`);
    typeName = copy probe.receiverType;
    match (genericTypeShape(typeName)) {
      some(shape) => if (shape.base == "Map.Entry" && shape.arguments.length == 2) {
        offerEntryFields(shape.arguments, inout matches);
        return;
      }
      none => {}
    }
  } else if (after == TokenKind.equal || after == TokenKind.colon) {
    let first = close + 2;
    while (first < cursor.tokens.length && after == TokenKind.colon && cursor.tokens[first - 1].kind != TokenKind.equal) {
      first = first + 1;
    }
    let end = first;
    while (end < cursor.tokens.length && cursor.tokens[end].kind != TokenKind.semicolon) { end = end + 1; }
    if (first < end && (cursor.tokens[first].text == "copy" || cursor.tokens[first].text == "move")) first = first + 1;
    const value = textOf(cursor, first, end);
    if (value.byteLength == 0) return;
    typeName = typeOfText(project, moduleIndex, cursor, value);
  }
  if (typeName.byteLength > 0) offerFields(project, moduleIndex, typeName, written, false, inout matches);
}

// The label of an Objective-C method's argument after its first.
function offerLabels(in project: NativeProject, moduleIndex: usize, in cursor: Cursor, inout matches: Matches): boolean {
  const open = cursor.enclosing[cursor.at];
  if (open >= cursor.tokens.length || open < 2 || cursor.tokens[open].kind != TokenKind.leftParen) return false;
  if (kindBefore(cursor, cursor.at) != TokenKind.comma || kindBefore(cursor, open - 1) != TokenKind.dot) return false;
  let argument: usize = 0;
  let index = open + 1;
  while (index < cursor.at) {
    if (cursor.enclosing[index] == open && cursor.tokens[index].kind == TokenKind.comma) argument = argument + 1;
    index = index + 1;
  }
  const graph = view project.graph;
  const methodName = view cursor.tokens[open - 1].text;
  let seen = Set<String>();
  for (const symbol of graph.modules[moduleIndex].symbols) {
    match (in symbol.typeSignature) {
      some(type) => for (const method of type.methods) {
        if (method.name != methodName || method.objectiveCSelector.byteLength == 0) continue;
        const labels = labelsOf(method.objectiveCSelector);
        if (labels.length <= argument || labels[argument].byteLength == 0 || seen.has(labels[argument])) continue;
        if (!wanted(matches, labels[argument]) || argument >= method.signature.parameterTypes.length) continue;
        seen.add(copy labels[argument]);
        const label = `${labels[argument]}:`;
        const detail = sourceTypeDisplayName(graph.modules, moduleIndex, method.signature.parameterTypes[argument]);
        const insert = `${label} `;
        const sort = `0-${label}`;
        offer(inout matches, label, FIELD, detail, insert, sort);
      }
      none => {}
    }
  }
  return matches.items.length > 0;
}

// `@`, `@thread(`, `@abi(`, `@raw(`, and `@if(`. A `.zd` contract has only
// `@thread(main)`.
export function offerAttributes(in cursor: Cursor, contract: boolean, inout matches: Matches): boolean {
  if (kindBefore(cursor, cursor.at) == TokenKind.at) {
    offer(inout matches, "thread", KEYWORD, "the thread a declaration runs on: main or any", "", "0-thread");
    if (contract) return true;
    offer(inout matches, "abi", KEYWORD, "the C symbol and layout of an exported declaration", "", "0-abi");
    offer(inout matches, "raw", KEYWORD, "a body written in C, C++, or Objective-C", "", "0-raw");
    offer(inout matches, "if", KEYWORD, "keeps a declaration only where a condition on the target holds", "", "0-if");
    return true;
  }
  let open = cursor.enclosing[cursor.at];
  while (open < cursor.tokens.length && !(open > 1 && cursor.tokens[open - 2].kind == TokenKind.at)) {
    open = cursor.enclosing[open];
  }
  if (open >= cursor.tokens.length || cursor.tokens[open].kind != TokenKind.leftParen) return false;
  const name = view cursor.tokens[open - 1].text;
  const before = kindBefore(cursor, cursor.at);
  if (contract && name != "thread") return true;
  if (name == "thread" && before == TokenKind.leftParen) {
    offer(inout matches, "main", PROPERTY, "@thread(main)  // only on the main thread; others await it", "", "0-main");
    if (!contract) offer(inout matches, "any", PROPERTY, "@thread(any)  // on any thread", "", "0-any");
  } else if (name == "abi" && before == TokenKind.leftParen) {
    offer(inout matches, "c", KEYWORD, "@abi(c)  // `name:` sets the C name", "", "0-c");
  } else if (name == "abi" && before == TokenKind.comma) {
    offer(inout matches, "name", PROPERTY, "name: \"symbol\"  // the C name", "name: ", "0-name");
  } else if (name == "raw" && before == TokenKind.leftParen) {
    offer(inout matches, "c", KEYWORD, "@raw(c)  // the body is C", "", "0-c");
    offer(inout matches, "cpp", KEYWORD, "@raw(cpp)  // the body is C++", "", "0-cpp");
    offer(inout matches, "objc", KEYWORD, "@raw(objc)  // the body is Objective-C", "", "0-objc");
  } else if (name == "if" && before == TokenKind.dot) {
    offerTargetFacts(inout matches);
  } else if (name == "if") {
    offer(inout matches, "target", MODULE, "target.macos, linux, windows, arm64, x64", "", "0-target");
    offer(inout matches, "true", KEYWORD, "always kept", "", "0-true");
    offer(inout matches, "false", KEYWORD, "never kept", "", "0-false");
  }
  return true;
}

// The class whose body the marker stands in, between its members.
function classAround(in module: Program, in cursor: Cursor): Option<AggregateDeclaration> {
  const before = kindBefore(cursor, cursor.at);
  if (before != TokenKind.leftBrace && before != TokenKind.rightBrace && before != TokenKind.semicolon) {
    return Option<AggregateDeclaration>.none;
  }
  const open = cursor.enclosing[cursor.at];
  if (open >= cursor.tokens.length) return Option<AggregateDeclaration>.none;
  let index = open;
  while (index > 0) {
    index = index - 1;
    const kind = cursor.tokens[index].kind;
    if (kind == TokenKind.semicolon || closes(kind) || opens(kind)) return Option<AggregateDeclaration>.none;
    if (kind == TokenKind.classKeyword) {
      for (const aggregate of module.aggregates) {
        if (aggregate.name == cursor.tokens[index + 1].text) return Option.some(copy aggregate);
      }
      return Option<AggregateDeclaration>.none;
    }
  }
  return Option<AggregateDeclaration>.none;
}

// `tableView:heightOfRow:` reads better in Z as `heightOfRow`.
function protocolMethodName(in method: ModuleMethodSignature): String {
  const labels = labelsOf(method.objectiveCSelector);
  if (labels.length < 2) return copy method.name;
  const sender = view labels[0];
  if (sender != "tableView" && sender != "outlineView" && sender != "collectionView" && sender != "control"
    && sender != "webView") return copy method.name;
  return copy labels[1];
}

// The methods of the Objective-C protocols a class implements that it does not
// have yet, each with its selector and an empty body.
function offerProtocolMethods(in project: NativeProject, moduleIndex: usize, in cursor: Cursor, inout matches: Matches): boolean {
  const graph = view project.graph;
  const text = `${cursor.text.copyBytes(0, cursor.start)}${cursor.text.copyBytes(cursor.end, cursor.text.byteLength)}`;
  const module = editedModule(project, moduleIndex, text);
  const owner = match (classAround(module.program, cursor)) {
    some(found) => found;
    none => return false;
  };
  let written = Set<String>();
  for (const method of owner.methods) {
    if (method.objectiveCSelector.byteLength > 0) written.add(copy method.objectiveCSelector);
  }
  let indent = cursor.start;
  while (indent > 0 && isSpaceByte(cursor.text.byteAt(indent - 1)) && cursor.text.byteAt(indent - 1) != 10) { indent = indent - 1; }
  const margin = cursor.text.copyBytes(indent, cursor.start);
  for (const implemented of owner.implementedTraits) {
    const chain = protocolChain(graph, moduleIndex, implemented.name);
    for (const adopted of chain) {
      match (typeAt(graph, adopted)) {
        some(type) => for (const method of type.methods) {
          if (method.staticMethod || written.has(method.objectiveCSelector)) continue;
          written.add(copy method.objectiveCSelector);
          offerProtocolMethod(graph, moduleIndex, method, margin, inout matches);
        }
        none => {}
      }
    }
  }
  return matches.items.length > 0;
}

// The Objective-C protocol `name` and those it adopts, or none for a Z trait.
function protocolChain(in graph: ModuleGraph, moduleIndex: usize, in name: String): Array<ModuleSymbolLocation> {
  match (memberTypeSymbolLocation(graph.modules, moduleIndex, name)) {
    some(location) => match (typeAt(graph, location)) {
      some(type) => if (type.foreignKind == "objcProtocol") return objcProtocolChain(graph.modules, location);
      none => {}
    }
    none => {}
  }
  return Array<ModuleSymbolLocation>();
}

function offerProtocolMethod(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in method: ModuleMethodSignature,
  in margin: String,
  inout matches: Matches
): void {
  const name = protocolMethodName(method);
  if (!wanted(matches, name)) return;
  const need = method.objectiveCRequired ? "required" : "optional";
  const result = sourceTypeDisplayName(graph.modules, moduleIndex, method.signature.returnType);
  const parameters = protocolParameters(graph, moduleIndex, method);
  const rank = method.objectiveCRequired ? "0" : "1";
  const body = result == "void" ? "" : `\n${margin}  \${1:// TODO: return ${result}}`;
  matches.items.push(CompletionItem({
    label: copy name,
    kind: METHOD,
    detail: `${need} ${method.objectiveCSelector} — (${parameters}): ${result}`,
    insertText: `function ${name}(${parameters}): ${result} as "${method.objectiveCSelector}" {${body}\n${margin}}`,
    sortText: `${rank}-${name}`,
    snippet: true,
  }));
}

function protocolParameters(in graph: ModuleGraph, moduleIndex: usize, in method: ModuleMethodSignature): String {
  let output = TextBuffer();
  let index: usize = 0;
  while (index < method.signature.parameterTypes.length) {
    if (index > 0) output.append(", ");
    if (index < method.signature.parameterModes.length && isParameterMode(method.signature.parameterModes[index])) {
      output.append(method.signature.parameterModes[index]);
      output.append(" ");
    }
    const place = index + 1;
    let name = `argument${place}`;
    if (index < method.signature.parameterNames.length && method.signature.parameterNames[index].byteLength > 0) {
      name = copy method.signature.parameterNames[index];
    }
    output.append(name);
    output.append(": ");
    output.append(sourceTypeDisplayName(graph.modules, moduleIndex, method.signature.parameterTypes[index]));
    index = index + 1;
  }
  return output.finish();
}

// `objc.selector(Type.|)`: the methods Objective-C can call.
function offerSelectorMethods(in project: NativeProject, moduleIndex: usize, in cursor: Cursor, inout matches: Matches): boolean {
  const open = cursor.enclosing[cursor.at];
  if (open >= cursor.tokens.length || open < 3 || cursor.tokens[open - 1].text != "selector") return false;
  if (kindBefore(cursor, open - 1) != TokenKind.dot) return false;
  const header = standardHeaderOf(project.modules[moduleIndex].program, cursor.tokens[open - 3].text);
  if (header != "std/objc") return false;
  const spelled = receiverText(cursor);
  for (const aggregate of project.modules[moduleIndex].program.aggregates) {
    if (aggregate.name != spelled) continue;
    for (const method of aggregate.methods) {
      if (method.staticMethod || method.objectiveCSelector.byteLength == 0) continue;
      const detail = `${method.name}  // ${method.objectiveCSelector}`;
      offerNamed(inout matches, method.name, METHOD, detail);
    }
  }
  return true;
}

// The items for the word at byte `at` of a module's text, which may be newer
// than the project's last check.
export function sourceCompletions(
  in cache: SourceCache,
  in project: NativeProject,
  moduleIndex: usize,
  in text: String,
  at: usize
): Array<CompletionItem> {
  const cursor = match (cursorAt(text, at)) {
    some(found) => found;
    none => return Array<CompletionItem>();
  };
  let matches = Matches({ prefix: copy cursor.prefix });
  if (offerAttributes(cursor, false, inout matches)) return copy matches.items;
  if (kindBefore(cursor, cursor.at) == TokenKind.dot) {
    if (!offerSelectorMethods(project, moduleIndex, cursor, inout matches)) {
      offerMembers(cache, project, moduleIndex, cursor, inout matches);
    }
    withoutRepeats(inout matches);
    return copy matches.items;
  }
  const open = cursor.enclosing[cursor.at];
  if (open < cursor.tokens.length && cursor.tokens[open].kind == TokenKind.leftBrace) {
    const before = kindBefore(cursor, open);
    if (before == TokenKind.importKeyword) {
      offerImports(cache, project, moduleIndex, cursor, open, inout matches);
      return copy matches.items;
    }
    if (before == TokenKind.constKeyword || before == TokenKind.letKeyword) {
      offerPatternFields(project, moduleIndex, cursor, open, inout matches);
      return copy matches.items;
    }
    if (offerLiteralFields(project, moduleIndex, cursor, open, inout matches)) return copy matches.items;
    if (offerProtocolMethods(project, moduleIndex, cursor, inout matches)) return copy matches.items;
  }
  if (offerLabels(project, moduleIndex, cursor, inout matches)) return copy matches.items;
  offerNames(cache, project, moduleIndex, cursor, inout matches);
  return copy matches.items;
}

// What a module no check has read yet still offers.
export function textCompletions(in text: String, at: usize): Array<CompletionItem> {
  const cursor = match (cursorAt(text, at)) {
    some(found) => found;
    none => return Array<CompletionItem>();
  };
  let matches = Matches({ prefix: copy cursor.prefix });
  if (offerAttributes(cursor, false, inout matches)) return copy matches.items;
  if (kindBefore(cursor, cursor.at) != TokenKind.dot) offerKeywords(inout matches);
  return copy matches.items;
}
