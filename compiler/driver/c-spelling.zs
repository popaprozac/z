// How C spells types, as clang prints them.

import { Map, Set } from "std/collections";
import { TextBuffer } from "std/text";
import {
  bareNativeSpelling,
  nativeCallbackSpellings,
  nativeIdentifierByte,
  nativeSpellingHasWord,
  trimmedNativeSpelling
} from "../frontend/foreign-contracts.zs";

// What each typedef resolves to.
export struct Typedefs {
  indices: Map<String, usize> = Map<String, usize>();
  targets: Array<String> = Array<String>();
  // The names that mean wchar_t, whose own target is the integer behind it.
  wide: Set<String> = Set<String>();
}

function typedefIndex(in typedefs: Typedefs, in name: String): usize {
  return match (typedefs.indices.get(name)) {
    some(index) => index;
    none => typedefs.targets.length;
  };
}

export function setTypedef(inout typedefs: Typedefs, in name: String, target: String): void {
  const index = typedefIndex(typedefs, name);
  if (index < typedefs.targets.length) {
    typedefs.targets[index] = target;
    return;
  }
  typedefs.indices.set(copy name, index);
  typedefs.targets.push(target);
}

export function typedefTarget(in typedefs: Typedefs, in name: String): String {
  const index = typedefIndex(typedefs, name);
  return index < typedefs.targets.length ? copy typedefs.targets[index] : "";
}

function isWideCharacter(in typedefs: Typedefs, in name: String): boolean {
  return name == "wchar_t" || typedefs.wide.has(name);
}

// Notes that `name` was declared as another name for wchar_t.
export function noteWideTypedef(inout typedefs: Typedefs, in name: String, in written: String): void {
  if (isWideCharacter(typedefs, written)) typedefs.wide.add(copy name);
}

export function isWordByte(byte: u8): boolean {
  return (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122) || byte == 95;
}

export function isSpace(byte: u8): boolean {
  return byte == 32 || (byte >= 9 && byte <= 13);
}

export function skipSpaces(in text: String, start: usize): usize {
  let index = start;
  while (index < text.byteLength && isSpace(text.byteAt(index))) {
    index = index + 1;
  }
  return index;
}

// The end of the identifier or number at `start`.
export function wordEnd(in text: String, start: usize): usize {
  let index = start;
  while (index < text.byteLength && nativeIdentifierByte(text.byteAt(index))) {
    index = index + 1;
  }
  return index;
}

// The text after `prefix`, or an empty string when `text` doesn't start with it.
export function textAfter(in text: String, in prefix: String): String {
  if (!text.startsWith(prefix)) return "";
  return text.copyBytes(prefix.byteLength, text.byteLength);
}

export function withoutQualifiers(in spelling: String): String {
  let start = skipSpaces(spelling, 0);
  while (true) {
    const end = wordEnd(spelling, start);
    const word = spelling.copyBytes(start, end);
    const next = skipSpaces(spelling, end);
    if ((word != "const" && word != "volatile") || next == end) break;
    start = next;
  }
  return trimmedNativeSpelling(spelling, start, spelling.byteLength);
}

// A type without nullability, with one space before each `*` and none after.
export function plainSpelling(in spelling: String): String {
  const bare = bareNativeSpelling(spelling);
  let output = TextBuffer();
  let start: usize = 0;
  let index: usize = 0;
  while (index < bare.byteLength) {
    if (bare.byteAt(index) != 42) {
      index = index + 1;
      continue;
    }
    const end = index > start && bare.byteAt(index - 1) == 32 ? index - 1 : index;
    output.appendBytes(bare, start, end);
    output.append(" *");
    index = skipSpaces(bare, index + 1);
    start = index;
  }
  output.appendBytes(bare, start, bare.byteLength);
  const text = output.finish();
  return trimmedNativeSpelling(text, 0, text.byteLength);
}

// A type as a function declares it. Nullability tells the compiler something,
// so a spelling that has it is kept as written.
export function declaredSpelling(in spelling: String): String {
  if (
    nativeSpellingHasWord(spelling, "_Nullable")
    || nativeSpellingHasWord(spelling, "_Nonnull")
    || nativeSpellingHasWord(spelling, "_Null_unspecified")
  ) return trimmedNativeSpelling(spelling, 0, spelling.byteLength);
  return plainSpelling(spelling);
}

// Whether a type's own pointer is marked `_Nonnull`, as in `char * _Nonnull` and
// `void (* _Nonnull)(int)`. One inside it, as in `void (*)(char * _Nonnull)`, says
// nothing about the value.
export function neverNull(in spelling: String): boolean {
  let start: usize = 0;
  let index: usize = 0;
  while (index < spelling.byteLength) {
    const byte = spelling.byteAt(index);
    if (byte == 40) {
      start = index;
      while (index < spelling.byteLength && spelling.byteAt(index) != 41) { index = index + 1; }
      break;
    }
    index = index + 1;
    if (byte == 42) start = index;
  }
  const outermost = spelling.copyBytes(start, index);
  return nativeSpellingHasWord(outermost, "_Nonnull");
}

// The Z type of a C builtin type, `void` included, or an empty string.
export function builtinTypeName(in spelling: String, longWidth: usize): String {
  const name = withoutQualifiers(spelling);
  if (name == "void") return "void";
  if (name == "float") return "f32";
  if (name == "double") return "f64";
  if (name == "signed char") return "i8";
  if (name == "unsigned char") return "u8";
  if (name == "short" || name == "short int" || name == "signed short" || name == "signed short int") return "i16";
  if (name == "unsigned short" || name == "unsigned short int") return "u16";
  if (name == "int" || name == "signed int") return "i32";
  if (name == "unsigned" || name == "unsigned int") return "u32";
  if (name == "long" || name == "long int" || name == "signed long" || name == "signed long int") {
    return longWidth == 8 ? "i64" : "i32";
  }
  if (name == "unsigned long" || name == "unsigned long int") return longWidth == 8 ? "u64" : "u32";
  if (
    name == "long long" || name == "long long int"
    || name == "signed long long" || name == "signed long long int"
  ) return "i64";
  if (name == "unsigned long long" || name == "unsigned long long int") return "u64";
  if (name == "_Bool" || name == "bool") return "boolean";
  return "";
}

// The Z type of a typedef that names a C builtin type. The standard names keep
// their meaning, so `size_t` is `usize`, when the target gives them that width.
export function typedefTypeName(
  in name: String,
  in spelling: String,
  longWidth: usize,
  pointerWidth: usize
): String {
  const underlying = builtinTypeName(spelling, longWidth);
  const signed = pointerWidth == 8 ? "i64" : "i32";
  const unsigned = pointerWidth == 8 ? "u64" : "u32";
  if (underlying == signed && (name == "intptr_t" || name == "ptrdiff_t" || name == "NSInteger")) return "isize";
  if (underlying == unsigned && (name == "uintptr_t" || name == "size_t" || name == "NSUInteger")) return "usize";
  return underlying;
}

function pointersOnly(in text: String, start: usize): boolean {
  let index = skipSpaces(text, start);
  while (index < text.byteLength) {
    if (text.byteAt(index) != 42) return false;
    index = skipSpaces(text, index + 1);
    const end = wordEnd(text, index);
    if (end > index) {
      const word = text.copyBytes(index, end);
      if (word != "const") return false;
      index = skipSpaces(text, end);
    }
  }
  return true;
}

// A spelling with the typedef it names replaced by its target, repeatedly. With
// `wide`, a pointer to wchar_t stays one, whichever integer holds a character.
function resolvedSpelling(in typedefs: Typedefs, in spelling: String, wide: boolean): String {
  let current = trimmedNativeSpelling(spelling, 0, spelling.byteLength);
  let depth: usize = 0;
  while (depth < 16) {
    let start: usize = 0;
    while (true) {
      const end = wordEnd(current, start);
      const word = current.copyBytes(start, end);
      const next = skipSpaces(current, end);
      if ((word != "const" && word != "volatile") || next == end) break;
      start = next;
    }
    const end = wordEnd(current, start);
    if (end == start || !pointersOnly(current, end)) return current;
    const name = current.copyBytes(start, end);
    if (wide && end < current.byteLength && isWideCharacter(typedefs, name)) {
      return `${current.copyBytes(0, start)}wchar_t${current.copyBytes(end, current.byteLength)}`;
    }
    const target = typedefTarget(typedefs, name);
    if (target.byteLength == 0) return current;
    const replaced = `${current.copyBytes(0, start)}${target}${current.copyBytes(end, current.byteLength)}`;
    current = trimmedNativeSpelling(replaced, 0, replaced.byteLength);
    depth = depth + 1;
  }
  return current;
}

// What a parameter's type resolves to, or each part of a callback's signature.
// A COM call takes `wide` text, as does a parameter Windows names as text.
export function resolvedParameterSpelling(
  in typedefs: Typedefs,
  in spelling: String,
  wide: boolean
): String {
  const bare = bareNativeSpelling(spelling);
  const signature = nativeCallbackSpellings(bare);
  match (in signature) {
    some(parts) => {
      if (parts[0].byteLength > 0) {
        let output = TextBuffer();
        const returned = resolvedSpelling(typedefs, parts[0], wide);
        output.append(returned);
        output.append(" (*)(");
        if (parts.length == 1) output.append("void");
        let index: usize = 1;
        while (index < parts.length) {
          if (index > 1) output.append(", ");
          const parameter = resolvedSpelling(typedefs, parts[index], wide);
          output.append(parameter);
          index = index + 1;
        }
        output.append(")");
        return output.finish();
      }
    }
    none => {}
  }
  return resolvedSpelling(typedefs, spelling, wide);
}

// Whether a type is a pointer to a C struct, through any typedef. An
// Objective-C object is one too, but its nullability is part of its Z type.
export function pointsToStruct(in typedefs: Typedefs, in spelling: String): boolean {
  const plain = plainSpelling(spelling);
  const resolved = resolvedSpelling(typedefs, plain, false);
  const target = withoutQualifiers(resolved);
  return target.startsWith("struct ") && target.endsWith(" *") && !target.startsWith("struct objc_");
}

// C text behind a pointer to a typedef of `char`, such as `const gchar *`.
// Clang resolves a typedef only when nothing stands around it.
export function textSpelling(in typedefs: Typedefs, in spelling: String): Option<String> {
  const resolved = resolvedSpelling(typedefs, spelling, false);
  if (resolved != "const char *" && resolved != "char *") return Option.none;
  return resolved == spelling ? Option<String>.none : Option.some(resolved);
}

// The struct pointer behind a typedef such as `CFStringRef`, or behind a
// pointer to one. Clang resolves only the outermost typedef by itself.
export function handleSpelling(in typedefs: Typedefs, in spelling: String): Option<String> {
  const bare = bareNativeSpelling(spelling);
  const nameEnd = wordEnd(bare, 0);
  if (nameEnd == 0) return Option.none;
  const pointer = skipSpaces(bare, nameEnd);
  const indirect = pointer < bare.byteLength;
  if (indirect && (bare.byteAt(pointer) != 42 || pointer + 1 != bare.byteLength)) return Option.none;
  const name = bare.copyBytes(0, nameEnd);
  const target = typedefTarget(typedefs, name);
  const unqualified = textAfter(target, "const ");
  const structure = unqualified.byteLength > 0
    ? textAfter(unqualified, "struct ")
    : textAfter(target, "struct ");
  const structEnd = wordEnd(structure, 0);
  if (structEnd == 0) return Option.none;
  const star = skipSpaces(structure, structEnd);
  if (star + 1 != structure.byteLength || structure.byteAt(star) != 42) return Option.none;
  return Option.some(indirect ? `${target}*` : copy target);
}

// The `void *` behind a typedef such as Windows' `HINTERNET`, which names
// `LPVOID`: Clang resolves a result's typedef by one step only.
export function untypedSpelling(in typedefs: Typedefs, in spelling: String): Option<String> {
  const resolved = resolvedSpelling(typedefs, spelling, false);
  if (resolved == spelling || (resolved != "void *" && resolved != "const void *")) return Option.none;
  return Option.some(resolved);
}

// A C type that Apple's headers mark as an object, such as `CFStringRef`.
export struct BridgedType {
  // The Objective-C class, or `id` for any object. A type without a class has
  // one that only the compiler knows, named after the type.
  className: String;
  // The Z type it extends, or an empty string. Only for a type without a class.
  parent: String = "";
  // The typedef's node.
  node: usize = 0;
}

export struct BridgedTypes {
  // By typedef, such as `CFStringRef`.
  types: Map<String, BridgedType> = Map<String, BridgedType>();
  // The typedefs whose class the header doesn't declare: every one without a
  // class, and one for each class that another framework has.
  undeclared: Array<String> = Array<String>();
}

// The typedef that a spelling names by itself, as in `CFStringRef _Nullable`.
// Clang writes a macro before it: `NS_RETURNS_INNER_POINTER CGColorRef`.
export function bridgedName(in bridged: BridgedTypes, in spelling: String): String {
  const plain = plainSpelling(spelling);
  let start: usize = 0;
  let end = wordEnd(plain, start);
  while (end > start && end < plain.byteLength && plain.byteAt(end) == 32) {
    start = end + 1;
    end = wordEnd(plain, start);
  }
  if (end == start || end != plain.byteLength) return "";
  const name = plain.copyBytes(start, end);
  return bridged.types.has(name) ? name : "";
}

export function returnSpelling(in signature: String): String {
  let end: usize = 0;
  while (end < signature.byteLength && signature.byteAt(end) != 40) {
    end = end + 1;
  }
  return trimmedNativeSpelling(signature, 0, end);
}
