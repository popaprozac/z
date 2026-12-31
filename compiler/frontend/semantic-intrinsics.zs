import { parameterizedTypeName } from "./semantic-generic-inference.zs";
import { aggregateFieldShape } from "./semantic-member-lookups.zs";
import { transparentTypeName } from "./semantic-type-identities.zs";
import { typeHasCleanup } from "./semantic-type-ownership.zs";
import {
  arrayElementType,
  fixedArrayShape,
  genericTypeShape,
  isIntegerTypeName,
  isVectorTypeName,
  nativeFunctionSignature,
  nativeFunctionTypeName,
  stringStartsWith,
  vectorElementType,
} from "./semantic-type-shapes.zs";
import {
  ModuleFunctionSignature,
  ModuleTypeParameterConstraint,
  ResolvedModule,
} from "./semantic-model.zs";

export function numberLiteralType(in value: String): String {
  let index: usize = 0;
  while (index < value.byteLength) {
    const byte = value.byteAt(index);
    if (byte == 46 || byte == 69 || byte == 101) return "f64";
    index = index + 1;
  }
  return "i32";
}

export function sourceCollectionTypeName(in name: String): String {
  const arrayPrefix = "__z_Array_";
  if (
    stringStartsWith(name, arrayPrefix)
    && name.byteLength > arrayPrefix.byteLength
  ) {
    const elementType = name.copyBytes(
      arrayPrefix.byteLength,
      name.byteLength
    );
    return `Array<${elementType}>`;
  }
  const setPrefix = "__z_Set_";
  if (
    stringStartsWith(name, setPrefix)
    && name.byteLength > setPrefix.byteLength
  ) {
    const elementType = name.copyBytes(
      setPrefix.byteLength,
      name.byteLength
    );
    return `Set<${elementType}>`;
  }
  const mapPrefix = "__z_Map_";
  if (
    stringStartsWith(name, mapPrefix)
    && name.byteLength > mapPrefix.byteLength + 2
  ) {
    let index = mapPrefix.byteLength;
    let keyLength: usize = 0;
    let sawDigit = false;
    while (index < name.byteLength && name.byteAt(index) != 95) {
      const byte = name.byteAt(index);
      if (byte < 48 || byte > 57) {
        return name.copyBytes(0, name.byteLength);
      }
      sawDigit = true;
      keyLength = keyLength * 10 + usize(byte - 48);
      index = index + 1;
    }
    const keyStart = index + 1;
    const keyEnd = keyStart + keyLength;
    if (
      !sawDigit
      || index >= name.byteLength
      || keyEnd >= name.byteLength
    ) return name.copyBytes(0, name.byteLength);
    const keyType = name.copyBytes(keyStart, keyEnd);
    const valueType = name.copyBytes(keyEnd, name.byteLength);
    return `Map<${keyType}, ${valueType}>`;
  }
  return name.copyBytes(0, name.byteLength);
}

export function iterationElementType(in name: String): String {
  if (stringStartsWith(name, "readonly ") && name.byteLength > 9) {
    const target = name.copyBytes(9, name.byteLength);
    return iterationElementType(target);
  }
  if (stringStartsWith(name, "view ") && name.byteLength > 5) {
    const target = name.copyBytes(5, name.byteLength);
    return iterationElementType(target);
  }
  match (genericTypeShape(name)) {
    some(generic) => {
      if (
        (
          generic.base == "Array"
          || generic.base == "Slice"
          || generic.base == "Set"
          || generic.base == "Iterator"
          || generic.base == "Generator"
          || generic.base == "AsyncGenerator"
        )
        && generic.arguments.length == 1
      ) return generic.arguments[0].copyBytes(
        0,
        generic.arguments[0].byteLength
      );
      // A throwing generator's handle spells its completion and error:
      // `AsyncGenerator<T, void, E>` still yields T.
      if ((generic.base == "Generator" || generic.base == "AsyncGenerator")
        && generic.arguments.length == 3 && generic.arguments[1] == "void") {
        return generic.arguments[0].copyBytes(0, generic.arguments[0].byteLength);
      }
      if (generic.base == "Map" && generic.arguments.length == 2) {
        return `Map.Entry<${generic.arguments[0]}, ${generic.arguments[1]}>`;
      }
    }
    none => {}
  }
  return arrayElementType(name);
}

// Stored collection elements keep their owner's storage. Iterators and
// generators instead yield owned values; an immutable binding alone does not
// make that yielded ARC identity read-only.
export function iterationBindingIsBorrowed(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in iterableType: String,
  in bindingType: String,
  destructured: boolean
): boolean {
  if (stringStartsWith(iterableType, "readonly ")) {
    const target = iterableType.copyBytes(9, iterableType.byteLength);
    return iterationBindingIsBorrowed(modules, moduleIndex, target, bindingType, destructured);
  }
  if (stringStartsWith(iterableType, "view ")) {
    const target = iterableType.copyBytes(5, iterableType.byteLength);
    return iterationBindingIsBorrowed(modules, moduleIndex, target, bindingType, destructured);
  }
  const transparent = transparentTypeName(modules, moduleIndex, iterableType);
  const collection = sourceCollectionTypeName(transparent);
  if (collection != iterableType) {
    return iterationBindingIsBorrowed(modules, moduleIndex, collection, bindingType, destructured);
  }
  match (genericTypeShape(collection)) {
    some(generic) => {
      if (generic.base == "Map" || generic.base == "Set") {
        if (!destructured) return true;
      } else if (generic.base != "Array" && generic.base != "Slice") {
        return false;
      }
    }
    none => {
      const element = arrayElementType(collection);
      if (element.byteLength == 0) return false;
    }
  }
  const visiting = Array<String>();
  return typeHasCleanup(modules, moduleIndex, bindingType, visiting);
}

export function iterationObjectFieldType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in iterableType: String,
  in fieldName: String
): String {
  if (stringStartsWith(iterableType, "readonly ") && iterableType.byteLength > 9) {
    const target = iterableType.copyBytes(9, iterableType.byteLength);
    return iterationObjectFieldType(modules, moduleIndex, target, fieldName);
  }
  if (
    stringStartsWith(iterableType, "view ")
    && iterableType.byteLength > 5
  ) {
    const target = iterableType.copyBytes(5, iterableType.byteLength);
    return iterationObjectFieldType(
      modules,
      moduleIndex,
      target,
      fieldName
    );
  }
  match (genericTypeShape(iterableType)) {
    some(generic) => {
      if (generic.base == "Map" && generic.arguments.length == 2) {
        if (fieldName == "key") {
          return generic.arguments[0].copyBytes(
            0,
            generic.arguments[0].byteLength
          );
        }
        if (fieldName == "value") {
          return generic.arguments[1].copyBytes(
            0,
            generic.arguments[1].byteLength
          );
        }
        return "";
      }
    }
    none => {}
  }
  const elementType = iterationElementType(iterableType);
  return match (
    aggregateFieldShape(modules, moduleIndex, elementType, fieldName)
  ) {
    some(field) => field.typeName.copyBytes(0, field.typeName.byteLength);
    none => "";
  };
}

export function throwingGeneratorHandleType(
  in returnType: String,
  in errorType: String
): Option<String> {
  return match (genericTypeShape(returnType)) {
    some(generator) => {
      if (
        generator.base != "Generator"
        && generator.base != "AsyncGenerator"
      ) return Option<String>.none;
      let arguments = Array<String>();
      for (const argument of generator.arguments) {
        arguments.push(argument.copyBytes(0, argument.byteLength));
      }
      if (arguments.length == 1) arguments.push("void");
      if (arguments.length == 2) {
        arguments.push(errorType.copyBytes(0, errorType.byteLength));
      }
      return Option.some(parameterizedTypeName(generator.base, arguments));
    }
    none => Option<String>.none;
  };
}

// Readonly/view wrappers restrict access, not the scalar type of a length read.
// Share this classification with the standalone native lowerability gate.
export function collectionHasCapacity(in ownerType: String): boolean {
  if (stringStartsWith(ownerType, "readonly ")) {
    const target = ownerType.copyBytes(9, ownerType.byteLength);
    return collectionHasCapacity(target);
  }
  const source = sourceCollectionTypeName(ownerType);
  return match (genericTypeShape(source)) {
    some(generic) => generic.base == "Array" && generic.arguments.length == 1;
    none => false;
  };
}

export function collectionHasLength(in ownerType: String): boolean {
  if (stringStartsWith(ownerType, "view ") && ownerType.byteLength > 5) {
    const target = ownerType.copyBytes(5, ownerType.byteLength);
    return collectionHasLength(target);
  }
  if (stringStartsWith(ownerType, "readonly ") && ownerType.byteLength > 9) {
    const target = ownerType.copyBytes(9, ownerType.byteLength);
    return collectionHasLength(target);
  }
  const sourceType = sourceCollectionTypeName(ownerType);
  return match (genericTypeShape(sourceType)) {
    some(generic) => ((generic.base == "Array" || generic.base == "Slice" || generic.base == "Set")
        && generic.arguments.length == 1)
      || (generic.base == "Map" && generic.arguments.length == 2);
    none => false;
  };
}

export function numericBitsType(in valueType: String): String {
  if (valueType == "i8") return "u8";
  if (valueType == "i16") return "u16";
  if (valueType == "i32" || valueType == "f32") return "u32";
  if (valueType == "i64" || valueType == "f64") return "u64";
  if (valueType == "isize") return "usize";
  return "";
}

export function numericBitsSignature(in valueType: String, fromBits: boolean): ModuleFunctionSignature {
  const bitsType = numericBitsType(valueType);
  let parameterModes = Array<String>();
  let parameterTypes = Array<String>();
  if (fromBits) {
    parameterModes.push("value");
    parameterTypes.push(copy bitsType);
  }
  return ModuleFunctionSignature({
    asynchronous: false,
    executorAffinity: "",
    threadContract: "",
    typeParameters: Array<String>(),
    typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
    parameterModes,
    parameterTypes,
    viewParameter: Option<usize>.none,
    invalidatesParameters: Array<usize>(),
    invalidatesLifetimes: Array<String>(),
    returnType: fromBits ? valueType.copyBytes(0, valueType.byteLength) : bitsType,
    errorType: "",
  });
}

// `usize.addressOf(in handle)`: one borrowed native pointer in, its address out.
export function nativeHandleAddressSignature(in handleType: String): ModuleFunctionSignature {
  return ModuleFunctionSignature({
    asynchronous: false,
    executorAffinity: "",
    threadContract: "",
    typeParameters: Array<String>(),
    typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
    parameterModes: Array<String>("in"),
    parameterTypes: Array<String>(copy handleType),
    viewParameter: Option<usize>.none,
    invalidatesParameters: Array<usize>(),
    invalidatesLifetimes: Array<String>(),
    returnType: "usize",
    errorType: "",
  });
}

function vectorSignature(
  in parameterModes: Array<String>, in parameterTypes: Array<String>, in returnType: String
): Option<ModuleFunctionSignature> {
  return Option.some(ModuleFunctionSignature({
    asynchronous: false,
    executorAffinity: "",
    threadContract: "",
    typeParameters: Array<String>(),
    typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
    parameterModes: copy parameterModes,
    parameterTypes: copy parameterTypes,
    viewParameter: Option<usize>.none,
    invalidatesParameters: Array<usize>(),
    invalidatesLifetimes: Array<String>(),
    returnType: copy returnType,
    errorType: "",
  }));
}

// What is called on a std/simd vector type: `Vector<f32, 4>.load(values, i)`.
export function vectorStaticSignature(in vector: String, in methodName: String): Option<ModuleFunctionSignature> {
  const element = vectorElementType(vector);
  if (element.byteLength == 0 || element == "boolean") return Option<ModuleFunctionSignature>.none;
  if (methodName == "load") {
    const modes = Array<String>("value", "value");
    const types = Array<String>(`Slice<${element}>`, "usize");
    return vectorSignature(modes, types, vector);
  }
  if (methodName != "fill") return Option<ModuleFunctionSignature>.none;
  const modes = Array<String>("value");
  const types = Array<String>(copy element);
  return vectorSignature(modes, types, vector);
}

// What is called on a vector itself. A mask's `select` takes its type from
// its arguments, so the call is checked where it is made.
function vectorMethodSignature(in vector: String, in methodName: String): Option<ModuleFunctionSignature> {
  const element = vectorElementType(vector);
  const none = Array<String>();
  if (element == "boolean") {
    if (methodName != "any" && methodName != "all") return Option<ModuleFunctionSignature>.none;
    return vectorSignature(none, none, element);
  }
  if (methodName == "sum") return vectorSignature(none, none, element);
  if (methodName == "store") {
    const modes = Array<String>("inout", "value");
    const types = Array<String>(`Slice<${element}>`, "usize");
    return vectorSignature(modes, types, "void");
  }
  const wraps = methodName == "wrappingAdd" || methodName == "wrappingSubtract" || methodName == "wrappingMultiply";
  if (!wraps || !isIntegerTypeName(element)) return Option<ModuleFunctionSignature>.none;
  const modes = Array<String>("value");
  const types = Array<String>(copy vector);
  return vectorSignature(modes, types, vector);
}

// What each search method of a String gives, or "" for any other name.
function stringSearchResult(in methodName: String): String {
  if (methodName == "contains") return "boolean";
  if (methodName == "byteIndexOf" || methodName == "lastByteIndexOf" || methodName == "utf16IndexOf") return "Option<usize>";
  if (methodName == "split") return "Array<String>";
  return "";
}

// `text.byteToUtf16(byte, start)` and `text.utf16ToByte(units, start)`. A call
// that leaves `start` off counts from the beginning of the text.
function textOffsetSignature(in methodName: String): ModuleFunctionSignature {
  const toUtf16 = methodName == "byteToUtf16";
  let signature = plainSignature(
    Array<String>(), Array<String>("value", "value"), Array<String>("usize", "usize")
  );
  signature.parameterNames = Array<String>(toUtf16 ? "byte" : "units", "start");
  signature.defaultedParameters = 1;
  signature.returnType = toUtf16 ? "usize" : "Option<usize>";
  return move signature;
}

export function collectionMethodSignature(
  in ownerType: String,
  in methodName: String
): Option<ModuleFunctionSignature> {
  if (
    stringStartsWith(ownerType, "view ")
    && ownerType.byteLength > 5
  ) {
    const target = ownerType.copyBytes(5, ownerType.byteLength);
    return collectionMethodSignature(target, methodName);
  }
  const sourceOwnerType = sourceCollectionTypeName(in ownerType);
  if (sourceOwnerType != ownerType) {
    return collectionMethodSignature(sourceOwnerType, methodName);
  }
  if (isVectorTypeName(ownerType)) return vectorMethodSignature(ownerType, methodName);
  if (methodName == "toBits") {
    const bitsType = numericBitsType(ownerType);
    if (bitsType.byteLength > 0) return Option.some(numericBitsSignature(ownerType, false));
  }
  let collectionOwnerType = ownerType.copyBytes(0, ownerType.byteLength);
  let readonlyCollection = false;
  if (
    stringStartsWith(collectionOwnerType, "readonly ")
    && collectionOwnerType.byteLength > 9
  ) {
    readonlyCollection = true;
    collectionOwnerType = collectionOwnerType.copyBytes(
      9,
      collectionOwnerType.byteLength
    );
  }
  if (ownerType == "fs.Lock" && methodName == "unlock") {
    return Option.some(ModuleFunctionSignature({
      asynchronous: false,
      executorAffinity: "",
      threadContract: "",
      typeParameters: Array<String>(),
      typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
      parameterModes: Array<String>(),
      parameterTypes: Array<String>(),
      viewParameter: Option<usize>.none,
      invalidatesParameters: Array<usize>(),
      invalidatesLifetimes: Array<String>(),
      returnType: "void",
      errorType: "",
    }));
  }
  if (
    isIntegerTypeName(ownerType)
    && (
      methodName == "wrappingAdd"
      || methodName == "wrappingSubtract"
      || methodName == "wrappingMultiply"
      || methodName == "saturatingAdd"
      || methodName == "saturatingSubtract"
      || methodName == "saturatingMultiply"
      || methodName == "wrappingShiftLeft"
    )
  ) {
    let parameterModes = Array<String>();
    parameterModes.push("value");
    let parameterTypes = Array<String>();
    parameterTypes.push(methodName == "wrappingShiftLeft" ? "usize" : ownerType.copyBytes(0, ownerType.byteLength));
    return Option.some(ModuleFunctionSignature({
      asynchronous: false,
      executorAffinity: "",
      threadContract: "",
      typeParameters: Array<String>(),
      typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
      parameterModes,
      parameterTypes,
      viewParameter: Option<usize>.none,
      invalidatesParameters: Array<usize>(),
      invalidatesLifetimes: Array<String>(),
      returnType: ownerType.copyBytes(0, ownerType.byteLength),
      errorType: "",
    }));
  }
  if (ownerType == "String" || ownerType == "TextBuffer") {
    const searchResult = stringSearchResult(methodName);
    let parameterModes = Array<String>();
    let parameterTypes = Array<String>();
    let returnType = "";
    if (ownerType == "String" && methodName == "byteAt") {
      parameterModes.push("value");
      parameterTypes.push("usize");
      returnType = "u8";
    } else if (ownerType == "String" && (methodName == "copyBytes" || methodName == "viewBytes")) {
      parameterModes.push("value");
      parameterTypes.push("usize");
      parameterModes.push("value");
      parameterTypes.push("usize");
      returnType = methodName == "copyBytes" ? "String" : "view String";
    } else if (ownerType == "String" && (methodName == "byteToUtf16" || methodName == "utf16ToByte")) {
      return Option.some(textOffsetSignature(methodName));
    } else if (ownerType == "String" && (methodName == "startsWith" || methodName == "endsWith")) {
      parameterModes.push("in");
      parameterTypes.push("String");
      returnType = "boolean";
    } else if (ownerType == "String" && searchResult.byteLength > 0) {
      parameterModes.push("in");
      parameterTypes.push("String");
      returnType = copy searchResult;
    } else if (ownerType == "TextBuffer" && methodName == "append") {
      parameterModes.push("in");
      parameterTypes.push("String");
      returnType = "void";
    } else if (ownerType == "TextBuffer" && methodName == "appendBytes") {
      parameterModes.push("in");
      parameterTypes.push("String");
      parameterModes.push("value");
      parameterTypes.push("usize");
      parameterModes.push("value");
      parameterTypes.push("usize");
      returnType = "void";
    } else if (ownerType == "TextBuffer" && methodName == "appendAscii") {
      parameterModes.push("value");
      parameterTypes.push("u8");
      returnType = "void";
    } else if (
      ownerType == "TextBuffer"
      && methodName == "appendCodePoint"
    ) {
      parameterModes.push("value");
      parameterTypes.push("u32");
      returnType = "void";
    } else if (ownerType == "TextBuffer" && methodName == "finish") {
      returnType = "String";
    }
    if (returnType.byteLength == 0) {
      return Option<ModuleFunctionSignature>.none;
    }
    return Option.some(ModuleFunctionSignature({
      asynchronous: false,
      executorAffinity: "",
      threadContract: "",
      typeParameters: Array<String>(),
      typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
      parameterModes,
      parameterTypes,
      viewParameter: Option<usize>.none,
      invalidatesParameters: Array<usize>(),
      invalidatesLifetimes: Array<String>(),
      returnType,
      errorType: "",
    }));
  }
  if (ownerType == "Arena") {
    let parameterModes = Array<String>();
    let parameterTypes = Array<String>();
    if (methodName == "reset") {
      return Option.some(ModuleFunctionSignature({
        asynchronous: false,
        executorAffinity: "",
        threadContract: "",
        typeParameters: Array<String>(),
        typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
        parameterModes,
        parameterTypes,
        viewParameter: Option<usize>.none,
        invalidatesParameters: Array<usize>(),
        invalidatesLifetimes: Array<String>(),
        returnType: "void",
        errorType: "",
      }));
    }
  }
  if (methodName == "uncheckedAt" || methodName == "uncheckedSet") {
    // An element access whose bounds the program established, inside
    // `unsafe`: checked in a debug build, trusted in a release build.
    let accessElement = "";
    match (fixedArrayShape(collectionOwnerType)) {
      some(shape) => accessElement = copy shape.elementType;
      none => match (genericTypeShape(collectionOwnerType)) {
        some(shape) => {
          if ((shape.base == "Array" || shape.base == "Slice") && shape.arguments.length == 1) {
            accessElement = copy shape.arguments[0];
          }
        }
        none => {}
      }
    }
    if (accessElement.byteLength > 0) {
      let accessModes = Array<String>();
      accessModes.push("value");
      let accessTypes = Array<String>();
      accessTypes.push("usize");
      if (methodName == "uncheckedSet") {
        accessModes.push("value");
        accessTypes.push(copy accessElement);
      }
      return Option.some(ModuleFunctionSignature({
        asynchronous: false,
        executorAffinity: "",
        threadContract: "",
        typeParameters: Array<String>(),
        typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
        parameterModes: accessModes,
        parameterTypes: accessTypes,
        viewParameter: Option<usize>.none,
        invalidatesParameters: Array<usize>(),
        invalidatesLifetimes: Array<String>(),
        returnType: methodName == "uncheckedAt" ? accessElement : "void",
        errorType: "",
      }));
    }
  }
  if (methodName == "slice") {
    // `values.slice(start, end)`: a Slice of fixed, growable, or Slice
    // storage, borrowed for one call.
    let rangeElement = "";
    match (fixedArrayShape(collectionOwnerType)) {
      some(shape) => rangeElement = copy shape.elementType;
      none => match (genericTypeShape(collectionOwnerType)) {
        some(shape) => {
          if ((shape.base == "Array" || shape.base == "Slice") && shape.arguments.length == 1) {
            rangeElement = copy shape.arguments[0];
          }
        }
        none => {}
      }
    }
    if (rangeElement.byteLength > 0) {
      let rangeModes = Array<String>();
      rangeModes.push("value");
      rangeModes.push("value");
      let rangeTypes = Array<String>();
      rangeTypes.push("usize");
      rangeTypes.push("usize");
      return Option.some(ModuleFunctionSignature({
        asynchronous: false,
        executorAffinity: "",
        threadContract: "",
        typeParameters: Array<String>(),
        typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
        parameterModes: rangeModes,
        parameterTypes: rangeTypes,
        viewParameter: Option<usize>.none,
        invalidatesParameters: Array<usize>(),
        invalidatesLifetimes: Array<String>(),
        returnType: `Slice<${rangeElement}>`,
        errorType: "",
      }));
    }
  }
  const generic = match (genericTypeShape(collectionOwnerType)) {
    some(generic) => generic;
    none => return Option<ModuleFunctionSignature>.none;
  };
  let parameterModes = Array<String>();
  let parameterTypes = Array<String>();
  let returnType = "";
  let errorType = "";
  if (generic.base == "Once" && generic.arguments.length == 1) {
    const [valueTypeView] = view generic.arguments;
    const valueType = valueTypeView.copyBytes(
      0,
      valueTypeView.byteLength
    );
    let executorAffinity = "";
    if (methodName == "initialize") {
      parameterModes.push("move");
      parameterTypes.push(valueType.copyBytes(0, valueType.byteLength));
      returnType = `OnceLifetime<${valueType}>`;
      executorAffinity = "thread.main";
    } else if (methodName == "get") {
      returnType = valueType;
    } else if (methodName == "state") {
      returnType = "OnceState";
    }
    if (returnType.byteLength > 0) {
      return Option.some(ModuleFunctionSignature({
        asynchronous: false,
        executorAffinity,
        threadContract: "",
        typeParameters: Array<String>(),
        typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
        parameterModes,
        parameterTypes,
        viewParameter: Option<usize>.none,
        invalidatesParameters: Array<usize>(),
        invalidatesLifetimes: Array<String>(),
        returnType,
        errorType: "",
      }));
    }
  } else if (generic.base == "Array" && generic.arguments.length == 1) {
    const elementType = generic.arguments[0].copyBytes(
      0,
      generic.arguments[0].byteLength
    );
    if (!readonlyCollection && methodName == "push") {
      parameterModes.push("value");
      parameterTypes.push(elementType);
      returnType = "void";
    } else if (!readonlyCollection && methodName == "clear") {
      returnType = "void";
    } else if (!readonlyCollection && methodName == "reserveCapacity") {
      parameterModes.push("value");
      parameterTypes.push("usize");
      returnType = "void";
    } else if (!readonlyCollection && methodName == "append") {
      parameterModes.push("value");
      parameterTypes.push(`Slice<${elementType}>`);
      returnType = "void";
    } else if (!readonlyCollection && methodName == "appendRepeated") {
      parameterModes.push("value");
      parameterTypes.push(elementType);
      parameterModes.push("value");
      parameterTypes.push("usize");
      returnType = "void";
    } else if (!readonlyCollection && methodName == "copyWithin") {
      parameterModes.push("value");
      parameterTypes.push("usize");
      parameterModes.push("value");
      parameterTypes.push("usize");
      parameterModes.push("value");
      parameterTypes.push("usize");
      returnType = "void";
    } else if (!readonlyCollection && methodName == "pop") {
      returnType = `Option<${elementType}>`;
    } else if (!readonlyCollection && methodName == "freeze") {
      returnType = `readonly ${collectionOwnerType}`;
    }
  } else if (generic.base == "Map" && generic.arguments.length == 2) {
    const keyType = generic.arguments[0].copyBytes(
      0,
      generic.arguments[0].byteLength
    );
    const valueType = generic.arguments[1].copyBytes(
      0,
      generic.arguments[1].byteLength
    );
    if (methodName == "has") {
      parameterModes.push("in");
      parameterTypes.push(keyType.copyBytes(0, keyType.byteLength));
      returnType = "boolean";
    } else if (methodName == "get") {
      parameterModes.push("in");
      parameterTypes.push(keyType.copyBytes(0, keyType.byteLength));
      let functionValue = false;
      match (nativeFunctionSignature(valueType)) {
        some(_) => functionValue = true;
        none => {}
      }
      if (functionValue) returnType = `Option<${valueType}>`;
      else returnType = `Option<view ${valueType}>`;
    } else if (!readonlyCollection && methodName == "set") {
      parameterModes.push("value");
      parameterTypes.push(keyType.copyBytes(0, keyType.byteLength));
      parameterModes.push("value");
      parameterTypes.push(valueType.copyBytes(0, valueType.byteLength));
      returnType = "void";
    } else if (!readonlyCollection && methodName == "update") {
      return Option.some(mapUpdateSignature(keyType, valueType));
    } else if (!readonlyCollection && methodName == "remove") {
      parameterModes.push("in");
      parameterTypes.push(keyType.copyBytes(0, keyType.byteLength));
      returnType = `Option<${valueType}>`;
    } else if (!readonlyCollection && methodName == "delete") {
      parameterModes.push("in");
      parameterTypes.push(keyType.copyBytes(0, keyType.byteLength));
      returnType = "boolean";
    } else if (!readonlyCollection && methodName == "clear") {
      returnType = "void";
    } else if (!readonlyCollection && methodName == "freeze") {
      returnType = `readonly ${collectionOwnerType}`;
    }
  } else if (generic.base == "Set" && generic.arguments.length == 1) {
    const elementType = generic.arguments[0].copyBytes(
      0,
      generic.arguments[0].byteLength
    );
    if (methodName == "has") {
      parameterModes.push("in");
      parameterTypes.push(elementType.copyBytes(0, elementType.byteLength));
      returnType = "boolean";
    } else if (!readonlyCollection && methodName == "add") {
      parameterModes.push("value");
      parameterTypes.push(elementType.copyBytes(0, elementType.byteLength));
      returnType = "boolean";
    } else if (!readonlyCollection && methodName == "remove") {
      parameterModes.push("in");
      parameterTypes.push(elementType.copyBytes(0, elementType.byteLength));
      returnType = `Option<${elementType}>`;
    } else if (!readonlyCollection && methodName == "delete") {
      parameterModes.push("in");
      parameterTypes.push(elementType.copyBytes(0, elementType.byteLength));
      returnType = "boolean";
    } else if (!readonlyCollection && methodName == "clear") {
      returnType = "void";
    } else if (!readonlyCollection && methodName == "freeze") {
      returnType = `readonly ${collectionOwnerType}`;
    }
  } else if (
    generic.base == "Weak"
    && generic.arguments.length == 1
    && methodName == "upgrade"
  ) {
    returnType = generic.arguments[0].copyBytes(
      0,
      generic.arguments[0].byteLength
    );
    errorType = "WeakExpired";
  } else if (
    (
      generic.base == "Generator"
      || generic.base == "AsyncGenerator"
    )
    && (
      generic.arguments.length == 1
      || generic.arguments.length == 2
      || generic.arguments.length == 3
    )
    && methodName == "next"
  ) {
    const elementType = generic.arguments[0].copyBytes(
      0,
      generic.arguments[0].byteLength
    );
    if (generic.arguments.length == 1 || generic.arguments[1] == "void") {
      returnType = `Option<${elementType}>`;
    } else {
      returnType = `GeneratorStep<${elementType}, ${generic.arguments[1]}>`;
    }
    if (generic.arguments.length == 3) {
      errorType = generic.arguments[2].copyBytes(
        0,
        generic.arguments[2].byteLength
      );
    }
    return Option.some(ModuleFunctionSignature({
      asynchronous: generic.base == "AsyncGenerator",
      executorAffinity: "",
      threadContract: "",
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
  if (returnType.byteLength == 0) {
    return Option<ModuleFunctionSignature>.none;
  }
  return Option.some(ModuleFunctionSignature({
    asynchronous: false,
    executorAffinity: "",
    threadContract: "",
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

// `counts.update(word, 0, (inout n): void => { n = n + 1; })`. The closure
// chooses the result type, and whether it only reads the value.
function mapUpdateSignature(in keyType: String, in valueType: String): ModuleFunctionSignature {
  const change = plainSignature(Array<String>(), Array<String>("inout"), Array<String>(copy valueType));
  let signature = plainSignature(
    Array<String>("R"),
    Array<String>("in", "value", "value"),
    Array<String>(copy keyType, copy valueType, nativeFunctionTypeName(change))
  );
  signature.parameterNames = Array<String>("key", "start", "change");
  return move signature;
}

// The signature of a function that returns an `R`.
function plainSignature(
  typeParameters: Array<String>, parameterModes: Array<String>, parameterTypes: Array<String>
): ModuleFunctionSignature {
  return ModuleFunctionSignature({
    asynchronous: false,
    executorAffinity: "",
    threadContract: "",
    typeParameters: move typeParameters,
    typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
    parameterModes: move parameterModes,
    parameterTypes: move parameterTypes,
    viewParameter: Option<usize>.none,
    invalidatesParameters: Array<usize>(),
    invalidatesLifetimes: Array<String>(),
    returnType: "R",
    errorType: "",
  });
}

export function collectionMethodMutates(
  in ownerType: String,
  in methodName: String
): boolean {
  match (fixedArrayShape(ownerType)) {
    some(_) => return methodName == "uncheckedSet";
    none => {}
  }
  if (ownerType == "TextBuffer") {
    return methodName == "append"
      || methodName == "appendBytes"
      || methodName == "appendAscii"
      || methodName == "appendCodePoint"
      || methodName == "finish";
  }
  return match (genericTypeShape(ownerType)) {
    some(generic) => generic.base == "Array"
      ? methodName == "push" || methodName == "clear" || methodName == "pop" || methodName == "reserveCapacity"
        || methodName == "append" || methodName == "appendRepeated" || methodName == "copyWithin"
        || methodName == "uncheckedSet"
      : generic.base == "Map"
      ? methodName == "set"
        || methodName == "update"
        || methodName == "remove"
        || methodName == "delete"
        || methodName == "clear"
      : generic.base == "Set"
        && (
          methodName == "add"
          || methodName == "remove"
          || methodName == "delete"
          || methodName == "clear"
        );
    none => false;
  };
}
