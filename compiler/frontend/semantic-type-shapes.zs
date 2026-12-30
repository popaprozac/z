import {
  ModuleFunctionSignature,
  ModuleSymbolKind,
  ModuleTypeParameterConstraint,
} from "./semantic-model.zs";
import { TextBuffer } from "std/text";

// Semantic identity only, containing punctuation a source identifier cannot
// spell. The ABI remains `id`; a Z class named `id` stays an ordinary Z class.
export const nativeObjCObjectTypeName: String = "__z_objc:nonnull:id";

export struct NativeGenericTypeShape {
  base: String;
  arguments: Array<String>;
}

export struct NativeFixedArrayShape {
  elementType: String;
  length: String;
}

export function nativeFunctionTypeName(
  in signature: ModuleFunctionSignature
): String {
  let output = TextBuffer();
  output.append("__z_native_function:");
  if (signature.borrowedEnvironment) output.append("borrowed ");
  if (signature.asynchronous) output.append("async ");
  output.append("(");
  let index: usize = 0;
  while (index < signature.parameterTypes.length) {
    if (index > 0) output.append(", ");
    if (signature.parameterModes[index] != "value") {
      output.append(signature.parameterModes[index]);
      output.append(" ");
    }
    output.append(`value${index}: `);
    output.append(signature.parameterTypes[index]);
    index = index + 1;
  }
  output.append(") => ");
  output.append(signature.returnType);
  if (signature.errorType.byteLength > 0) {
    output.append(" throws ");
    output.append(signature.errorType);
  }
  if (signature.threadContract.byteLength > 0) {
    output.append(" on ");
    output.append(signature.threadContract);
  }
  return output.finish();
}

export function isTypeSymbolKind(kind: ModuleSymbolKind): boolean {
  return kind == ModuleSymbolKind.structSymbol
    || kind == ModuleSymbolKind.classSymbol
    || kind == ModuleSymbolKind.traitSymbol
    || kind == ModuleSymbolKind.typeAliasSymbol
    || kind == ModuleSymbolKind.enumSymbol;
}

export function isIntrinsicTypeName(in name: String): boolean {
  return name == "void"
    || name == "boolean"
    || name == "i8"
    || name == "i16"
    || name == "i32"
    || name == "i64"
    || name == "u8"
    || name == "u16"
    || name == "u32"
    || name == "u64"
    || name == "isize"
    || name == "usize"
    || name == "f32"
    || name == "f64"
    || name == "cstring"
    || name == "String"
    || name == "TextBuffer"
    || name == "__z_std_text_Utf8Error"
    || name == "Arena"
    || name == "Array"
    || name == "Slice"
    || name == "Option"
    || name == "Result"
    || name == "Task"
    || name == "Weak"
    || name == "WeakExpired"
    || name == "Once"
    || name == "OnceLifetime"
    || name == "OnceState"
    || name == "Mutex"
    || name == "Channel"
    || name == "Sender"
    || name == "Receiver"
    || name == "SyncSender"
    || name == "SyncReceiver"
    || name == "OneshotSender"
    || name == "ChannelClosed"
    || name == "Channel.Endpoints"
    || name == "Channel.OneshotEndpoints";
}

export function qualifiedTypeBase(in name: String): String {
  let index: usize = 0;
  while (index < name.byteLength) {
    if (name.byteAt(index) == 46) return name.copyBytes(0, index);
    index = index + 1;
  }
  return name.copyBytes(0, name.byteLength);
}

export function qualifiedTypeMember(in name: String): String {
  let index: usize = 0;
  while (index < name.byteLength) {
    if (name.byteAt(index) == 46) return name.copyBytes(index + 1, name.byteLength);
    index = index + 1;
  }
  return "";
}

export function isIntegerTypeName(in name: String): boolean {
  return name == "i8"
    || name == "i16"
    || name == "i32"
    || name == "i64"
    || name == "u8"
    || name == "u16"
    || name == "u32"
    || name == "u64"
    || name == "isize"
    || name == "usize";
}

export function isFloatTypeName(in name: String): boolean {
  return name == "f32" || name == "f64";
}

export function isNumericTypeName(in name: String): boolean {
  return isIntegerTypeName(name) || isFloatTypeName(name);
}

// The item type of a std/simd `Vector` type, or "". Every one fills 16 bytes.
// A comparison gives a mask, `Vector<boolean, N>`, with as many items as the
// vectors it compared.
export function vectorElementType(in name: String): String {
  if (name.byteLength < 14 || !stringStartsWith(name, "Vector<")) return "";
  if (name == "Vector<f32, 4>") return "f32";
  if (name == "Vector<f64, 2>") return "f64";
  if (name == "Vector<i32, 4>") return "i32";
  if (name == "Vector<u8, 16>") return "u8";
  if (name == "Vector<boolean, 2>" || name == "Vector<boolean, 4>" || name == "Vector<boolean, 16>") return "boolean";
  return "";
}

export function isVectorTypeName(in name: String): boolean {
  const element = vectorElementType(name);
  return element.byteLength > 0;
}

// The name a vector type has after lowering: `__z_Vector_f32_4`. No source
// type can be called that.
export function vectorIdentity(in name: String): String {
  if (stringStartsWith(name, "__z_Vector_")) return copy name;
  const element = vectorElementType(name);
  if (element.byteLength == 0) return "";
  const count = name.copyBytes(element.byteLength + 9, name.byteLength - 1);
  return `__z_Vector_${element}_${count}`;
}

// The mask a comparison of two vectors gives, or "" for a type that is no
// vector of numbers.
export function vectorMaskType(in name: String): String {
  const element = vectorElementType(name);
  if (element == "f32" || element == "i32") return "Vector<boolean, 4>";
  if (element == "f64") return "Vector<boolean, 2>";
  if (element == "u8") return "Vector<boolean, 16>";
  return "";
}

// A number, a boolean, or a vector of them: a plain value, copied like a
// number, with nothing to release.
export function isPlainValueTypeName(in name: String): boolean {
  return name == "boolean" || isNumericTypeName(name) || isVectorTypeName(name);
}

// The function that gives the kind of a C type without a class, by Core
// Foundation's rule: `CGColorGetTypeID` for `CGColorRef`, which the header
// reader calls the class `ZObject_CGColorRef`. A real class has none.
export function typeIdFunction(in className: String): String {
  if (!stringStartsWith(className, "ZObject_") || !stringEndsWith(className, "Ref")) return "";
  return `${className.copyBytes(8, className.byteLength - 3)}GetTypeID`;
}

export function stringEndsWith(in value: String, in suffix: String): boolean {
  if (suffix.byteLength > value.byteLength) return false;
  const start = value.byteLength - suffix.byteLength;
  let index: usize = 0;
  while (index < suffix.byteLength) {
    if (value.byteAt(start + index) != suffix.byteAt(index)) return false;
    index = index + 1;
  }
  return true;
}

export function stringStartsWith(in value: String, in prefix: String): boolean {
  if (prefix.byteLength > value.byteLength) return false;
  let index: usize = 0;
  while (index < prefix.byteLength) {
    if (value.byteAt(index) != prefix.byteAt(index)) return false;
    index = index + 1;
  }
  return true;
}

export function arrayElementType(in name: String): String {
  if (stringStartsWith(name, "readonly ") && name.byteLength > 9) {
    const target = name.copyBytes(9, name.byteLength);
    return arrayElementType(target);
  }
  if (stringStartsWith(name, "view ") && name.byteLength > 5) {
    const target = name.copyBytes(5, name.byteLength);
    return arrayElementType(target);
  }
  if (name == "embed.StaticBytes") return "u8";
  if (stringStartsWith(name, "Array<") || stringStartsWith(name, "Slice<")) {
    if (name.byteLength > 7 && name.byteAt(name.byteLength - 1) == 62) {
      const start: usize = 6;
      return name.copyBytes(start, name.byteLength - 1);
    }
  }
  let index = name.byteLength;
  while (index > 0) {
    index = index - 1;
    if (name.byteAt(index) == 91) return name.copyBytes(0, index);
  }
  return "";
}

function trimmedTypeSlice(in name: String, start: usize, end: usize): String {
  let first = start;
  let last = end;
  while (first < last && name.byteAt(first) == 32) {
    first = first + 1;
  }
  while (last > first && name.byteAt(last - 1) == 32) {
    last = last - 1;
  }
  return name.copyBytes(first, last);
}

// Validate a generic spelling and return only its base. Symbol lookup does not
// need to allocate every argument merely to resolve the declaration owner.
export function genericTypeBaseName(in name: String): Option<String> {
  let open = name.byteLength;
  let index: usize = 0;
  while (index < name.byteLength) {
    if (name.byteAt(index) == 60) {
      open = index;
      break;
    }
    index = index + 1;
  }
  if (open == name.byteLength || name.byteAt(name.byteLength - 1) != 62) {
    return Option<String>.none;
  }
  let angleDepth: usize = 1;
  let parenthesisDepth: usize = 0;
  let bracketDepth: usize = 0;
  let argumentStart = open + 1;
  index = argumentStart;
  while (index < name.byteLength) {
    const byte = name.byteAt(index);
    if (byte == 40) parenthesisDepth = parenthesisDepth + 1;
    else if (byte == 41 && parenthesisDepth > 0) {
      parenthesisDepth = parenthesisDepth - 1;
    } else if (byte == 91) bracketDepth = bracketDepth + 1;
    else if (byte == 93 && bracketDepth > 0) {
      bracketDepth = bracketDepth - 1;
    } else if (byte == 60) angleDepth = angleDepth + 1;
    else if (byte == 62 && (index == 0 || name.byteAt(index - 1) != 61)) {
      angleDepth = angleDepth - 1;
      if (angleDepth == 0) {
        if (index != name.byteLength - 1 || index == argumentStart) {
          return Option<String>.none;
        }
        return Option.some(trimmedTypeSlice(name, 0, open));
      }
    } else if (
      byte == 44
      && angleDepth == 1
      && parenthesisDepth == 0
      && bracketDepth == 0
    ) {
      if (index == argumentStart) return Option<String>.none;
      argumentStart = index + 1;
    }
    index = index + 1;
  }
  return Option<String>.none;
}

export function genericTypeShape(in name: String): Option<NativeGenericTypeShape> {
  let open = name.byteLength;
  let index: usize = 0;
  while (index < name.byteLength) {
    if (name.byteAt(index) == 60) {
      open = index;
      break;
    }
    index = index + 1;
  }
  if (open == name.byteLength || name.byteAt(name.byteLength - 1) != 62) {
    return Option<NativeGenericTypeShape>.none;
  }
  let arguments = Array<String>();
  let angleDepth: usize = 1;
  let parenthesisDepth: usize = 0;
  let bracketDepth: usize = 0;
  let argumentStart = open + 1;
  index = argumentStart;
  while (index < name.byteLength) {
    const byte = name.byteAt(index);
    if (byte == 40) parenthesisDepth = parenthesisDepth + 1;
    else if (byte == 41 && parenthesisDepth > 0) parenthesisDepth = parenthesisDepth - 1;
    else if (byte == 91) bracketDepth = bracketDepth + 1;
    else if (byte == 93 && bracketDepth > 0) bracketDepth = bracketDepth - 1;
    else if (byte == 60) angleDepth = angleDepth + 1;
    else if (byte == 62 && (index == 0 || name.byteAt(index - 1) != 61)) {
      angleDepth = angleDepth - 1;
      if (angleDepth == 0) {
        if (index != name.byteLength - 1 || index == argumentStart) {
          return Option<NativeGenericTypeShape>.none;
        }
        arguments.push(trimmedTypeSlice(name, argumentStart, index));
        return Option.some(NativeGenericTypeShape({
          base: trimmedTypeSlice(name, 0, open),
          arguments,
        }));
      }
    } else if (
      byte == 44
      && angleDepth == 1
      && parenthesisDepth == 0
      && bracketDepth == 0
    ) {
      if (index == argumentStart) return Option<NativeGenericTypeShape>.none;
      arguments.push(trimmedTypeSlice(name, argumentStart, index));
      argumentStart = index + 1;
    }
    index = index + 1;
  }
  return Option<NativeGenericTypeShape>.none;
}

export function fixedArrayShape(in name: String): Option<NativeFixedArrayShape> {
  if (name.byteLength < 4 || name.byteAt(name.byteLength - 1) != 93) {
    return Option<NativeFixedArrayShape>.none;
  }
  let index = name.byteLength - 1;
  while (index > 0) {
    index = index - 1;
    if (name.byteAt(index) == 91) {
      if (index == 0 || index + 1 == name.byteLength - 1) {
        return Option<NativeFixedArrayShape>.none;
      }
      let digit = index + 1;
      while (digit < name.byteLength - 1) {
        const byte = name.byteAt(digit);
        if (byte < 48 || byte > 57) {
          return Option<NativeFixedArrayShape>.none;
        }
        digit = digit + 1;
      }
      return Option.some(NativeFixedArrayShape({
        elementType: name.copyBytes(0, index),
        length: name.copyBytes(index + 1, name.byteLength - 1),
      }));
    }
  }
  return Option<NativeFixedArrayShape>.none;
}

export function isNullableTypeName(in name: String): boolean {
  if (name.byteLength < 7) return false;
  return name.copyBytes(name.byteLength - 7, name.byteLength) == " | null";
}

export function nullableTargetType(in name: String): String {
  if (!isNullableTypeName(name)) return "";
  return name.copyBytes(0, name.byteLength - 7);
}

export function nativeFunctionDisplayType(in typeName: String): String {
  const prefix = "__z_native_function:";
  if (!stringStartsWith(typeName, prefix)) return "";
  const borrowedPrefix = "__z_native_function:borrowed ";
  if (stringStartsWith(typeName, borrowedPrefix)) {
    return typeName.copyBytes(borrowedPrefix.byteLength, typeName.byteLength);
  }
  return typeName.copyBytes(prefix.byteLength, typeName.byteLength);
}

// The position of the first ` on thread.` in `text`, or its length.
function threadSuffixPosition(in text: String): usize {
  const suffix = " on thread.";
  let index: usize = 0;
  while (index + suffix.byteLength <= text.byteLength) {
    if (text.copyBytes(index, index + suffix.byteLength) == suffix) return index;
    index = index + 1;
  }
  return text.byteLength;
}

// A type as its source spells it. A canonical function type keeps its thread
// as a ` on thread.main` suffix; source writes `@thread(main)` in front of the
// function type it ends, whether the whole type or a parameter's.
export function threadAttributedTypeSpelling(in typeName: String): String {
  let text = copy typeName;
  let at = threadSuffixPosition(text);
  while (at < text.byteLength) {
    const threadStart = at + 11;
    let threadEnd = threadStart;
    while (threadEnd < text.byteLength) {
      const byte = text.byteAt(threadEnd);
      if (!((byte >= 97 && byte <= 122) || (byte >= 65 && byte <= 90))) break;
      threadEnd = threadEnd + 1;
    }
    // Back from the suffix to the start of its function type: an unmatched
    // `(`, `<`, or `[`, or a `,`, `:`, or `|` outside brackets. The `>` of
    // `=>` closes nothing.
    let start = at;
    let depth: usize = 0;
    while (start > 0) {
      const byte = text.byteAt(start - 1);
      if (byte == 41 || byte == 93 || (byte == 62 && !(start >= 2 && text.byteAt(start - 2) == 61))) {
        depth = depth + 1;
      } else if (byte == 40 || byte == 91 || byte == 60) {
        if (depth == 0) break;
        depth = depth - 1;
      } else if (depth == 0 && (byte == 44 || byte == 58 || byte == 124)) {
        break;
      }
      start = start - 1;
    }
    while (start < at && text.byteAt(start) == 32) {
      start = start + 1;
    }
    text = `${text.copyBytes(0, start)}@thread(${text.copyBytes(threadStart, threadEnd)}) ${text.copyBytes(start, at)}${text.copyBytes(threadEnd, text.byteLength)}`;
    at = threadSuffixPosition(text);
  }
  return text;
}

function appendNativeFunctionParameter(
  in functionType: String,
  start: usize,
  end: usize,
  inout parameterModes: Array<String>,
  inout parameterTypes: Array<String>
): boolean {
  const parameter = trimmedTypeSlice(functionType, start, end);
  if (parameter.byteLength == 0) return false;
  let mode = "value";
  let nameStart: usize = 0;
  if (stringStartsWith(parameter, "inout ")) {
    mode = "inout";
    nameStart = 6;
  } else if (stringStartsWith(parameter, "out ")) {
    mode = "out";
    nameStart = 4;
  } else if (stringStartsWith(parameter, "in ")) {
    mode = "in";
    nameStart = 3;
  }
  let colon = parameter.byteLength;
  let index = nameStart;
  while (index < parameter.byteLength) {
    if (parameter.byteAt(index) == 58) {
      colon = index;
      break;
    }
    index = index + 1;
  }
  if (colon == parameter.byteLength || colon + 1 >= parameter.byteLength) return false;
  const parameterLength = parameter.byteLength;
  const typeName = trimmedTypeSlice(parameter, colon + 1, parameterLength);
  if (typeName.byteLength == 0) return false;
  parameterModes.push(mode);
  parameterTypes.push(typeName);
  return true;
}

export function nativeFunctionSignature(
  in typeName: String
): Option<ModuleFunctionSignature> {
  let functionType = nativeFunctionDisplayType(typeName);
  if (
    functionType.byteLength == 0
    && (
      (typeName.byteLength > 0 && typeName.byteAt(0) == 40)
      || stringStartsWith(typeName, "async (")
    )
  ) functionType = typeName.copyBytes(0, typeName.byteLength);
  let asynchronous = false;
  if (stringStartsWith(functionType, "async ")) {
    asynchronous = true;
    functionType = functionType.copyBytes(6, functionType.byteLength);
  }
  if (functionType.byteLength < 6 || functionType.byteAt(0) != 40) {
    return Option<ModuleFunctionSignature>.none;
  }
  let close = functionType.byteLength;
  let depth: usize = 0;
  let index: usize = 0;
  while (index < functionType.byteLength) {
    const byte = functionType.byteAt(index);
    if (byte == 40) depth = depth + 1;
    else if (byte == 41) {
      if (depth == 0) return Option<ModuleFunctionSignature>.none;
      depth = depth - 1;
      if (depth == 0) {
        close = index;
        break;
      }
    }
    index = index + 1;
  }
  if (
    close == functionType.byteLength
    || close + 4 > functionType.byteLength
    || functionType.copyBytes(close, close + 4) != ") =>"
  ) return Option<ModuleFunctionSignature>.none;
  let parameterModes = Array<String>();
  let parameterTypes = Array<String>();
  let parameterStart: usize = 1;
  let parenthesisDepth: usize = 0;
  let angleDepth: usize = 0;
  let bracketDepth: usize = 0;
  index = 1;
  while (index <= close) {
    let separator = index == close;
    if (!separator) {
      const byte = functionType.byteAt(index);
      if (byte == 40) parenthesisDepth = parenthesisDepth + 1;
      else if (byte == 41 && parenthesisDepth > 0) parenthesisDepth = parenthesisDepth - 1;
      else if (byte == 60) angleDepth = angleDepth + 1;
      else if (byte == 62 && angleDepth > 0) angleDepth = angleDepth - 1;
      else if (byte == 91) bracketDepth = bracketDepth + 1;
      else if (byte == 93 && bracketDepth > 0) bracketDepth = bracketDepth - 1;
      else if (
        byte == 44
        && parenthesisDepth == 0
        && angleDepth == 0
        && bracketDepth == 0
      ) separator = true;
    }
    if (separator) {
      if (index > parameterStart) {
        if (!appendNativeFunctionParameter(
          functionType,
          parameterStart,
          index,
          inout parameterModes,
          inout parameterTypes
        )) return Option<ModuleFunctionSignature>.none;
      }
      parameterStart = index + 1;
    }
    index = index + 1;
  }
  let functionTypeLength = functionType.byteLength;
  let threadContract = "";
  const anyThreadSuffix = " on thread.any";
  const mainThreadSuffix = " on thread.main";
  if (
    functionTypeLength >= anyThreadSuffix.byteLength
    && functionType.copyBytes(
      functionTypeLength - anyThreadSuffix.byteLength,
      functionTypeLength
    ) == anyThreadSuffix
  ) {
    threadContract = "thread.any";
    functionTypeLength = functionTypeLength - anyThreadSuffix.byteLength;
  } else if (
    functionTypeLength >= mainThreadSuffix.byteLength
    && functionType.copyBytes(
      functionTypeLength - mainThreadSuffix.byteLength,
      functionTypeLength
    ) == mainThreadSuffix
  ) {
    threadContract = "thread.main";
    functionTypeLength = functionTypeLength - mainThreadSuffix.byteLength;
  }
  let throwsAt = functionTypeLength;
  let returnParenthesisDepth: usize = 0;
  let returnAngleDepth: usize = 0;
  let returnBracketDepth: usize = 0;
  index = close + 4;
  while (index + 8 <= functionTypeLength) {
    const byte = functionType.byteAt(index);
    if (byte == 40) returnParenthesisDepth = returnParenthesisDepth + 1;
    else if (byte == 41 && returnParenthesisDepth > 0) {
      returnParenthesisDepth = returnParenthesisDepth - 1;
    } else if (byte == 60) returnAngleDepth = returnAngleDepth + 1;
    else if (byte == 62 && returnAngleDepth > 0) {
      returnAngleDepth = returnAngleDepth - 1;
    } else if (byte == 91) returnBracketDepth = returnBracketDepth + 1;
    else if (byte == 93 && returnBracketDepth > 0) {
      returnBracketDepth = returnBracketDepth - 1;
    }
    if (
      returnParenthesisDepth == 0
      && returnAngleDepth == 0
      && returnBracketDepth == 0
      && functionType.copyBytes(index, index + 8) == " throws "
    ) {
      throwsAt = index;
      break;
    }
    index = index + 1;
  }
  const returnType = trimmedTypeSlice(functionType, close + 4, throwsAt);
  if (returnType.byteLength == 0) return Option<ModuleFunctionSignature>.none;
  let errorType = "";
  if (throwsAt < functionTypeLength) {
    errorType = trimmedTypeSlice(functionType, throwsAt + 8, functionTypeLength);
    if (errorType.byteLength == 0) {
      return Option<ModuleFunctionSignature>.none;
    }
  }
  return Option.some(ModuleFunctionSignature({
    borrowedEnvironment: stringStartsWith(typeName, "__z_native_function:borrowed "),
    asynchronous,
    executorAffinity: "",
    threadContract,
    typeParameters: Array<String>(),
    typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
    parameterModes,
    parameterTypes,
    viewParameter: Option<usize>.none,
    invalidatesParameters: Array<usize>(),
    invalidatesLifetimes: Array<String>(),
    returnType,
    errorType,
  }));
}
