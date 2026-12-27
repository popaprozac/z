// Turns a C header's integer macros, such as `#define LIMIT (1 << 4)`, into
// constants. A macro belongs to the header when the header itself defines it.

import { Map } from "std/collections";
import { TextBuffer } from "std/text";
import { normalizedModulePath } from "../frontend/module-paths.zs";
import { trimmedNativeSpelling } from "../frontend/foreign-contracts.zs";
import { CConstant, CHeader, CSource, addConstant } from "./c-header.zs";
import { isSpace, skipSpaces, typedefTarget, wordEnd } from "./c-spelling.zs";
import { headerSource, sourceText } from "./header-sources.zs";
import { programOutput } from "./program-output.zs";

// A whole number from -2^64 to 2^64 - 1: `bits`, less 2^64 when negative.
struct MacroInteger {
  negative: boolean = false;
  bits: u64 = 0;
}

struct Macro {
  name: String;
  expression: String;
  line: usize;
  evaluating: boolean = false;
  evaluated: boolean = false;
  value: Option<MacroInteger> = Option<MacroInteger>.none;
}

export struct CMacros {
  // The header, once clang has named it.
  file: String = "";
  macros: Array<Macro> = Array<Macro>();
  indices: Map<String, usize> = Map<String, usize>();
  // Objective-C classes marked `swift_attr("@Sendable")`, and whether the
  // declaration being read has that mark so far.
  sharedClasses: Array<String> = Array<String>();
  sharedMark: boolean = false;
  // The target's sizes in bytes.
  longWidth: usize = 8;
  pointerWidth: usize = 8;
}

struct MacroExpression {
  text: String;
  at: usize = 0;
}

function baseName(in path: String): String {
  let start = path.byteLength;
  while (start > 0 && path.byteAt(start - 1) != 47 && path.byteAt(start - 1) != 92) {
    start = start - 1;
  }
  return path.copyBytes(start, path.byteLength);
}

function isOctal(byte: u8): boolean {
  return byte >= 48 && byte <= 55;
}

// The file in a line such as `# 12 "/usr/include/stdio.h" 1`, or an empty
// string for one of clang's own sections.
function markedFile(in line: String, start: usize): String {
  if (start == line.byteLength || line.byteAt(start) != 34) return "";
  let bytes = Array<u8>();
  let index = start + 1;
  while (index < line.byteLength && line.byteAt(index) != 34) {
    let byte = line.byteAt(index);
    index = index + 1;
    if (byte == 92 && index < line.byteLength) {
      byte = line.byteAt(index);
      index = index + 1;
      // clang writes each byte outside ASCII as three octal digits.
      if (
        byte >= 48
        && byte <= 51
        && index + 1 < line.byteLength
        && isOctal(line.byteAt(index))
        && isOctal(line.byteAt(index + 1))
      ) {
        byte = (byte - 48) * 64 + (line.byteAt(index) - 48) * 8 + (line.byteAt(index + 1) - 48);
        index = index + 2;
      }
    }
    bytes.push(byte);
  }
  const path = match (attempt String.fromBytes(bytes)) {
    success(text) => text;
    failure(_) => "";
  };
  if (path.byteLength == 0 || path.byteAt(0) == 60) return "";
  return normalizedModulePath(path);
}

function decimal(in text: String, start: usize, end: usize): usize {
  let value: usize = 0;
  let index = start;
  while (index < end) {
    value = value * 10 + usize(text.byteAt(index) - 48);
    index = index + 1;
  }
  return value;
}

function spells(in text: String, at: usize, end: usize, in word: String): boolean {
  if (at + word.byteLength > end) return false;
  let index: usize = 0;
  while (index < word.byteLength) {
    if (text.byteAt(at + index) != word.byteAt(index)) return false;
    index = index + 1;
  }
  return true;
}

// Looks for a class declaration, or for the mark in front of one, in a line of
// preprocessed text.
function readSharedClass(in text: String, start: usize, end: usize, inout result: CMacros): void {
  let index = start;
  while (index < end) {
    const byte = text.byteAt(index);
    if (byte == 34) {
      if (index >= start + 11 && spells(text, index - 11, end, "swift_attr(\"@Sendable\")")) result.sharedMark = true;
      index = index + 1;
      while (index < end && text.byteAt(index) != 34) {
        index = index + (text.byteAt(index) == 92 ? usize(2) : usize(1));
      }
    } else if (byte == 59 || byte == 125 || (byte == 64 && spells(text, index, end, "@end"))) {
      result.sharedMark = false;
    } else if (byte == 64 && spells(text, index, end, "@interface ")) {
      const name = skipSpaces(text, index + 11);
      const nameEnd = wordEnd(text, name);
      const next = skipSpaces(text, nameEnd);
      const category = next < end && text.byteAt(next) == 40;
      if (result.sharedMark && !category) result.sharedClasses.push(text.copyBytes(name, nameEnd));
      result.sharedMark = false;
    }
    index = index + 1;
  }
}

// Reads what the running `clang -E -dD` prints. `path` is the header's own
// path, empty when clang finds the header itself.
export function readMacros(in path: String, in headerName: String): CMacros {
  let result = CMacros({});
  let output = TextBuffer();
  while (true) {
    const part = programOutput();
    if (part.byteLength == 0) break;
    output.append(part);
  }
  const text = output.finish();
  const expected = baseName(headerName);
  let currentFile = "";
  let currentLine: usize = 1;
  let start: usize = 0;
  while (start < text.byteLength) {
    let end = start;
    while (end < text.byteLength && text.byteAt(end) != 10) {
      end = end + 1;
    }
    if (text.byteAt(start) != 35) {
      readSharedClass(text, start, end, inout result);
      currentLine = currentLine + 1;
      start = end + 1;
      continue;
    }
    const line = trimmedNativeSpelling(text, start, end);
    start = end + 1;
    const word = skipSpaces(line, 1);
    const last = wordEnd(line, word);
    if (word > 1 && last > word && line.byteAt(word) >= 48 && line.byteAt(word) <= 57) {
      currentLine = decimal(line, word, last);
      currentFile = markedFile(line, skipSpaces(line, last));
      if (result.file.byteLength == 0 && currentFile.byteLength > 0) {
        const name = baseName(currentFile);
        if (currentFile == path || name == expected) result.file = copy currentFile;
      }
      continue;
    }
    const directive = line.copyBytes(word, last);
    if (directive == "define") {
      const nameStart = skipSpaces(line, last);
      const nameEnd = wordEnd(line, nameStart);
      const name = line.copyBytes(nameStart, nameEnd);
      const expression = trimmedNativeSpelling(line, nameEnd, line.byteLength);
      if (name == "__SIZEOF_LONG__") result.longWidth = decimal(expression, 0, expression.byteLength);
      if (name == "__SIZEOF_POINTER__") result.pointerWidth = decimal(expression, 0, expression.byteLength);
      const call = nameEnd < line.byteLength && line.byteAt(nameEnd) == 40;
      if (result.file.byteLength > 0 && currentFile == result.file && !call) {
        const macro = Macro({ name: copy name, expression: expression, line: currentLine });
        const index = macroIndex(result, name);
        if (index < result.macros.length) result.macros[index] = macro;
        else {
          result.indices.set(name, index);
          result.macros.push(macro);
        }
      }
    }
    currentLine = currentLine + 1;
  }
  return result;
}

function macroIndex(in macros: CMacros, in name: String): usize {
  return match (macros.indices.get(name)) {
    some(index) => index;
    none => macros.macros.length;
  };
}

function negated(value: MacroInteger): Option<MacroInteger> {
  if (value.bits == 0) return value.negative ? Option<MacroInteger>.none : Option.some(value);
  return Option.some(MacroInteger({
    negative: !value.negative,
    bits: (~value.bits).wrappingAdd(1),
  }));
}

function added(left: MacroInteger, right: MacroInteger): Option<MacroInteger> {
  const bits = left.bits.wrappingAdd(right.bits);
  const carry = bits < left.bits;
  if (left.negative && right.negative && !carry) return Option.none;
  if (!left.negative && !right.negative && carry) return Option.none;
  const negative = left.negative && right.negative || (left.negative || right.negative) && !carry;
  return Option.some(MacroInteger({ negative: negative, bits: bits }));
}

// The value's distance from zero, or none for -2^64.
function magnitude(value: MacroInteger): Option<u64> {
  if (!value.negative) return Option.some(value.bits);
  if (value.bits == 0) return Option.none;
  return Option.some((~value.bits).wrappingAdd(1));
}

function withSign(size: u64, negative: boolean): Option<MacroInteger> {
  const value = MacroInteger({ bits: size });
  return negative ? negated(value) : Option.some(value);
}

function shifted(value: MacroInteger, right: MacroInteger, left: boolean): Option<MacroInteger> {
  if (right.negative) return Option.none;
  if (!left) {
    if (right.bits >= 64) return Option.some(MacroInteger({ negative: value.negative, bits: value.negative ? ~u64(0) : u64(0) }));
    if (right.bits == 0) return Option.some(value);
    const sign = value.negative ? ~((~u64(0)) >> right.bits) : u64(0);
    return Option.some(MacroInteger({ negative: value.negative, bits: (value.bits >> right.bits) | sign }));
  }
  if (value.bits == 0 && !value.negative) return Option.some(value);
  let result = value;
  let count: u64 = 0;
  while (count < right.bits) {
    match (added(result, result)) {
      some(doubled) => { result = doubled; }
      none => { return Option.none; }
    }
    count = count + 1;
  }
  return Option.some(result);
}

// 1 `*`, 2 `/`, 3 `%`, 4 `+`, 5 `-`, 6 `<<`, 7 `>>`, 8 `&`, 9 `^`, 10 `|`.
function applied(operation: i32, left: MacroInteger, right: MacroInteger): Option<MacroInteger> {
  if (operation <= 3) {
    const first = match (magnitude(left)) { some(size) => size; none => { return Option.none; } };
    const second = match (magnitude(right)) { some(size) => size; none => { return Option.none; } };
    if (operation == 1) {
      if (first != 0 && second > (~u64(0)) / first) return Option.none;
      return withSign(first * second, left.negative != right.negative);
    }
    if (second == 0) return Option.none;
    if (operation == 2) return withSign(first / second, left.negative != right.negative);
    return withSign(first % second, left.negative);
  }
  if (operation == 4) return added(left, right);
  if (operation == 5) {
    match (negated(right)) {
      some(opposite) => { return added(left, opposite); }
      none => { return Option.none; }
    }
  }
  if (operation == 6 || operation == 7) return shifted(left, right, operation == 6);
  if (operation == 8) {
    return Option.some(MacroInteger({ negative: left.negative && right.negative, bits: left.bits & right.bits }));
  }
  if (operation == 9) {
    return Option.some(MacroInteger({ negative: left.negative != right.negative, bits: left.bits ^ right.bits }));
  }
  return Option.some(MacroInteger({ negative: left.negative || right.negative, bits: left.bits | right.bits }));
}

// The operator at the cursor and how tightly it binds, or 0.
function operatorAt(in expression: MacroExpression): i32 {
  if (expression.at == expression.text.byteLength) return 0;
  const byte = expression.text.byteAt(expression.at);
  if (byte == 42) return 1;
  if (byte == 47) return 2;
  if (byte == 37) return 3;
  if (byte == 43) return 4;
  if (byte == 45) return 5;
  if (byte == 38) return 8;
  if (byte == 94) return 9;
  if (byte == 124) return 10;
  const doubled = expression.at + 1 < expression.text.byteLength
    && expression.text.byteAt(expression.at + 1) == byte;
  if (doubled && byte == 60) return 6;
  if (doubled && byte == 62) return 7;
  return 0;
}

function precedence(operation: i32): i32 {
  if (operation <= 3) return 6;
  if (operation <= 5) return 5;
  if (operation <= 7) return 4;
  return 11 - operation;
}

function digitValue(byte: u8): u64 {
  if (byte >= 97) return u64(byte - 87);
  if (byte >= 65) return u64(byte - 55);
  return u64(byte - 48);
}

struct MacroLiteral {
  value: Option<u64>;
  decimal: boolean;
  suffix: String;
  end: usize;
}

function isSuffix(byte: u8): boolean {
  return byte == 85 || byte == 117 || byte == 76 || byte == 108;
}

// The integer literal at `start`, which holds a digit. Its value is none when
// it doesn't fit 64 bits.
function literalAt(in text: String, start: usize): MacroLiteral {
  let radix: u64 = 10;
  let index = start;
  if (text.byteAt(start) == 48) {
    radix = 8;
    if (start + 2 < text.byteLength && (text.byteAt(start + 1) | 32) == 120) {
      const digit = text.byteAt(start + 2) | 32;
      if ((digit >= 48 && digit <= 57) || (digit >= 97 && digit <= 102)) {
        radix = 16;
        index = start + 2;
      }
    }
  }
  const digits = index;
  let value: u64 = 0;
  let fits = true;
  while (index < text.byteLength) {
    const byte = text.byteAt(index);
    const lower = byte | 32;
    const digit = byte >= 48 && byte <= 57 && u64(byte - 48) < radix;
    if (!digit && !(radix == 16 && lower >= 97 && lower <= 102)) break;
    const next = digitValue(digit ? byte : lower);
    if (value > ((~u64(0)) - next) / radix) fits = false;
    else value = value * radix + next;
    index = index + 1;
  }
  const digitsEnd = index;
  let suffix = Array<u8>();
  while (index < text.byteLength && isSuffix(text.byteAt(index))) {
    suffix.push(text.byteAt(index) | 32);
    index = index + 1;
  }
  return MacroLiteral({
    value: fits ? Option.some(value) : Option<u64>.none,
    decimal: radix == 10 || digitsEnd == digits + 1 && radix == 8,
    suffix: match (attempt String.fromBytes(suffix.slice(0, suffix.length))) {
      success(name) => name;
      failure(_) => "";
    },
    end: index,
  });
}

function primaryValue(inout macros: CMacros, inout expression: MacroExpression): Option<MacroInteger> {
  expression.at = skipSpaces(expression.text, expression.at);
  if (expression.at == expression.text.byteLength) return Option.none;
  const byte = expression.text.byteAt(expression.at);
  if (byte == 43 || byte == 45 || byte == 126) {
    expression.at = expression.at + 1;
    const operand = match (primaryValue(inout macros, inout expression)) {
      some(value) => value;
      none => { return Option.none; }
    };
    if (byte == 45) return negated(operand);
    if (byte == 126) return Option.some(MacroInteger({ negative: !operand.negative, bits: ~operand.bits }));
    return Option.some(operand);
  }
  if (byte == 40) {
    expression.at = expression.at + 1;
    const value = expressionValue(inout macros, inout expression, 1);
    if (expression.at == expression.text.byteLength || expression.text.byteAt(expression.at) != 41) {
      return Option.none;
    }
    expression.at = expression.at + 1;
    return value;
  }
  if (byte >= 48 && byte <= 57) {
    const literal = literalAt(expression.text, expression.at);
    expression.at = literal.end;
    return match (literal.value) {
      some(value) => Option.some(MacroInteger({ bits: value }));
      none => Option<MacroInteger>.none;
    };
  }
  const end = wordEnd(expression.text, expression.at);
  if (end == expression.at) return Option.none;
  const name = expression.text.copyBytes(expression.at, end);
  expression.at = end;
  const index = macroIndex(macros, name);
  if (index == macros.macros.length) return Option.none;
  return macroValue(inout macros, index);
}

// The value of the operators that bind at least as tightly as `lowest`.
function expressionValue(
  inout macros: CMacros,
  inout expression: MacroExpression,
  lowest: i32
): Option<MacroInteger> {
  let left = match (primaryValue(inout macros, inout expression)) {
    some(value) => value;
    none => { return Option.none; }
  };
  while (true) {
    expression.at = skipSpaces(expression.text, expression.at);
    const operation = operatorAt(expression);
    if (operation == 0 || precedence(operation) < lowest) return Option.some(left);
    expression.at = expression.at + (operation == 6 || operation == 7 ? usize(2) : usize(1));
    const right = match (expressionValue(inout macros, inout expression, precedence(operation) + 1)) {
      some(value) => value;
      none => { return Option.none; }
    };
    match (applied(operation, left, right)) {
      some(value) => { left = value; }
      none => { return Option.none; }
    }
  }
}

function textValue(inout macros: CMacros, text: String): Option<MacroInteger> {
  let expression = MacroExpression({ text: text });
  const value = expressionValue(inout macros, inout expression, 1);
  return expression.at == expression.text.byteLength ? value : Option<MacroInteger>.none;
}

function macroValue(inout macros: CMacros, index: usize): Option<MacroInteger> {
  if (macros.macros[index].evaluated) return macros.macros[index].value;
  if (macros.macros[index].evaluating) return Option.none;
  macros.macros[index].evaluating = true;
  const value = textValue(inout macros, copy macros.macros[index].expression);
  macros.macros[index].evaluating = false;
  macros.macros[index].evaluated = true;
  macros.macros[index].value = value;
  return value;
}

// An expression without the parentheses around all of it.
function withoutParentheses(in expression: String): String {
  let start = skipSpaces(expression, 0);
  let end = expression.byteLength;
  while (true) {
    while (end > start && isSpace(expression.byteAt(end - 1))) {
      end = end - 1;
    }
    if (end < start + 2 || expression.byteAt(start) != 40 || expression.byteAt(end - 1) != 41) break;
    let depth: usize = 0;
    let index = start;
    while (index < end) {
      if (expression.byteAt(index) == 40) depth = depth + 1;
      else if (expression.byteAt(index) == 41) {
        depth = depth - 1;
        if (depth == 0) break;
      }
      index = index + 1;
    }
    if (index + 1 != end) break;
    start = skipSpaces(expression, start + 1);
    end = end - 1;
  }
  return end > start ? expression.copyBytes(start, end) : "";
}

// The type C gives one literal, or an empty string when the macro isn't one.
function literalTypeName(in expression: String, longWidth: usize): String {
  if (expression.byteLength == 0) return "";
  const sign = expression.byteAt(0);
  const start = sign == 43 || sign == 45 ? skipSpaces(expression, 1) : usize(0);
  if (start == expression.byteLength) return "";
  if (expression.byteAt(start) < 48 || expression.byteAt(start) > 57) return "";
  const literal = literalAt(expression, start);
  if (literal.end != expression.byteLength) return "";
  const value = match (literal.value) { some(value) => value; none => { return ""; } };
  const suffix = copy literal.suffix;
  const unsigned = suffix == "u" || suffix == "ul" || suffix == "lu" || suffix == "ull" || suffix == "llu";
  const long = suffix == "l" || suffix == "ul" || suffix == "lu";
  const longLong = suffix == "ll" || suffix == "ull" || suffix == "llu";
  if (suffix.byteLength > 0 && !unsigned && !long && !longLong) return "";
  const signedAllowed = !unsigned;
  const unsignedAllowed = unsigned || !literal.decimal;
  if (!long && !longLong || long && longWidth == 4) {
    if (signedAllowed && value <= 2147483647) return "i32";
    if (unsignedAllowed && value <= 4294967295) return "u32";
  }
  if (signedAllowed && value <= 9223372036854775807) return "i64";
  return unsignedAllowed ? "u64" : "";
}

function valueTypeName(value: MacroInteger): String {
  if (value.negative) {
    if (value.bits >= 18446744071562067968) return "i32";
    return value.bits >= 9223372036854775808 ? "i64" : "";
  }
  if (value.bits <= 2147483647) return "i32";
  if (value.bits <= 4294967295) return "u32";
  return value.bits <= 9223372036854775807 ? "i64" : "u64";
}

// A cast such as SQLite's `((sqlite3_destructor_type)-1)` has the type that
// the typedef names, when what it casts is a whole number.
function castTypeName(inout macros: CMacros, in header: CHeader, in expression: String): String {
  if (expression.byteLength == 0 || expression.byteAt(0) != 40) return "";
  const start = skipSpaces(expression, 1);
  const end = wordEnd(expression, start);
  const close = skipSpaces(expression, end);
  if (end == start || close == expression.byteLength || expression.byteAt(close) != 41) return "";
  const name = expression.copyBytes(start, end);
  const target = typedefTarget(header.typedefs, name);
  if (target.byteLength == 0) return "";
  const operand = expression.copyBytes(skipSpaces(expression, close + 1), expression.byteLength);
  match (textValue(inout macros, operand)) {
    some(_) => { return target; }
    none => { return ""; }
  }
}

function textIndex(in text: String, in part: String): usize {
  let index: usize = 0;
  while (index + part.byteLength <= text.byteLength) {
    let matched: usize = 0;
    while (matched < part.byteLength && text.byteAt(index + matched) == part.byteAt(matched)) {
      matched = matched + 1;
    }
    if (matched == part.byteLength) return index;
    index = index + 1;
  }
  return text.byteLength;
}

function definesMacro(in line: String, in name: String): boolean {
  const hash = skipSpaces(line, 0);
  if (hash == line.byteLength || line.byteAt(hash) != 35) return false;
  const start = skipSpaces(line, hash + 1);
  const end = wordEnd(line, start);
  if (line.copyBytes(start, end) != "define") return false;
  const nameStart = skipSpaces(line, end);
  return line.copyBytes(nameStart, wordEnd(line, nameStart)) == name;
}

// The start of each line of the header.
function lineStarts(in bytes: Array<u8>): Array<usize> {
  let starts = Array<usize>();
  starts.push(0);
  let index: usize = 0;
  while (index < bytes.length) {
    if (bytes[index] == 10) starts.push(index + 1);
    index = index + 1;
  }
  starts.push(bytes.length + 1);
  return starts;
}

// Adds the constants of `macros`, after the declarations: a declared constant
// keeps its name.
export function collectMacros(inout header: CHeader, inout macros: CMacros): void {
  if (macros.file.byteLength == 0) return;
  const source = headerSource(inout header.sources, macros.file);
  const starts = lineStarts(header.sources.texts[source]);
  let index: usize = 0;
  while (index < macros.macros.length) {
    const name = copy macros.macros[index].name;
    const expression = withoutParentheses(macros.macros[index].expression);
    let typeName = literalTypeName(expression, macros.longWidth);
    if (typeName.byteLength == 0) {
      match (macroValue(inout macros, index)) {
        some(value) => { typeName = valueTypeName(value); }
        none => {}
      }
    }
    if (typeName.byteLength == 0) typeName = castTypeName(inout macros, header, expression);
    if (typeName.byteLength > 0 && !header.constantIndices.has(name)) {
      let line = macros.macros[index].line;
      let text = line < starts.length
        ? sourceText(header.sources, source, starts[line - 1], starts[line] - 1)
        : "";
      if (textIndex(text, name) == text.byteLength) {
        // A definition that spans lines is reported where it ends.
        let candidate: usize = 1;
        while (candidate < starts.length) {
          const written = sourceText(header.sources, source, starts[candidate - 1], starts[candidate] - 1);
          if (definesMacro(written, name)) {
            line = candidate;
            text = written;
            break;
          }
          candidate = candidate + 1;
        }
      }
      const column = textIndex(text, name);
      const constant = CConstant({
        name: copy name,
        typeName: typeName,
        sourceKind: "macro",
        source: CSource({
          file: copy macros.file,
          line: line,
          column: column < text.byteLength ? column + 1 : usize(1),
          length: name.byteLength,
        }),
      });
      addConstant(inout header, constant);
    }
    index = index + 1;
  }
}
