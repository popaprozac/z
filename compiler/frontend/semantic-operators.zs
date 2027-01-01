import {
  equivalentTypes,
  inferredTypeSymbolLocation,
  isUnresolvedExternalType,
  typeSymbolLocation,
  transparentTypeName,
  viewTypeName,
} from "./semantic-type-identities.zs";
import { nativeObjectiveCReferenceAssignable, verifiedForeignNumericUnderlyingType } from "./semantic-expression-types.zs";
import { validateConstantShift } from "./semantic-numeric-constants.zs";
import {
  fixedArrayShape,
  genericTypeShape,
  isIntegerTypeName,
  isNullableTypeName,
  isNumericTypeName,
  isPlainValueTypeName,
  nativeFunctionSignature,
  nullableTargetType,
  stringStartsWith,
  vectorElementType,
  vectorMaskType,
} from "./semantic-type-shapes.zs";
import {
  typeHasCleanup,
  typeIsNativeObjCReference,
  typeIsUnsharedForeignHandle,
  typeSupportsExplicitCopy,
} from "./semantic-type-ownership.zs";
import {
  ModuleResolveError,
  ModuleResolveErrorKind,
  ModuleSymbolKind,
  ResolvedModule,
  moduleResolutionError,
} from "./semantic-model.zs";
import { ExpressionTree } from "./parser.zs";
import { ParsedModule } from "./module-symbols.zs";

function invalidOperator(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in message: String
): ModuleResolveError {
  const node = view tree.nodes[index];
  return moduleResolutionError(
    ModuleResolveErrorKind.invalidOperator,
    module.path,
    message,
    node.line,
    node.column
  );
}

function unresolvedOperatorType(
  in modules: Array<ResolvedModule>, moduleIndex: usize, in name: String
): boolean {
  if (!isUnresolvedExternalType(modules, moduleIndex, name)) return false;
  const nullable = nullableTargetType(name);
  const target = nullable.byteLength > 0 ? copy nullable : copy name;
  // A header namespace has no Z targetModule even when Clang metadata is
  // present. Known object references must use the checked identity rules;
  // preserve existing deferral for the other foreign operator tiers.
  return match (typeSymbolLocation(modules, moduleIndex, target)) {
    some(location) => match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(signature) => signature.foreignKind != "objcInterface"
        && signature.foreignKind != "objcSubclass" && signature.foreignKind != "objcProtocol";
      none => true;
    }
    none => true;
  };
}

function isComparableEnumType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  return match (typeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => {
      const symbol = view modules[location.moduleIndex].symbols[location.symbolIndex];
      if (symbol.kind != ModuleSymbolKind.enumSymbol) return false;
      match (in symbol.typeSignature) {
        some(signature) => {
          for (const variant of signature.variants) {
            if (variant.payloadType.byteLength > 0) return false;
          }
        }
        none => return false;
      }
      return true;
    }
    none => false;
  };
}

// Whether `Hasher.add` can hash a value of a type: a number, a boolean, a
// String, an enum without payloads, or a struct that says how. A header's type
// or a type parameter is checked where it is known.
export function typeIsHashed(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  const value = stringStartsWith(typeName, "view ") ? typeName.copyBytes(5, typeName.byteLength) : copy typeName;
  const name = transparentTypeName(modules, moduleIndex, value);
  if (name == "String" || name == "boolean" || isNumericTypeName(name)
    || isComparableEnumType(modules, moduleIndex, name)
    || isUnresolvedExternalType(modules, moduleIndex, name)) return true;
  return match (inferredTypeSymbolLocation(modules, moduleIndex, name)) {
    some(location) => {
      const symbol = view modules[location.moduleIndex].symbols[location.symbolIndex];
      if (symbol.kind != ModuleSymbolKind.structSymbol) return false;
      match (in symbol.typeSignature) {
        some(signature) => {
          for (const implemented of signature.implementedTraits) {
            if (transparentTypeName(modules, location.moduleIndex, implemented) == "Hashable") return true;
          }
        }
        none => {}
      }
      return false;
    }
    none => false;
  };
}

// Whether a Map can find entries by a value of a type, and a Set hold it: what
// `Hasher.add` takes, or an object, which is found by its identity.
export function typeCanBeKey(in modules: Array<ResolvedModule>, moduleIndex: usize, in typeName: String): boolean {
  if (typeIsHashed(modules, moduleIndex, typeName)) return true;
  const name = transparentTypeName(modules, moduleIndex, typeName);
  match (nativeFunctionSignature(name)) {
    some(_) => return false;
    none => {}
  }
  match (fixedArrayShape(name)) {
    some(_) => return false;
    none => {}
  }
  match (inferredTypeSymbolLocation(modules, moduleIndex, name)) {
    some(location) => {
      const symbol = view modules[location.moduleIndex].symbols[location.symbolIndex];
      if (symbol.foreignHeader.byteLength > 0) return true;
      return symbol.kind != ModuleSymbolKind.structSymbol && symbol.kind != ModuleSymbolKind.enumSymbol;
    }
    none => {}
  }
  return match (genericTypeShape(name)) {
    some(_) => false;
    none => true;
  };
}

export function keyTypeProblem(in container: String, in typeName: String): String {
  const holder = container == "Map" ? "a Map key cannot be" : "a Set cannot hold";
  return `${holder} ${typeName}: it takes a number, a boolean, a String, an enum without payloads, an object, or a Hashable struct`;
}

function flagEnumUnderlyingType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): String {
  match (typeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => {
      match (
        in modules[location.moduleIndex]
          .symbols[location.symbolIndex]
          .typeSignature
      ) {
        some(signature) => {
          if (
            signature.foreignKind == "enum"
            && signature.foreignFlags
            && isIntegerTypeName(signature.foreignUnderlyingType)
          ) return signature.foreignUnderlyingType.copyBytes(
            0,
            signature.foreignUnderlyingType.byteLength
          );
          return "";
        }
        none => return "";
      }
    }
    none => return "";
  }
}

function identityClassReference(
  in modules: Array<ResolvedModule>, moduleIndex: usize, in source: String
): boolean {
  if (!typeIsNativeObjCReference(modules, moduleIndex, source)) return false;
  const target = nullableTargetType(source);
  const actual = target.byteLength > 0 ? copy target : copy source;
  match (inferredTypeSymbolLocation(modules, moduleIndex, actual)) {
    some(location) => {
      match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
        some(signature) => {
          // Protocol existentials have separate conformance/erasure rules;
          // this tier agrees with Stage 0's class-reference boundary.
          if (signature.foreignKind == "objcProtocol") return false;
        }
        none => {}
      }
    }
    none => {}
  }
  return true;
}

function referenceIdentityComparable(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in left: String,
  in right: String
): boolean {
  const leftNative = identityClassReference(modules, moduleIndex, left);
  const rightNative = identityClassReference(modules, moduleIndex, right);
  if (leftNative || rightNative) {
    if (!leftNative || !rightNative) return false;
    let leftObject = copy left;
    let rightObject = copy right;
    const leftTarget = nullableTargetType(left);
    const rightTarget = nullableTargetType(right);
    if (leftTarget.byteLength > 0) leftObject = copy leftTarget;
    if (rightTarget.byteLength > 0) rightObject = copy rightTarget;
    return equivalentTypes(modules, moduleIndex, leftObject, rightObject)
      || nativeObjectiveCReferenceAssignable(modules, moduleIndex, leftObject, rightObject)
      || nativeObjectiveCReferenceAssignable(modules, moduleIndex, rightObject, leftObject);
  }
  if (!equivalentTypes(modules, moduleIndex, left, right)) return false;
  return match (inferredTypeSymbolLocation(modules, moduleIndex, left)) {
    some(location) => modules[location.moduleIndex].symbols[location.symbolIndex].kind == ModuleSymbolKind.classSymbol;
    none => false;
  };
}

export function unaryOperatorType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in operator: String,
  in operand: String,
  genericOwnedParameter: boolean
): String throws ModuleResolveError {
  if (operand.byteLength == 0) return "";
  if (operator == "view") {
    if (stringStartsWith(operand, "view ")) {
      throw invalidOperator(
        module,
        tree,
        index,
        "nested view values are not valid"
      );
    }
    return viewTypeName(modules, moduleIndex, operand);
  }
  if (operator == "copy") {
    let copiedType = operand.copyBytes(0, operand.byteLength);
    if (stringStartsWith(copiedType, "view ")) {
      copiedType = copiedType.copyBytes(5, copiedType.byteLength);
    }
    // The copy would be the bare pointer, free of the borrow that keeps what
    // it points to alive.
    if (copiedType != operand && typeIsUnsharedForeignHandle(modules, moduleIndex, copiedType)) {
      throw invalidOperator(
        module,
        tree,
        index,
        `a borrowed ${copiedType} cannot be copied: only the pointer would be; lend it with \`in\`, or copy C text with String.from`
      );
    }
    let visiting = Array<String>();
    if (!typeSupportsExplicitCopy(modules, moduleIndex, copiedType, visiting)) {
      throw invalidOperator(
        module,
        tree,
        index,
        `type ${copiedType} cannot be explicitly copied`
      );
    }
    return copiedType;
  }
  if (operator == "move") {
    if (stringStartsWith(operand, "view ")) {
      throw invalidOperator(
        module,
        tree,
        index,
        "cannot move a view because it does not own the referenced value"
      );
    }
    let visiting = Array<String>();
    if (
      typeIsNativeObjCReference(modules, moduleIndex, operand)
      || (!genericOwnedParameter
        && !typeHasCleanup(modules, moduleIndex, operand, visiting)
        && !isUnresolvedExternalType(modules, moduleIndex, operand))
    ) {
      throw invalidOperator(
        module,
        tree,
        index,
        `type ${operand} has no unique ownership to move`
      );
    }
    return operand.copyBytes(0, operand.byteLength);
  }
  // The remaining operators take a value: a view of a number or boolean is
  // read first.
  const value = scalarViewValueType(operand);
  if (operator == "!" && value == "boolean") return "boolean";
  if (
    (operator == "+" || operator == "-")
    && isNumericTypeName(value)
  ) return value.copyBytes(0, value.byteLength);
  if (operator == "~") {
    const flagUnderlying = flagEnumUnderlyingType(
      modules,
      moduleIndex,
      value
    );
    if (
      isIntegerTypeName(value)
      || flagUnderlying.byteLength > 0
    ) return value.copyBytes(0, value.byteLength);
  }
  const requirement = operator == "!"
    ? "a boolean operand"
    : operator == "~" ? "an integer operand" : "a numeric operand";
  throw invalidOperator(
    module,
    tree,
    index,
    `operator ${operator} requires ${requirement}`
  );
}

// A view of a number, a boolean, or a vector in a value context is the value it
// looks at: one load from the storage the view refers to. Any other type is
// itself.
export function scalarViewValueType(in source: String): String {
  if (!stringStartsWith(source, "view ")) return copy source;
  const viewed = source.copyBytes(5, source.byteLength);
  if (isPlainValueTypeName(viewed)) return viewed;
  return copy source;
}

// The type an operand has for an operator: a transparent alias is its
// target, and a native scalar typedef (`typedef double ZCoordinate;`) is the
// number it names, as in Stage 0. A native flag enum keeps its own name: its
// bit operators give the enum back. A view of a number or boolean is read.
export function operatorOperandType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in source: String
): String {
  const read = scalarViewValueType(source);
  const transparent = transparentTypeName(modules, moduleIndex, read);
  if (transparent.byteLength == 0 || isNumericTypeName(transparent)) return transparent;
  const flagUnderlying = flagEnumUnderlyingType(modules, moduleIndex, transparent);
  if (flagUnderlying.byteLength > 0) return transparent;
  const underlying = verifiedForeignNumericUnderlyingType(modules, moduleIndex, transparent);
  if (underlying.byteLength > 0) return underlying;
  return transparent;
}

// An operator on std/simd vectors works on each pair of items: arithmetic
// gives a vector, and a comparison gives the mask that says where it holds.
// Both sides are the same vector type. "" when neither side is a vector.
function vectorOperatorType(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in operator: String,
  in left: String,
  in right: String
): String throws ModuleResolveError {
  const leftElement = vectorElementType(left);
  const rightElement = vectorElementType(right);
  if (leftElement.byteLength == 0 && rightElement.byteLength == 0) return "";
  if (leftElement == "boolean" || rightElement == "boolean") throw invalidOperator(module, tree, index,
    `operator ${operator} does not work on the result of comparing vectors; ask it any(), all(), or select(a, b)`);
  const compares = operator == "==" || operator == "!=" || operator == "<" || operator == "<="
    || operator == ">" || operator == ">=";
  if (!compares && operator != "+" && operator != "-" && operator != "*" && operator != "/") {
    throw invalidOperator(module, tree, index, `operator ${operator} does not work on vectors`);
  }
  if (left != right) {
    const vector = leftElement.byteLength > 0 ? copy left : copy right;
    const other = leftElement.byteLength > 0 ? copy right : copy left;
    const single = isNumericTypeName(other) ? `; ${vector}.fill(value) has the same value in every place` : "";
    throw invalidOperator(module, tree, index,
      `operator ${operator} needs two vectors of the same type, found ${left} and ${right}${single}`);
  }
  if (compares) return vectorMaskType(left);
  return copy left;
}

export function binaryOperatorType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in operator: String,
  in leftSource: String,
  in rightSource: String
): String throws ModuleResolveError {
  // Aliases do not create new arithmetic or comparison types. Preserve
  // nominal enums/native identities while expanding transparent Z aliases.
  const left = operatorOperandType(modules, moduleIndex, leftSource);
  const right = operatorOperandType(modules, moduleIndex, rightSource);
  if (left.byteLength == 0 || right.byteLength == 0) return "";
  const vector = try vectorOperatorType(module, tree, index, operator, left, right);
  if (vector.byteLength > 0) return vector;
  // Known native enum identities still have a header namespace. Do not defer
  // their equality result as unresolved external semantics: inferred boolean
  // locals need this evidence, including flags read from ObjC properties.
  if ((operator == "==" || operator == "!=")
    && isComparableEnumType(modules, moduleIndex, left)
    && equivalentTypes(modules, moduleIndex, left, right)) return "boolean";
  // Selectors are interned runtime names, so equality is identity. They are
  // not an unresolved header type, and their comparison needs a result type.
  if ((operator == "==" || operator == "!=")
    && left == "objc.Selector" && right == "objc.Selector") return "boolean";
  if (
    operator == "&"
    || operator == "|"
    || operator == "^"
    || operator == "<<"
    || operator == ">>"
  ) {
    const leftFlag = flagEnumUnderlyingType(modules, moduleIndex, left);
    const rightFlag = flagEnumUnderlyingType(modules, moduleIndex, right);
    if (
      leftFlag.byteLength > 0
      && rightFlag == leftFlag
      && equivalentTypes(modules, moduleIndex, left, right)
    ) return left.copyBytes(0, left.byteLength);
  }
  if (
    unresolvedOperatorType(modules, moduleIndex, left)
    || unresolvedOperatorType(modules, moduleIndex, right)
  ) {
    // Comparing gives a boolean whatever the header's types are.
    const compares = operator == "==" || operator == "!=" || operator == "<" || operator == "<="
      || operator == ">" || operator == ">=";
    return compares ? "boolean" : "";
  }
  if (operator == "&&" || operator == "||") {
    if (left == "boolean" && right == "boolean") return "boolean";
    throw invalidOperator(
      module,
      tree,
      index,
      `operator ${operator} requires boolean operands`
    );
  }
  if (
    operator == "+"
    || operator == "-"
    || operator == "*"
    || operator == "/"
    || operator == "%"
  ) {
    if (left == right && isNumericTypeName(left)) {
      return left.copyBytes(0, left.byteLength);
    }
    throw invalidOperator(
      module,
      tree,
      index,
      `operator ${operator} requires matching numeric operands`
    );
  }
  if (
    operator == "&"
    || operator == "|"
    || operator == "^"
    || operator == "<<"
    || operator == ">>"
  ) {
    if (left == right && isIntegerTypeName(left)) {
      if (operator == "<<" || operator == ">>") {
        try validateConstantShift(module, tree, index, left);
      }
      return left.copyBytes(0, left.byteLength);
    }
    throw invalidOperator(
      module,
      tree,
      index,
      `operator ${operator} requires matching integer operands`
    );
  }
  if (
    operator == "<"
    || operator == "<="
    || operator == ">"
    || operator == ">="
  ) {
    if (left == right && isNumericTypeName(left)) return "boolean";
    throw invalidOperator(
      module,
      tree,
      index,
      `operator ${operator} requires matching numeric operands`
    );
  }
  if (operator == "==" || operator == "!=") {
    if (referenceIdentityComparable(modules, moduleIndex, left, right)) return "boolean";
    const leftString = left == "String" || left == "view String";
    const rightString = right == "String" || right == "view String";
    if (leftString && rightString) {
      return "boolean";
    }
    if (
      equivalentTypes(modules, moduleIndex, left, right)
      && (
        isNumericTypeName(left)
        || left == "boolean"
        || left == "String"
        || isComparableEnumType(modules, moduleIndex, left)
      )
    ) return "boolean";
    if (
      (left == "null" && isNullableTypeName(right))
      || (right == "null" && isNullableTypeName(left))
    ) return "boolean";
    throw invalidOperator(
      module,
      tree,
      index,
      `operator ${operator} requires matching comparable operands`
    );
  }
  return "";
}
