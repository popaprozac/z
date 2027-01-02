// How Objective-C spells types, as clang prints them, and what Z calls them.

import { Map } from "std/collections";
import { TextBuffer } from "std/text";
import { nativeSpellingHasWord, trimmedNativeSpelling } from "../frontend/foreign-contracts.zs";
import { CHeader, isUsableValue, onlyMoves } from "./c-header.zs";
import { bridgedName, builtinTypeName, plainSpelling, skipSpaces, withoutQualifiers, wordEnd } from "./c-spelling.zs";
import { namedPart } from "./cxx-names.zs";

export struct ObjCType {
  // How native code spells it.
  native: String;
  // The Z type, or an empty string when Z has none for it.
  name: String;
  object: boolean = false;
  // `name` is the object a method fills through this pointer.
  filled: boolean = false;
  // `native` is a C type that is this object, such as `CGColorRef`.
  bridged: boolean = false;
}

function isNullability(in word: String): boolean {
  return word == "_Nullable" || word == "_Nonnull" || word == "_Null_unspecified";
}

function isOwnership(in word: String): boolean {
  return word == "__strong" || word == "__weak" || word == "__unsafe_unretained" || word == "__autoreleasing";
}

export function statesNullability(in spelling: String): boolean {
  return nativeSpellingHasWord(spelling, "_Nullable")
    || nativeSpellingHasWord(spelling, "_Nonnull")
    || nativeSpellingHasWord(spelling, "_Null_unspecified");
}

// `text` with each `word` replaced.
function replacedWord(in text: String, in word: String, in replacement: String): String {
  if (!nativeSpellingHasWord(text, word)) return copy text;
  let output = TextBuffer();
  let index: usize = 0;
  while (index < text.byteLength) {
    const end = wordEnd(text, index);
    if (end == index) {
      output.appendBytes(text, index, index + 1);
      index = index + 1;
      continue;
    }
    const found = text.copyBytes(index, end);
    if (found == word) output.append(replacement);
    else output.append(found);
    index = end;
  }
  return output.finish();
}

// Whether a type is a selector. Clang prints some as `SEL *`.
function isSelector(in spelling: String): boolean {
  let named = false;
  let pointer = false;
  let index = skipSpaces(spelling, 0);
  while (index < spelling.byteLength) {
    const end = wordEnd(spelling, index);
    if (end == index) {
      if (!named || pointer || spelling.byteAt(index) != 42) return false;
      pointer = true;
      index = skipSpaces(spelling, index + 1);
      continue;
    }
    const word = spelling.copyBytes(index, end);
    index = skipSpaces(spelling, end);
    if (word == "const" || word == "volatile" || isOwnership(word) || isNullability(word)) continue;
    if (named || word != "SEL") return false;
    named = true;
  }
  return named;
}

// Whether a type is `id`, with or without protocols.
function isAnyObject(in spelling: String): boolean {
  let owned = false;
  let index = skipSpaces(spelling, 0);
  while (true) {
    const end = wordEnd(spelling, index);
    const word = spelling.copyBytes(index, end);
    if (word == "id") {
      if (end == spelling.byteLength) return true;
      const next = spelling.byteAt(end);
      return next == 32 || next == 60;
    }
    if (word == "__strong" && !owned) owned = true;
    else if (!isNullability(word)) return false;
    index = skipSpaces(spelling, end);
  }
}

// The first name that a `*` follows, past its type arguments: `NSArray` in
// `NSArray<NSString *> *`. Their types are erased, as at run time.
function pointedName(in spelling: String): String {
  let index: usize = 0;
  while (index < spelling.byteLength) {
    const end = wordEnd(spelling, index);
    if (end == index) {
      index = index + 1;
      continue;
    }
    let next = skipSpaces(spelling, end);
    if (next + 1 < spelling.byteLength && spelling.byteAt(next) == 60 && spelling.byteAt(next + 1) != 62) {
      let close = next + 1;
      let nested: usize = 0;
      while (close < spelling.byteLength && (nested > 0 || spelling.byteAt(close) != 62)) {
        if (spelling.byteAt(close) == 60) nested = nested + 1;
        else if (spelling.byteAt(close) == 62) nested = nested - 1;
        close = close + 1;
      }
      if (close < spelling.byteLength) next = skipSpaces(spelling, close + 1);
    }
    if (next < spelling.byteLength && spelling.byteAt(next) == 42) return spelling.copyBytes(index, end);
    index = end;
  }
  return "";
}

// How many `*` a spelling has outside its type arguments.
function pointerDepth(in spelling: String): usize {
  let depth: usize = 0;
  let nested: usize = 0;
  let index: usize = 0;
  while (index < spelling.byteLength) {
    const byte = spelling.byteAt(index);
    if (byte == 60) nested = nested + 1;
    else if (byte == 62 && nested > 0) nested = nested - 1;
    else if (byte == 42 && nested == 0) depth = depth + 1;
    index = index + 1;
  }
  return depth;
}

// An object that a method fills, as in `NSError *__autoreleasing *`. ARC
// spells it that way for every pointer to an object a method may write to. Any
// other pointer to objects, such as a C array of them, has no Z type.
function filledType(
  in header: CHeader, in spelling: String, in className: String, depth: usize, parameter: boolean
): ObjCType {
  const pointers = pointerDepth(spelling);
  if (!parameter || pointers != depth + 1 || !nativeSpellingHasWord(spelling, "__autoreleasing")) {
    return ObjCType({ native: copy spelling, name: "" });
  }
  return ObjCType({
    native: copy spelling,
    name: className.byteLength > 0 ? `${header.moduleName}.${className}` : "id",
    filled: true,
  });
}

function objectType(in header: CHeader, in className: String, nullable: boolean): ObjCType {
  const base = className.byteLength > 0 ? `${header.moduleName}.${className}` : "id";
  let name = copy base;
  if (nullable) name = `__z_objc:nullable:${base}`;
  else if (className.byteLength == 0) name = "__z_objc:nonnull:id";
  return ObjCType({
    native: className.byteLength > 0 ? `${className} *` : "id",
    name: name,
    object: true,
  });
}

function withoutNoescape(in spelling: String): String {
  if (!nativeSpellingHasWord(spelling, "noescape")) return copy spelling;
  let output = TextBuffer();
  let index: usize = 0;
  while (index < spelling.byteLength) {
    const end = wordEnd(spelling, index);
    const word = spelling.copyBytes(index, end);
    const open = skipSpaces(spelling, end);
    if (
      word == "__attribute__"
      && spelling.copyBytes(open, spelling.byteLength).startsWith("((noescape))")
    ) {
      index = open + 12;
      continue;
    }
    const next = end == index ? index + 1 : end;
    output.appendBytes(spelling, index, next);
    index = next;
  }
  const text = output.finish();
  return trimmedNativeSpelling(text, 0, text.byteLength);
}

// Where the block declarator that opens at `start` closes, as in
// `(^ _Nullable)`, or `start`.
function declaratorEnd(in spelling: String, start: usize): usize {
  let index = skipSpaces(spelling, start + 1);
  if (index == spelling.byteLength || spelling.byteAt(index) != 94) return start;
  index = skipSpaces(spelling, index + 1);
  while (index < spelling.byteLength && spelling.byteAt(index) != 41) {
    const end = wordEnd(spelling, index);
    const word = spelling.copyBytes(index, end);
    if (!isOwnership(word) && !isNullability(word)) return start;
    index = skipSpaces(spelling, end);
  }
  return index < spelling.byteLength ? index + 1 : start;
}

// `R (^)(A, B)`: the return type, then each parameter's.
function blockSpellings(in written: String): Option<Array<String>> {
  const spelling = withoutNoescape(written);
  const length = spelling.byteLength;
  if (length == 0 || spelling.byteAt(length - 1) != 41) return Option.none;
  let open: usize = 1;
  let list = length;
  while (open < length) {
    if (spelling.byteAt(open) == 40) {
      const end = declaratorEnd(spelling, open);
      if (end > open) {
        list = skipSpaces(spelling, end);
        if (list < length && spelling.byteAt(list) == 40) break;
      }
    }
    open = open + 1;
  }
  if (open == length) return Option.none;
  let spellings = Array<String>();
  spellings.push(trimmedNativeSpelling(spelling, 0, open));
  let start = list + 1;
  let depth: usize = 0;
  let index = start;
  while (index < length) {
    const byte = spelling.byteAt(index);
    const last = index + 1 == length;
    if (last || (byte == 44 && depth == 0)) {
      const parameter = trimmedNativeSpelling(spelling, start, index);
      if (parameter == "...") return Option.none;
      const value = withoutQualifiers(parameter);
      if (value.byteLength > 0 && value != "void") spellings.push(parameter);
      start = index + 1;
    } else if (byte == 40 || byte == 60) {
      depth = depth + 1;
    } else if (byte == 41 || byte == 62) {
      if (depth == 0) return Option.none;
      depth = depth - 1;
    }
    index = index + 1;
  }
  return Option.some(spellings);
}

// The Z type of a block, or an empty string when `spelling` isn't one that Z
// has a type for.
function blockName(
  in header: CHeader,
  in classes: Map<String, usize>,
  in receiver: String,
  in spelling: String
): String {
  const parts = match (blockSpellings(spelling)) {
    some(parts) => parts;
    none => { return ""; }
  };
  const returned = objcType(header, classes, receiver, parts[0], "", false);
  // shortcut: a block that takes or gives a C type that is an object has no Z
  // type; its generated entry would have to cast it.
  if (returned.name.byteLength == 0 || returned.bridged) return "";
  let output = TextBuffer();
  output.append("(");
  let index: usize = 1;
  while (index < parts.length) {
    const parameter = objcType(header, classes, receiver, parts[index], "", true);
    if (parameter.name.byteLength == 0 || parameter.filled || parameter.bridged) return "";
    if (index > 1) output.append(", ");
    output.append(`argument${index}: ${parameter.name}`);
    index = index + 1;
  }
  output.append(`) => ${returned.name}`);
  return output.finish();
}

// The first `(^ ...)` in a spelling: where it opens, what follows the `^`, and
// where it closes.
struct Declarator {
  start: usize = 0;
  inside: usize = 0;
  end: usize = 0;
}

function firstDeclarator(in spelling: String): Declarator {
  let start: usize = 0;
  while (start < spelling.byteLength) {
    const caret = skipSpaces(spelling, start + 1);
    if (spelling.byteAt(start) == 40 && caret < spelling.byteLength && spelling.byteAt(caret) == 94) {
      let end = caret + 1;
      while (end < spelling.byteLength && spelling.byteAt(end) != 40 && spelling.byteAt(end) != 41) {
        end = end + 1;
      }
      if (end < spelling.byteLength && spelling.byteAt(end) == 41) {
        return Declarator({ start: start, inside: caret + 1, end: end });
      }
    }
    start = start + 1;
  }
  return Declarator({});
}

// Clang spells an attribute macro before a block, as in
// `MACRO void (^ _Nullable)(int)`. What that resolves to is a block, without
// the block's own nullability.
function blockNative(in written: String, in block: String): String {
  const stated = firstDeclarator(written);
  const kept = firstDeclarator(block);
  if (stated.end == 0 || kept.end == 0) return copy block;
  const statedWords = written.copyBytes(stated.inside, stated.end);
  const keptWords = block.copyBytes(kept.inside, kept.end);
  if (
    !nativeSpellingHasWord(statedWords, "_Nullable")
    || nativeSpellingHasWord(keptWords, "_Nullable")
  ) return copy block;
  const rest = block.copyBytes(skipSpaces(block, kept.inside), kept.end);
  const declarator = rest.byteLength > 0 ? `(^ _Nullable ${rest})` : "(^ _Nullable)";
  return `${block.copyBytes(0, kept.start)}${declarator}${block.copyBytes(kept.end + 1, block.byteLength)}`;
}

// Whether a type is a block or a function pointer, as in `void (^)(NSString *)`,
// rather than an object whose type arguments name one.
function isCallable(in spelling: String): boolean {
  let nested: usize = 0;
  let index: usize = 0;
  while (index < spelling.byteLength) {
    const byte = spelling.byteAt(index);
    if (byte == 60) nested = nested + 1;
    else if (byte == 62 && nested > 0) nested = nested - 1;
    else if (byte == 40 && nested == 0) {
      const next = skipSpaces(spelling, index + 1);
      if (next < spelling.byteLength && (spelling.byteAt(next) == 94 || spelling.byteAt(next) == 42)) return true;
    }
    index = index + 1;
  }
  return false;
}

// The Z type of a value that isn't an object, or an empty string.
function valueName(in header: CHeader, in spelling: String, parameter: boolean): String {
  const plain = plainSpelling(spelling);
  if (plain == "const char *") return "cstring";
  // C++ lends a parameter's value, or gives it away when it can only move.
  const lent = parameter && plain.endsWith("&");
  const name = lent ? namedPart(plain) : withoutQualifiers(plain);
  const builtin = lent ? "" : builtinTypeName(name, header.longWidth);
  if (builtin.byteLength > 0) return builtin;
  const index = match (header.typeIndices.get(name)) {
    some(known) => known;
    none => { return ""; }
  };
  if (lent && plain.endsWith("&&") && !onlyMoves(header.types[index])) return "";
  if (header.types[index].kind == "scalar") return copy header.types[index].underlying;
  return lent || isUsableValue(header, index) ? `${header.moduleName}.${header.types[index].qualified}` : "";
}

// The type that clang spells `written`, which resolves to `canonical` unless
// that is empty. `receiver` is the class that `instancetype` stands for.
export function objcType(
  in header: CHeader,
  in classes: Map<String, usize>,
  in receiver: String,
  in written: String,
  in canonical: String,
  parameter: boolean
): ObjCType {
  // Only Swift tells a completion handler's `_Nullable_result` apart.
  const spelling = replacedWord(written, "_Nullable_result", "_Nullable");
  const resolved = replacedWord(canonical, "_Nullable_result", "_Nullable");
  if (isSelector(spelling)) {
    const mayBeNull = parameter && nativeSpellingHasWord(spelling, "_Nullable");
    return ObjCType({ native: mayBeNull ? "SEL _Nullable" : "SEL", name: "objc.Selector" });
  }
  const marked = bridgedName(header.bridged, spelling);
  match (header.bridged.types.get(marked)) {
    some(found) => {
      const className = found.className == "id" ? "" : copy found.className;
      // A result may be null unless the header says otherwise.
      const mayBeNull = nativeSpellingHasWord(spelling, "_Nullable")
        || nativeSpellingHasWord(spelling, "_Null_unspecified")
        || (!parameter && !nativeSpellingHasWord(spelling, "_Nonnull"));
      const type_ = objectType(header, className, mayBeNull);
      return ObjCType({ native: marked, name: copy type_.name, object: true, bridged: true });
    }
    none => {}
  }
  const alternative = resolved.byteLength > 0 && resolved != spelling;
  const block = blockName(header, classes, receiver, spelling);
  if (block.byteLength > 0) return ObjCType({ native: spelling, name: block });
  if (alternative) {
    const resolvedBlock = blockName(header, classes, receiver, resolved);
    if (resolvedBlock.byteLength > 0) {
      return ObjCType({ native: blockNative(spelling, resolved), name: resolvedBlock });
    }
  }
  const nullable = nativeSpellingHasWord(spelling, "_Nullable")
    || nativeSpellingHasWord(spelling, "_Null_unspecified");
  const candidates = Array<String>(copy spelling, copy resolved);
  for (const candidate of candidates) {
    // The classes that a block names aren't its type.
    if (isCallable(candidate)) continue;
    if (nativeSpellingHasWord(candidate, "instancetype")) return objectType(header, receiver, nullable);
    if (isAnyObject(candidate)) {
      if (pointerDepth(candidate) > 0) return filledType(header, candidate, "", 0, parameter);
      return objectType(header, "", nullable);
    }
    const className = pointedName(candidate);
    if (className.byteLength > 0 && classes.has(className)) {
      if (pointerDepth(candidate) > 1) return filledType(header, candidate, className, 1, parameter);
      return objectType(header, className, nullable);
    }
  }
  const name = valueName(header, spelling, parameter);
  if (name.byteLength > 0 || !alternative) return ObjCType({ native: spelling, name: name });
  const resolvedName = valueName(header, resolved, parameter);
  // Only the written type says that an untyped pointer may be null.
  const keeps = parameter && resolved == "void *" && nativeSpellingHasWord(spelling, "_Nullable");
  return ObjCType({ native: keeps ? "void * _Nullable" : resolved, name: resolvedName });
}

// The protocols in the first `id<A, B>` of a spelling, unless that is what an
// object of the class `type_` holds.
export function protocolQualifiers(in spelling: String, in type_: ObjCType): Array<String> {
  let names = Array<String>();
  if (type_.object && type_.native != "id") return names;
  let index: usize = 0;
  while (index < spelling.byteLength) {
    const end = wordEnd(spelling, index);
    const word = spelling.copyBytes(index, end);
    const open = skipSpaces(spelling, end);
    index = end == index ? index + 1 : end;
    if (word != "id" || open + 1 >= spelling.byteLength || spelling.byteAt(open) != 60) continue;
    let close = open + 1;
    while (close < spelling.byteLength && spelling.byteAt(close) != 62) {
      close = close + 1;
    }
    if (close == spelling.byteLength || close == open + 1) continue;
    let start = open + 1;
    let at = start;
    while (at <= close) {
      if (at == close || spelling.byteAt(at) == 44) {
        const name = trimmedNativeSpelling(spelling, start, at);
        if (name.byteLength > 0 && wordEnd(name, 0) == name.byteLength) names.push(name);
        start = at + 1;
      }
      at = at + 1;
    }
    return names;
  }
  return names;
}
