// What an editor offers in a `.zd` contract: the header's own names where one
// goes, and the facts each block takes everywhere else. Hover and
// go-to-definition ask it what a word that is there already means.

import { Set } from "std/collections";
import { TokenKind } from "../frontend/lexer.zs";
import { RawForeignModuleDeclarations } from "../frontend/foreign-declaration-protocol.zs";
import {
  CLASS, CONSTANT, CompletionItem, Cursor, FIELD, FUNCTION, KEYWORD, Matches, STRUCT, VARIABLE, cursorAt, kindBefore,
  offer, offerAttributes,
} from "./completion.zs";
import { isParameterMode, trimmedText } from "./declaration-text.zs";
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

// Whether `open` is the block of an `export type Child extends Parent`.
function childTypeBlock(in cursor: Cursor, open: usize): boolean {
  let index = open;
  while (index > 0 && index < cursor.tokens.length) {
    index = index - 1;
    if (cursor.tokens[index].kind == TokenKind.exportKeyword) return false;
    if (cursor.tokens[index].text == "extends") return true;
  }
  return false;
}

// Whether the marker is in the test after such a block's `when`.
function inTypeTest(in cursor: Cursor): boolean {
  let index = cursor.at;
  while (index > 0) {
    index = index - 1;
    const kind = cursor.tokens[index].kind;
    if (kind == TokenKind.semicolon || kind == TokenKind.leftBrace || kind == TokenKind.rightBrace) return false;
    if (cursor.tokens[index].text == "when") return childTypeBlock(cursor, cursor.enclosing[index]);
  }
  return false;
}

// What the block around the marker is about: the word it opens after.
function blockWord(in cursor: Cursor): String {
  return blockWordAt(cursor, cursor.enclosing[cursor.at]);
}

// Whether the marker is in a function's `project` block, which describes a
// byte buffer; a type's describes a field.
function inByteBuffer(in cursor: Cursor): boolean {
  if (blockWord(cursor) != "project") return false;
  const outer = blockWordAt(cursor, cursor.enclosing[cursor.enclosing[cursor.at]]);
  return outer == "function" || outer == "throws";
}

function blockWordAt(in cursor: Cursor, open: usize): String {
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
  if (textBefore(cursor, cursor.at, 2) == "type" && textBefore(cursor, cursor.at, 3) == "export") {
    words = Array<String>("extends");
  } else if (block == "module") words = Array<String>("export", "lifetime");
  else if (block == "type" && childTypeBlock(cursor, cursor.enclosing[cursor.at])) words = Array<String>("when");
  else if (block == "type") {
    words = Array<String>("copy", "move", "deinit", "share", "claim", "thread", "project", "discriminant", "size", "zero");
  } else if (block == "function") words = Array<String>("owned", "borrowed", "unclaimed", "deinit", "project", "invalidates", "callback", "async");
  else if (block == "throws") words = Array<String>("success", "project", "invalidates", "callback");
  else if (block == "callback") words = Array<String>("target", "type", "context", "deinit", "thread", "invoked");
  else if (block == "async") words = Array<String>("return", "throw");
  else if (block == "thread") words = Array<String>("transfer", "share", "deinit");
  else if (block == "discriminant") words = Array<String>("variant", "fallback");
  else if (block == "variant") words = Array<String>("member", "when");
  else if (inByteBuffer(cursor)) words = Array<String>("data", "length");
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
    const detail = block == "thread" && word == "deinit" ? "another thread may release it" : factDetail(word);
    offer(inout matches, word, KEYWORD, detail, "", sort);
  }
}

function factDetail(in word: String): String {
  if (word == "_") return "the type the header declares";
  if (word == "owned") return "the caller owns the result";
  if (word == "borrowed") return "the library keeps the result; `from` names what it lives as long as";
  if (word == "unclaimed") return "a new object no one owns yet, such as GTK's floating ones; Z claims it";
  if (word == "invalidates") return "ends the views of a parameter or lifetime";
  if (word == "fixed") return "a constant the compiler passes";
  if (word == "project") return "one value for what C keeps in several places";
  if (word == "data") return "the parameter that points to the bytes";
  if (word == "length") return "the parameter that counts them";
  if (word == "success") return "a status that is not an error";
  if (word == "callback") return "how a function parameter is called";
  if (word == "async") return "awaited through its completion callback";
  if (word == "transfer") return "a value may move to another thread";
  if (word == "invoked") return "once or repeatedly";
  if (word == "context") return "the parameter passed back to the callback";
  if (word == "share") return "threads may share it, or the function that takes a reference";
  if (word == "claim") return "the function that takes an unclaimed result";
  if (word == "deinit") return "the function that releases it";
  if (word == "size") return "the field that holds the struct's own size; Z fills it in";
  if (word == "zero") return "a program may leave fields out; they are zero";
  if (word == "extends") return "each of these is also one of the type after it";
  if (word == "when") return "how to ask an object whether it is one, or the constant that selects a variant";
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
    || (before == "deinit" && block == "callback")
    || ((before == "data" || before == "length") && inByteBuffer(cursor))) {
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
  if (before == "extends") {
    offerTypes(header, path, none, inout matches);
    return true;
  }
  if (inTypeTest(cursor)) {
    if (before != "when" && before != "==" && before != "(" && before != ",") return true;
    offer(inout matches, "this", KEYWORD, "the object that is asked", "", "0-this");
    offerFunctions(header, path, none, false, inout matches);
    offerConstants(header, inout matches);
    return true;
  }
  if (before == "deinit" || before == "share" || before == "claim") {
    offerFunctions(header, path, none, true, inout matches);
    return true;
  }
  if (before == "success" || before == "when" || before == "fixed") {
    offerConstants(header, inout matches);
    return true;
  }
  if ((block == "type" && (before == "project" || before == "discriminant" || before == "size")) || before == "member") {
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

// --- a word that is there already --------------------------------------

// What a word of a contract names.
export struct ContractWord {
  // The function it is a parameter or the result of, and which: after the last
  // parameter come the result and the error it throws.
  owner: String = "";
  part: usize = 0;
  // That parameter's name and its place in the contract.
  name: String = "";
  line: usize = 0;
  column: usize = 0;
  // In Z: `in image: ` and `_`, for a parameter.
  code: String = "";
  type: String = "";
  // In the header's language: a function's whole declaration, or a type.
  native: String = "";
  callable: boolean = false;
  note: String = "";
  // Where the header declares it; no file when it does not say.
  headerFile: String = "";
  headerLine: usize = 0;
  headerColumn: usize = 0;
}

function locate(inout word: ContractWord, in file: Option<String>, line: usize, column: usize): void {
  match (in file) {
    some(path) => {
      word.headerFile = copy path;
      word.headerLine = line;
      word.headerColumn = column;
    }
    none => {}
  }
}

// The `:` of each parameter in the list that opens at `open`.
function parameterColons(in cursor: Cursor, open: usize): Array<usize> {
  let colons = Array<usize>();
  let index = open + 1;
  while (index < cursor.tokens.length) {
    if (cursor.enclosing[index] == open && cursor.tokens[index].kind == TokenKind.colon) colons.push(index);
    index = index + 1;
  }
  return colons;
}

// The token after the type that starts at `start`.
function typeEnd(in cursor: Cursor, start: usize): usize {
  const around = cursor.enclosing[start];
  let index = start;
  while (index + 1 < cursor.tokens.length) {
    const kind = cursor.tokens[index].kind;
    if (cursor.enclosing[index] == around && (kind == TokenKind.comma || kind == TokenKind.leftBrace
      || kind == TokenKind.rightParen || kind == TokenKind.semicolon || cursor.tokens[index].text == "throws")) {
      return index;
    }
    index = index + 1;
  }
  return index;
}

// The first token of the result's type, or the token count.
function resultStart(in cursor: Cursor, open: usize): usize {
  let index = open + 1;
  while (index + 2 < cursor.tokens.length) {
    if (cursor.enclosing[index] == open && cursor.tokens[index].kind == TokenKind.rightParen) {
      return cursor.tokens[index + 1].kind == TokenKind.colon ? index + 2 : cursor.tokens.length;
    }
    index = index + 1;
  }
  return cursor.tokens.length;
}

// The source of the tokens from `first` up to `last`, with `name` where the
// marker is.
function sourceBetween(in cursor: Cursor, in name: String, first: usize, last: usize): String {
  const start = cursor.starts[first];
  const end = cursor.starts[last];
  if (cursor.at < first || cursor.at >= last) return trimmedText(cursor.text, start, end);
  const before = cursor.text.copyBytes(start, cursor.start);
  const after = cursor.text.copyBytes(cursor.end, end);
  const whole = `${before}${name}${after}`;
  return trimmedText(whole, 0, whole.byteLength);
}

// The parameter whose name or type the marker is in, or the result, of the
// function whose parameters open at `open`.
function partAt(in cursor: Cursor, open: usize): Option<usize> {
  if (open >= cursor.tokens.length) return Option<usize>.none;
  const colons = parameterColons(cursor, open);
  let part: usize = 0;
  while (part < colons.length) {
    const colon = colons[part];
    if (cursor.at + 1 == colon || (cursor.at > colon && cursor.at < typeEnd(cursor, colon + 1))) return Option.some(part);
    part = part + 1;
  }
  const result = resultStart(cursor, open);
  if (result >= cursor.tokens.length) return Option<usize>.none;
  const end = typeEnd(cursor, result);
  if (cursor.at >= result && cursor.at < end) return Option.some(part);
  if (cursor.at == end + 1 && cursor.tokens[end].text == "throws") return Option.some(part + 1);
  return Option<usize>.none;
}

function partNamed(in cursor: Cursor, open: usize, in name: String): Option<usize> {
  if (open >= cursor.tokens.length) return Option<usize>.none;
  const colons = parameterColons(cursor, open);
  let part: usize = 0;
  while (part < colons.length) {
    if (cursor.tokens[colons[part] - 1].text == name) return Option.some(part);
    part = part + 1;
  }
  return Option<usize>.none;
}

struct HeaderSignature {
  // Its declaration and its place.
  word: ContractWord;
  parameters: Array<String>;
  result: String;
}

// The header's function or Objective-C method `name`: the overload that takes
// `count` arguments, when one does.
function headerSignature(in header: RawForeignModuleDeclarations, in name: String, count: usize): Option<HeaderSignature> {
  for (const declaration of header.functions) {
    if (declaration.overloadCount == 0 || declaration.qualifiedName != name) continue;
    let chosen = declaration.overloadStart;
    let index = declaration.overloadStart + declaration.overloadCount;
    while (index > declaration.overloadStart) {
      index = index - 1;
      if (header.overloads[index].parameterCount == count) chosen = index;
    }
    const overload = view header.overloads[chosen];
    let parameters = Array<String>();
    index = 0;
    while (index < overload.parameterCount) {
      parameters.push(copy header.parameters[overload.parameterStart + index].nativeType);
      index = index + 1;
    }
    let word = ContractWord({ native: functionDetail(header, chosen), callable: true });
    locate(inout word, overload.sourceFile, overload.sourceLine, overload.sourceColumn);
    return Option.some(HeaderSignature({ word, parameters, result: copy overload.returnNativeType }));
  }
  for (const owner of header.objectiveCInterfaces) {
    if (!name.startsWith(owner.exportName)) continue;
    let index: usize = 0;
    while (index < owner.methodCount) {
      const method = view header.objectiveCMethods[owner.methodStart + index];
      index = index + 1;
      const spelled = `${owner.exportName}.${method.baseName}`;
      if (spelled != name || method.parameterCount != count) continue;
      let parameters = Array<String>();
      let parameter: usize = 0;
      while (parameter < method.parameterCount) {
        parameters.push(copy header.objectiveCParameters[method.parameterStart + parameter].nativeType);
        parameter = parameter + 1;
      }
      const receiver = method.instance ? "-" : "+";
      let word = ContractWord({ native: `${receiver}[${owner.className} ${method.selector}]`, callable: true });
      locate(inout word, method.sourceFile, method.sourceLine, method.sourceColumn);
      return Option.some(HeaderSignature({ word, parameters, result: copy method.returnNativeType }));
    }
  }
  return Option<HeaderSignature>.none;
}

function partWord(in header: Option<CachedHeader>, in cursor: Cursor, in name: String, open: usize, part: usize): ContractWord {
  const owner = dottedName(cursor, exportedName(cursor, "function"));
  const colons = parameterColons(cursor, open);
  let word = ContractWord({ owner: copy owner, part });
  let start = resultStart(cursor, open);
  if (part < colons.length) {
    const named = colons[part] - 1;
    start = colons[part] + 1;
    // At its mode, the marker has moved the name.
    if (named <= cursor.at) {
      word.name = cursor.at == named ? copy name : copy cursor.tokens[named].text;
      word.line = cursor.tokens[named].line;
      word.column = cursor.tokens[named].column;
    }
    const first = isParameterMode(cursor.tokens[named - 1].text) ? named - 1 : named;
    const spelled = sourceBetween(cursor, name, first, start);
    word.code = `${spelled} `;
  } else if (part > colons.length) start = typeEnd(cursor, start) + 1;
  word.type = sourceBetween(cursor, name, start, typeEnd(cursor, start));
  match (in header) {
    some(kept) => match (headerSignature(kept.declarations, owner, colons.length)) {
      some(signature) => {
        if (part < signature.parameters.length) word.native = copy signature.parameters[part];
        // An error is a status the header returns as the result.
        if (part >= colons.length) word.native = copy signature.result;
      }
      none => {}
    }
    none => {}
  }
  return word;
}

// The word for a name completion offers as an item of `kind`.
function headerWord(in header: RawForeignModuleDeclarations, in cursor: Cursor, in name: String, kind: usize, in detail: String): ContractWord {
  if (kind == FUNCTION) {
    // What releases a value takes only that value.
    match (headerSignature(header, name, 1)) {
      some(signature) => return copy signature.word;
      none => return ContractWord({ native: copy detail });
    }
  }
  if (kind == CLASS) {
    let word = ContractWord({ note: copy detail });
    for (const type of header.objectiveCInterfaces) {
      if (type.exportName == name) locate(inout word, type.sourceFile, type.sourceLine, type.sourceColumn);
    }
    return word;
  }
  if (kind == STRUCT) {
    let word = ContractWord({ native: detail == name ? "" : copy detail });
    for (const type of header.types) {
      if (type.qualifiedName == name) locate(inout word, type.sourceFile, type.sourceLine, type.sourceColumn);
    }
    return word;
  }
  let word = ContractWord({ code: copy detail });
  if (kind == FIELD) {
    const owner = dottedName(cursor, exportedName(cursor, "type"));
    for (const type of header.types) {
      if (type.qualifiedName != owner) continue;
      let index = type.fieldStart;
      while (index < type.fieldStart + type.fieldCount) {
        const field = view header.fields[index];
        if (field.name == name) locate(inout word, field.sourceFile, field.sourceLine, field.sourceColumn);
        index = index + 1;
      }
    }
  }
  return word;
}

// The function an `export function` names, or the class before its `.`. The
// contract may declare one more than once, which completion does not offer.
function declaredWord(in header: Option<CachedHeader>, in cursor: Cursor, in name: String): Option<ContractWord> {
  match (in header) {
    some(kept) => {
      const next = cursor.at + 1;
      if (next < cursor.tokens.length && cursor.tokens[next].kind == TokenKind.leftParen) {
        const count = parameterColons(cursor, next).length;
        return match (headerSignature(kept.declarations, name, count)) {
          some(signature) => Option.some(copy signature.word);
          none => Option<ContractWord>.none;
        };
      }
      for (const type of kept.declarations.objectiveCInterfaces) {
        if (type.exportName != name) continue;
        const detail = `Objective-C class ${type.className}`;
        return Option.some(headerWord(kept.declarations, cursor, name, CLASS, detail));
      }
    }
    none => {}
  }
  return Option<ContractWord>.none;
}

// What `name`, the word that ends at byte `at` of a contract, stands for.
export function contractWord(in header: Option<CachedHeader>, in text: String, in name: String, at: usize): Option<ContractWord> {
  const cursor = match (cursorAt(text, at)) {
    some(found) => found;
    none => return Option<ContractWord>.none;
  };
  if (name == "throws") return Option<ContractWord>.none;
  const open = parametersOpen(cursor);
  match (partAt(cursor, open)) {
    some(part) => return Option.some(partWord(header, cursor, name, open, part));
    none => {}
  }
  const start = nameStart(cursor);
  const path = start < cursor.at ? cursor.text.copyBytes(cursor.starts[start], cursor.start) : "";
  const full = `${path}${name}`;
  if (start > 0 && cursor.tokens[start - 1].text == "function") return declaredWord(header, cursor, full);
  const plain = factDetail("");
  const items = contractCompletions(header, text, at);
  for (const item of items) {
    if (item.label != name) continue;
    if (item.kind == VARIABLE) {
      match (partNamed(cursor, open, name)) {
        some(part) => return Option.some(partWord(header, cursor, name, open, part));
        none => {}
      }
    }
    if (item.detail == plain) return Option<ContractWord>.none;
    if (item.kind == CLASS || item.kind == STRUCT || item.kind == FUNCTION || item.kind == CONSTANT || item.kind == FIELD) {
      match (in header) {
        some(kept) => return Option.some(headerWord(kept.declarations, cursor, full, item.kind, item.detail));
        none => {}
      }
    }
    return Option.some(ContractWord({ code: copy name, note: copy item.detail }));
  }
  // A constant that chooses an overload stands where a type goes.
  match (in header) {
    some(kept) => {
      for (const constant of kept.declarations.constants) {
        if (constant.name != name) continue;
        const detail = `${constant.name}: ${constant.typeName}`;
        return Option.some(headerWord(kept.declarations, cursor, name, CONSTANT, detail));
      }
    }
    none => {}
  }
  return Option<ContractWord>.none;
}
