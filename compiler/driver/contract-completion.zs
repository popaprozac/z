// What an editor offers in a `.zd` contract: the header's own names where one
// goes, and the facts each block takes everywhere else.

import { Set } from "std/collections";
import { TokenKind } from "../frontend/lexer.zs";
import { RawForeignModuleDeclarations } from "../frontend/foreign-declaration-protocol.zs";
import {
  CLASS, CONSTANT, CompletionItem, Cursor, FIELD, FUNCTION, KEYWORD, Matches, STRUCT, VARIABLE, cursorAt, kindBefore,
  offer, offerAttributes,
} from "./completion.zs";
import { CachedHeader } from "./foreign-project.zs";

function textBefore(in cursor: Cursor, index: usize, back: usize): String {
  return index >= back ? copy cursor.tokens[index - back].text : "";
}

// The first token of the dotted name the marker ends: `zcpp.|` starts at
// `zcpp`.
function nameStart(in cursor: Cursor): usize {
  let index = cursor.at;
  while (index > 1 && cursor.tokens[index - 1].kind == TokenKind.dot) { index = index - 2; }
  return index;
}

// The dotted name starting at token `index`.
function dottedName(in cursor: Cursor, index: usize): String {
  let name = copy cursor.tokens[index].text;
  let next = index + 1;
  while (next + 1 < cursor.tokens.length && cursor.tokens[next].kind == TokenKind.dot) {
    name = `${name}.${cursor.tokens[next + 1].text}`;
    next = next + 2;
  }
  return name;
}

// The token after the last `export <kind>` before the marker, or 0.
function exportedName(in cursor: Cursor, in kind: String): usize {
  let index = cursor.at;
  while (index > 1) {
    index = index - 1;
    if (cursor.tokens[index - 1].kind != TokenKind.exportKeyword) continue;
    return cursor.tokens[index].text == kind && index + 1 < cursor.at ? index + 1 : 0;
  }
  return 0;
}

function declaredNames(in cursor: Cursor, in kind: String): Set<String> {
  let names = Set<String>();
  let index: usize = 1;
  while (index + 1 < cursor.tokens.length) {
    if (cursor.tokens[index].text == kind && cursor.tokens[index - 1].kind == TokenKind.exportKeyword) {
      const name = dottedName(cursor, index + 1);
      names.add(copy name);
    }
    index = index + 1;
  }
  return names;
}

// What the block around the marker is about: the word it opens after.
function blockWord(in cursor: Cursor): String {
  const open = cursor.enclosing[cursor.at];
  if (open >= cursor.tokens.length || cursor.tokens[open].kind != TokenKind.leftBrace) return "";
  let index = open;
  while (index > 0) {
    index = index - 1;
    const kind = cursor.tokens[index].kind;
    const text = view cursor.tokens[index].text;
    if (kind == TokenKind.semicolon || kind == TokenKind.leftBrace || kind == TokenKind.rightBrace) return "";
    if (text == "module" || text == "type" || text == "function" || text == "callback" || text == "async"
      || text == "thread" || text == "discriminant" || text == "variant" || text == "project" || text == "throws") {
      return copy text;
    }
    // A parameter's own block.
    if (kind == TokenKind.comma || kind == TokenKind.leftParen) return "parameter";
    if (kind == TokenKind.rightParen) index = cursor.enclosing[index];
  }
  return "";
}

function offerFacts(in cursor: Cursor, inout matches: Matches): void {
  const block = blockWord(cursor);
  let words = Array<String>();
  if (block == "module") words = Array<String>("export", "lifetime");
  else if (block == "type") {
    words = Array<String>("copy", "move", "deinit", "share", "sink", "thread", "project", "discriminant");
  } else if (block == "function") words = Array<String>("owned", "borrowed", "deinit", "invalidates", "callback", "async");
  else if (block == "throws") words = Array<String>("success", "invalidates");
  else if (block == "callback") words = Array<String>("target", "type", "context", "deinit", "thread", "invoked");
  else if (block == "async") words = Array<String>("return", "throw");
  else if (block == "thread") words = Array<String>("transfer", "share", "deinit");
  else if (block == "discriminant") words = Array<String>("variant", "fallback");
  else if (block == "variant") words = Array<String>("member", "when");
  else if (block == "project") words = Array<String>("borrowed");
  else if (block == "parameter") words = Array<String>("fixed", "deinit");
  else {
    const open = cursor.enclosing[cursor.at];
    const before = textBefore(cursor, cursor.at, 1);
    if (cursor.at == 0) words = Array<String>("declare");
    else if (before == ":" || before == "=>") words = Array<String>("_", "void", "null", "cstring", "view");
    else if (before == "|") words = Array<String>("null");
    else if (before == "export") words = Array<String>("function", "type");
    else if (before == "declare") words = Array<String>("module");
    else if (before == "void") words = Array<String>("throws");
    else if (open < cursor.tokens.length && cursor.tokens[open].kind == TokenKind.leftParen) {
      words = Array<String>("in", "inout", "out", "move");
    }
  }
  for (const word of words) {
    const sort = `1-${word}`;
    const detail = factDetail(word);
    offer(inout matches, word, KEYWORD, detail, "", sort);
  }
}

function factDetail(in word: String): String {
  if (word == "_") return "the type the header declares";
  if (word == "owned") return "the caller owns the result";
  if (word == "borrowed") return "the library keeps the result; `from` names what it lives as long as";
  if (word == "invalidates") return "ends the views of a parameter or lifetime";
  if (word == "fixed") return "a constant the compiler passes";
  if (word == "success") return "a status that is not an error";
  if (word == "callback") return "how a function parameter is called";
  if (word == "async") return "awaited through its completion callback";
  if (word == "transfer") return "a value may move to another thread";
  if (word == "invoked") return "once or repeatedly";
  if (word == "context") return "the parameter passed back to the callback";
  if (word == "share") return "threads may share it, or the function that takes a reference";
  if (word == "sink") return "the function that takes a floating reference";
  if (word == "deinit") return "the function that releases it";
  return "contract keyword";
}

// Offers `name`, a header's dotted one, after the part `path` already has.
function offerName(in path: String, in name: String, kind: usize, in detail: String, inout matches: Matches): void {
  if (name.byteLength <= path.byteLength || !name.startsWith(path)) return;
  const label = name.copyBytes(path.byteLength, name.byteLength);
  const sort = `0-${label}`;
  offer(inout matches, label, kind, detail, "", sort);
}

function offerConstants(in header: RawForeignModuleDeclarations, inout matches: Matches): void {
  for (const constant of header.constants) {
    const detail = `${constant.name}: ${constant.typeName}`;
    offerName("", constant.name, CONSTANT, detail, inout matches);
  }
}

function functionDetail(in header: RawForeignModuleDeclarations, overload: usize): String {
  const declared = view header.overloads[overload];
  let parameters = "";
  let index: usize = 0;
  while (index < declared.parameterCount) {
    const parameter = view header.parameters[declared.parameterStart + index];
    if (index > 0) parameters = `${parameters}, `;
    match (in parameter.name) {
      some(name) => parameters = `${parameters}${name}: ${parameter.nativeType}`;
      none => parameters = `${parameters}${parameter.nativeType}`;
    }
    index = index + 1;
  }
  return `${declared.returnNativeType} ${declared.name}(${parameters})`;
}

// The header's functions; `releases` keeps those that take one argument.
function offerFunctions(
  in header: RawForeignModuleDeclarations,
  in path: String,
  in skipped: Set<String>,
  releases: boolean,
  inout matches: Matches
): void {
  for (const declaration of header.functions) {
    if (declaration.overloadCount == 0 || skipped.has(declaration.qualifiedName)) continue;
    if (releases && header.overloads[declaration.overloadStart].parameterCount != 1) continue;
    const detail = functionDetail(header, declaration.overloadStart);
    offerName(path, declaration.qualifiedName, FUNCTION, detail, inout matches);
  }
  if (releases) return;
  for (const owner of header.objectiveCInterfaces) {
    let index: usize = 0;
    while (index < owner.methodCount) {
      const method = view header.objectiveCMethods[owner.methodStart + index];
      index = index + 1;
      if (method.instance) continue;
      const name = `${owner.exportName}.${method.baseName}`;
      if (skipped.has(name)) continue;
      const detail = `+[${owner.className} ${method.selector}]`;
      offerName(path, name, FUNCTION, detail, inout matches);
    }
  }
}

function offerTypes(in header: RawForeignModuleDeclarations, in path: String, in skipped: Set<String>, inout matches: Matches): void {
  for (const type of header.types) {
    // A contract says how a record or a C++ value is held; a scalar just copies.
    if ((type.kind != "record" && type.kind != "value") || skipped.has(type.qualifiedName)) continue;
    offerName(path, type.qualifiedName, STRUCT, type.nativeName, inout matches);
  }
  for (const type of header.objectiveCInterfaces) {
    if (skipped.has(type.exportName)) continue;
    const detail = `Objective-C class ${type.className}`;
    offerName(path, type.exportName, CLASS, detail, inout matches);
  }
}

// The `(` of the function whose contract the marker is in, or the token count.
function parametersOpen(in cursor: Cursor): usize {
  let index = exportedName(cursor, "function");
  if (index == 0) return cursor.tokens.length;
  while (index < cursor.at && cursor.tokens[index].kind != TokenKind.leftParen) { index = index + 1; }
  return index < cursor.at ? index : cursor.tokens.length;
}

// The parameters the contract gives its function and, with `lifetimes`, the
// lifetimes it names.
function offerParameters(in cursor: Cursor, lifetimes: boolean, inout matches: Matches): void {
  const open = parametersOpen(cursor);
  let index = open;
  while (index + 1 < cursor.at) {
    index = index + 1;
    if (cursor.enclosing[index] != open || cursor.tokens[index].kind != TokenKind.colon) continue;
    offerName("", cursor.tokens[index - 1].text, VARIABLE, "a parameter of this function", inout matches);
  }
  if (!lifetimes) return;
  index = 1;
  while (index < cursor.tokens.length) {
    if (cursor.tokens[index - 1].text == "lifetime" && index != cursor.at) {
      offerName("", cursor.tokens[index].text, VARIABLE, "a lifetime this contract names", inout matches);
    }
    index = index + 1;
  }
}

// The names the header gives the parameters of the function being declared.
function offerHeaderParameters(in header: RawForeignModuleDeclarations, in cursor: Cursor, inout matches: Matches): void {
  const owner = dottedName(cursor, exportedName(cursor, "function"));
  for (const declaration of header.functions) {
    if (declaration.qualifiedName != owner || declaration.overloadCount == 0) continue;
    const overload = view header.overloads[declaration.overloadStart];
    let index: usize = 0;
    while (index < overload.parameterCount) {
      const parameter = view header.parameters[overload.parameterStart + index];
      match (in parameter.name) {
        some(name) => {
          const detail = `${name}: ${parameter.nativeType}`;
          offerName("", name, VARIABLE, detail, inout matches);
        }
        none => {}
      }
      index = index + 1;
    }
  }
}

// The names `async completion(value, error) { | }` gives the callback's
// arguments.
function offerAsyncNames(in cursor: Cursor, inout matches: Matches): void {
  const block = cursor.enclosing[cursor.at];
  if (kindBefore(cursor, block) != TokenKind.rightParen) return;
  let index = cursor.enclosing[block - 1] + 1;
  while (index < block - 1) {
    if (cursor.tokens[index].kind != TokenKind.comma) {
      const name = view cursor.tokens[index].text;
      const sort = `0-${name}`;
      offer(inout matches, name, VARIABLE, "an argument of the completion callback", "", sort);
    }
    index = index + 1;
  }
}

function offerFieldsOf(in header: RawForeignModuleDeclarations, in cursor: Cursor, inout matches: Matches): void {
  const at = exportedName(cursor, "type");
  if (at == 0) return;
  const owner = dottedName(cursor, at);
  for (const type of header.types) {
    if (type.qualifiedName != owner) continue;
    let index: usize = 0;
    while (index < type.fieldCount) {
      const field = view header.fields[type.fieldStart + index];
      const detail = `${field.name}: ${field.typeName}`;
      offerName("", field.name, FIELD, detail, inout matches);
      index = index + 1;
    }
  }
}

// The header an open contract describes, from its `declare module "header"`.
export function contractSpecifier(in text: String, at: usize): String {
  const cursor = match (cursorAt(text, at)) {
    some(found) => found;
    none => return "";
  };
  let index: usize = 1;
  while (index < cursor.tokens.length) {
    if (cursor.tokens[index - 1].text == "module" && cursor.tokens[index].kind == TokenKind.string) {
      return copy cursor.tokens[index].text;
    }
    index = index + 1;
  }
  return "";
}

// The items for the word at byte `at` of a contract. Without its header only
// the facts are known.
export function contractCompletions(
  in header: Option<CachedHeader>,
  in text: String,
  at: usize
): Array<CompletionItem> {
  const cursor = match (cursorAt(text, at)) {
    some(found) => found;
    none => return Array<CompletionItem>();
  };
  let matches = Matches({ prefix: copy cursor.prefix });
  if (offerAttributes(cursor, true, inout matches)) return copy matches.items;
  const start = nameStart(cursor);
  const before = textBefore(cursor, start, 1);
  if (before == "invoked") {
    offer(inout matches, "once", KEYWORD, "called exactly once", "", "0-once");
    offer(inout matches, "repeatedly", KEYWORD, "called any number of times", "", "0-repeatedly");
    return copy matches.items;
  }
  if (before == "thread") {
    offer(inout matches, "caller", KEYWORD, "called on the thread that made the call", "", "0-caller");
    offer(inout matches, "any", KEYWORD, "may be called on any thread", "", "0-any");
    return copy matches.items;
  }
  const block = blockWord(cursor);
  if (before == "borrowed") {
    offer(inout matches, "from", KEYWORD, "names what the result lives as long as", "", "0-from");
    return copy matches.items;
  }
  if (before == "from" || before == "invalidates") {
    offerParameters(cursor, true, inout matches);
    return copy matches.items;
  }
  if (block == "async" && (before == "return" || before == "throw")) {
    offerAsyncNames(cursor, inout matches);
    return copy matches.items;
  }
  if (before == "callback" || before == "async" || before == "context" || before == "target"
    || (before == "deinit" && block == "callback")) {
    offerParameters(cursor, false, inout matches);
    return copy matches.items;
  }
  match (in header) {
    some(kept) => {
      const path = start < cursor.at ? text.copyBytes(cursor.starts[start], cursor.start) : "";
      if (offerHeaderNames(kept.declarations, cursor, before, block, path, inout matches)) return copy matches.items;
    }
    none => {}
  }
  offerFacts(cursor, inout matches);
  return copy matches.items;
}

// The header's names after the word `before`; false where a fact goes instead.
function offerHeaderNames(
  in header: RawForeignModuleDeclarations,
  in cursor: Cursor,
  in before: String,
  in block: String,
  in path: String,
  inout matches: Matches
): boolean {
  const exported = textBefore(cursor, nameStart(cursor), 2) == "export";
  if (exported && before == "function") {
    const declared = declaredNames(cursor, "function");
    offerFunctions(header, path, declared, false, inout matches);
    return true;
  }
  if (exported && before == "type") {
    const declared = declaredNames(cursor, "type");
    offerTypes(header, path, declared, inout matches);
    return true;
  }
  const none = Set<String>();
  if (before == "deinit" || before == "share" || before == "sink") {
    offerFunctions(header, path, none, true, inout matches);
    return true;
  }
  if (before == "success" || before == "when" || before == "fixed") {
    offerConstants(header, inout matches);
    return true;
  }
  if ((block == "type" && (before == "project" || before == "discriminant")) || before == "member") {
    offerFieldsOf(header, cursor, inout matches);
    return true;
  }
  const open = cursor.enclosing[cursor.at];
  if (open >= cursor.tokens.length || cursor.tokens[open].kind != TokenKind.leftParen) return false;
  if (open != parametersOpen(cursor)) {
    // A callback's `type (in sender: NSButton)`.
    if (before == ":") offerTypes(header, path, none, inout matches);
    return before == ":";
  }
  if (before == ":") return false;
  offerHeaderParameters(header, cursor, inout matches);
  if (before == "(" || before == ",") offerFacts(cursor, inout matches);
  return true;
}
