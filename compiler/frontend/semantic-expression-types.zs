import { requireSettledExpressionType } from "./semantic-call-contracts.zs";
import { integerLiteralFits } from "./numeric-literal.zs";
import { activeTypeParameterSatisfiesTrait } from "./semantic-generic-inference.zs";
import { boundObjectiveCClass } from "./semantic-member-lookups.zs";
import {
  expressionStorageRootName,
  requireOwnedClosureEnvironment,
} from "./semantic-expression-ownership.zs";
import {
  extendsTypeParameter,
  equivalentTypes,
  foreignHandleWidens,
  isUnresolvedExternalType,
  objectiveCClassExtends,
  rebaseTypeName,
  sourceTypeDisplayName,
  typeIsZTrait,
  typeSymbolLocation,
  transparentTypeName,
} from "./semantic-type-identities.zs";
import {
  substituteGenericType,
  typeHasCleanup,
  typeIsBorrowedForeignResource,
} from "./semantic-type-ownership.zs";
import { NativeValueBinding, addValueBinding } from "./semantic-flow-state.zs";
import {
  arrayElementType,
  genericTypeShape,
  isNullableTypeName,
  isNumericTypeName,
  nativeFunctionSignature,
  nativeFunctionTypeName,
  nativeObjCObjectTypeName,
  nullableTargetType,
  qualifiedTypeMember,
  stringStartsWith,
  vectorElementType,
} from "./semantic-type-shapes.zs";
import {
  ModuleResolveError,
  ModuleResolveErrorKind,
  ResolvedModule,
  moduleResolutionError,
} from "./semantic-model.zs";
import { ParsedModule } from "./module-symbols.zs";
import {
  ExpressionKind,
  ExpressionSyntax,
  ExpressionTree,
} from "./parser.zs";

export function isContextualNumericLiteral(
  in tree: ExpressionTree,
  index: usize
): boolean {
  if (tree.nodes[index].kind == ExpressionKind.numberExpression) return true;
  if (
    tree.nodes[index].kind == ExpressionKind.unaryExpression
    && (tree.nodes[index].value == "+" || tree.nodes[index].value == "-")
    && tree.nodes[index].children.length == 1
  ) {
    const child = tree.nodes[index].children[0];
    return tree.nodes[child].kind == ExpressionKind.numberExpression;
  }
  return false;
}

export function requireNumericLiteralRange(in module: ParsedModule, in tree: ExpressionTree, index: usize, in typeName: String): void throws ModuleResolveError {
  if (!isContextualNumericLiteral(tree, index)) return;
  let value = tree.nodes[index].value.copyBytes(0, tree.nodes[index].value.byteLength);
  if (tree.nodes[index].kind == ExpressionKind.unaryExpression) {
    const operand = tree.nodes[index].children[0];
    value = `${value}${tree.nodes[operand].value}`;
  }
  if (!integerLiteralFits(value, typeName)) {
    throw moduleResolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `integer literal ${value} does not fit ${typeName}`, tree.nodes[index].line, tree.nodes[index].column);
  }
}

// Only result branches contribute a numeric operand's context. Conditions
// are ordinary expressions and must still be checked exactly once.
export function isContextualNumericOperand(
  in tree: ExpressionTree,
  index: usize
): boolean {
  if (isContextualNumericLiteral(tree, index)) return true;
  if (tree.nodes[index].kind != ExpressionKind.conditionalExpression
    || tree.nodes[index].children.length != 3) return false;
  const thenIndex = tree.nodes[index].children[1];
  const elseIndex = tree.nodes[index].children[2];
  return isContextualNumericOperand(tree, thenIndex)
    && isContextualNumericOperand(tree, elseIndex);
}

function isVerifiedForeignNominalType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  match (typeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => {
      match (
        in modules[location.moduleIndex].symbols[
          location.symbolIndex
        ].typeSignature
      ) {
        some(signature) => return signature.foreignNativeName.byteLength > 0;
        none => {}
      }
    }
    none => {}
  }
  return false;
}

export function verifiedForeignNumericUnderlyingType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): String {
  match (typeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => {
      match (
        in modules[location.moduleIndex].symbols[
          location.symbolIndex
        ].typeSignature
      ) {
        some(signature) => {
          if (
            (
              signature.foreignKind != "enum"
              || signature.foreignFlags
            )
            && signature.foreignNativeName.byteLength > 0
            && isNumericTypeName(signature.foreignUnderlyingType)
          ) return signature.foreignUnderlyingType.copyBytes(
            0,
            signature.foreignUnderlyingType.byteLength
          );
        }
        none => {}
      }
    }
    none => {}
  }
  return "";
}

function isVerifiedForeignNumericType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  const underlying = verifiedForeignNumericUnderlyingType(
    modules,
    moduleIndex,
    typeName
  );
  return underlying.byteLength > 0;
}

function nativeFunctionSignaturesCompatible(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in expected: String,
  in actual: String
): boolean {
  const expandedExpected = transparentTypeName(modules, moduleIndex, expected);
  const expandedActual = transparentTypeName(modules, moduleIndex, actual);
  match (nativeFunctionSignature(expandedExpected)) {
    some(expectedSignature) => {
      match (nativeFunctionSignature(expandedActual)) {
        some(actualSignature) => {
          if (
            (actualSignature.borrowedEnvironment && !expectedSignature.borrowedEnvironment)
            ||
            expectedSignature.parameterTypes.length
              != actualSignature.parameterTypes.length
            || expectedSignature.returnType.byteLength == 0
            || actualSignature.returnType.byteLength == 0
            || (
              expectedSignature.errorType.byteLength == 0
              && actualSignature.errorType.byteLength > 0
            )
            // Only the error effect may be added: a function that cannot fail
            // widens to one that may, and lowering adapts it. An async
            // generator returns its stream, not an awaited result to adapt.
            || expectedSignature.asynchronous != actualSignature.asynchronous
            || (
              actualSignature.asynchronous
              && expectedSignature.errorType.byteLength > 0
              && actualSignature.errorType.byteLength == 0
              && stringStartsWith(actualSignature.returnType, "AsyncGenerator<")
            )
            || (
              expectedSignature.threadContract
                != actualSignature.threadContract
              && actualSignature.threadContract != "thread.any"
            )
          ) return false;
          let index: usize = 0;
          while (index < expectedSignature.parameterTypes.length) {
            if (
              expectedSignature.parameterModes[index]
                != actualSignature.parameterModes[index]
              || !equivalentTypes(
                modules,
                moduleIndex,
                expectedSignature.parameterTypes[index],
                actualSignature.parameterTypes[index]
              )
            ) return false;
            index = index + 1;
          }
          if (!equivalentTypes(
            modules,
            moduleIndex,
            expectedSignature.returnType,
            actualSignature.returnType
          )) return false;
          if (
            expectedSignature.errorType.byteLength == 0
            || actualSignature.errorType.byteLength == 0
          ) return true;
          return equivalentTypes(
            modules,
            moduleIndex,
            expectedSignature.errorType,
            actualSignature.errorType
          );
        }
        none => return false;
      }
    }
    none => return false;
  }
}

// Only a synchronous immutable callback parameter can accept a lexical
// environment without turning it into an owning function value.
export function nativeBorrowedCallbackType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): String {
  const expanded = transparentTypeName(modules, moduleIndex, typeName);
  match (nativeFunctionSignature(expanded)) {
    some(signature) => {
      let borrowed = move signature;
      borrowed.borrowedEnvironment = true;
      return nativeFunctionTypeName(borrowed);
    }
    none => return typeName.copyBytes(0, typeName.byteLength);
  }
}

function isSliceTypeName(in name: String): boolean {
  return match (genericTypeShape(name)) {
    some(generic) => generic.base == "Slice";
    none => false;
  };
}

// A local, or a field or element path rooted in one.
function isNamedStorageNode(in tree: ExpressionTree, index: usize): boolean {
  const kind = tree.nodes[index].kind;
  if (kind == ExpressionKind.identifierExpression || kind == ExpressionKind.argumentBindingExpression) return true;
  // `inout values` and `in values` name the storage they lend.
  if (kind == ExpressionKind.argumentReferenceExpression && tree.nodes[index].children.length == 1) {
    const lent = tree.nodes[index].children[0];
    return isNamedStorageNode(tree, lent);
  }
  if (
    (kind == ExpressionKind.memberExpression || kind == ExpressionKind.indexExpression)
    && tree.nodes[index].children.length > 0
  ) {
    const owner = tree.nodes[index].children[0];
    return isNamedStorageNode(tree, owner);
  }
  return false;
}

function compatibleSliceTypes(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in expected: String,
  in actual: String
): boolean {
  const actualType = transparentTypeName(modules, moduleIndex, actual);
  const expectedType = transparentTypeName(modules, moduleIndex, expected);
  const actualElement = arrayElementType(actualType);
  return match (genericTypeShape(expectedType)) {
    some(generic) => generic.base == "Slice"
      && generic.arguments.length == 1
      && equivalentTypes(
        modules,
        moduleIndex,
        actualElement,
        generic.arguments[0]
      );
    none => false;
  };
}

export function isNativeObjectiveCStringType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  match (typeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => {
      const symbol = view modules[location.moduleIndex]
        .symbols[location.symbolIndex];
      match (in symbol.typeSignature) {
        some(signature) => return signature.foreignKind == "objcInterface"
          && signature.foreignNativeName == "NSString";
        none => return false;
      }
    }
    // Foreign namespace members are not always materialized as ordinary graph
    // symbols. Preserve their imported native spelling without treating a
    // local nominal NSString declaration as Foundation's NSString.
    none => return qualifiedTypeMember(typeName) == "NSString";
  }
}

export function nativeObjectiveCStringConversionCopiesSource(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in expected: String,
  in actual: String
): boolean {
  if (expected == "String") return isNativeObjectiveCStringType(
    modules, moduleIndex, actual
  );
  if (actual != "String") return false;
  const nullableTarget = nullableTargetType(expected);
  if (nullableTarget.byteLength > 0) return isNativeObjectiveCStringType(
    modules, moduleIndex, nullableTarget
  );
  return isNativeObjectiveCStringType(modules, moduleIndex, expected);
}

export function nativeObjectiveCReferenceAssignable(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in expectedSource: String,
  in actualSource: String
): boolean {
  const expectedType = transparentTypeName(modules, moduleIndex, expectedSource);
  const actualType = transparentTypeName(modules, moduleIndex, actualSource);
  const expectedNullable = isNullableTypeName(expectedType);
  const actualNullable = isNullableTypeName(actualType);
  if (actualNullable && !expectedNullable) return false;
  let expected = expectedType.copyBytes(0, expectedType.byteLength);
  let actual = actualType.copyBytes(0, actualType.byteLength);
  const expectedTarget = nullableTargetType(expectedType);
  if (expectedTarget.byteLength > 0) expected = move expectedTarget;
  const actualTarget = nullableTargetType(actualType);
  if (actualTarget.byteLength > 0) actual = move actualTarget;
  if (extendsTypeParameter(modules, moduleIndex, actual, expected)) return true;

  if (expected == nativeObjCObjectTypeName) {
    return match (typeSymbolLocation(modules, moduleIndex, actual)) {
      some(location) => match (
        in modules[location.moduleIndex].symbols[
          location.symbolIndex
        ].typeSignature
      ) {
        some(signature) => signature.foreignKind == "objcInterface"
          || signature.foreignKind == "objcSubclass"
          || signature.foreignKind == "objcProtocol";
        none => false;
      }
      // The hybrid source-only graph does not carry Clang class metadata.
      // Its downstream Stage 0 check still proves erasure; the independent
      // native graph resolves imported types above and never uses this path
      // to turn a known scalar/record into an Objective-C object.
      none => isUnresolvedExternalType(modules, moduleIndex, actual);
    };
  }

  match (typeSymbolLocation(modules, moduleIndex, expected)) {
    some(location) => match (
      in modules[location.moduleIndex].symbols[
        location.symbolIndex
      ].typeSignature
    ) {
      some(signature) => {
        if (signature.foreignKind != "objcInterface" && signature.foreignKind != "objcSubclass") return false;
      }
      none => return false;
    }
    none => return false;
  }

  return objectiveCClassExtends(modules, moduleIndex, actual, expected);
}

function nativeObjectiveCAdapterAssignable(
  in expectedType: String,
  in actualType: String
): boolean {
  let expected = expectedType.copyBytes(0, expectedType.byteLength);
  const expectedTarget = nullableTargetType(expectedType);
  if (expectedTarget.byteLength > 0) expected = move expectedTarget;
  if (expected != nativeObjCObjectTypeName) return false;
  return match (genericTypeShape(actualType)) {
    some(adapter) => qualifiedTypeMember(adapter.base) == "Adapter"
      && adapter.arguments.length == 1;
    none => false;
  };
}

// How a concrete type stands against an expected Z trait type: "" when it does
// not name that trait (type arguments included) in `implements`, "widens"
// when it does, or "affinity" when it does but is bound to an executor the
// trait does not carry: a trait value's calls prove only the trait's executor.
export function implementorTraitWidening(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in expected: String,
  in actual: String
): String {
  const traitName = transparentTypeName(modules, moduleIndex, expected);
  if (!typeIsZTrait(modules, moduleIndex, traitName)) return "";
  const concrete = transparentTypeName(modules, moduleIndex, actual);
  if (typeIsZTrait(modules, moduleIndex, concrete)) return "";
  const location = match (typeSymbolLocation(modules, moduleIndex, concrete)) {
    some(found) => found;
    none => return "";
  };
  const traitLocation = match (typeSymbolLocation(modules, moduleIndex, traitName)) {
    some(found) => found;
    none => return "";
  };
  const traitAffinity = match (in modules[traitLocation.moduleIndex].symbols[traitLocation.symbolIndex].typeSignature) {
    some(signature) => copy signature.executorAffinity;
    none => "";
  };
  return match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
    some(signature) => {
      let substitutions = Array<NativeValueBinding>();
      match (genericTypeShape(concrete)) {
        some(shape) => {
          let index: usize = 0;
          while (index < signature.typeParameters.length && index < shape.arguments.length) {
            addValueBinding(inout substitutions, signature.typeParameters[index], shape.arguments[index]);
            index = index + 1;
          }
        }
        none => {}
      }
      let status = "";
      for (const implemented of signature.implementedTraits) {
        const rebased = rebaseTypeName(modules, location.moduleIndex, moduleIndex, implemented);
        const substituted = substituteGenericType(rebased, substitutions);
        if (equivalentTypes(modules, moduleIndex, substituted, traitName)) {
          status = signature.executorAffinity.byteLength > 0 && signature.executorAffinity != traitAffinity
            ? "affinity" : "widens";
        }
      }
      select status;
    }
    none => "";
  };
}

// `implementorTraitWidening`, and in a generic body a type parameter `actual`
// that `expected` bounds "widens" too. Which executor its type is bound to is
// known only where an instance names it, so the instance's check decides that.
export function traitValueWidening(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in expected: String,
  in actual: String,
  in bindings: Array<NativeValueBinding>
): String {
  const traitName = transparentTypeName(modules, moduleIndex, expected);
  if (
    typeIsZTrait(modules, moduleIndex, traitName)
    && activeTypeParameterSatisfiesTrait(modules, moduleIndex, bindings, actual, traitName)
  ) return "widens";
  return implementorTraitWidening(modules, moduleIndex, expected, actual);
}

// Whether `out` or `inout` can hand a variable of type `held` to a parameter of
// type `expected`. The function may store any value of its parameter's type in
// the variable, so one type is no better than the other: neither `NSURL` for
// `NSURL | null`, nor a class for one that it extends.
export function sharesVariableType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in mode: String,
  in expected: String,
  in held: String
): boolean {
  if (held.byteLength == 0 || held == "__z_never" || equivalentTypes(modules, moduleIndex, expected, held)) return true;
  if (
    nativeFunctionSignaturesCompatible(modules, moduleIndex, expected, held)
    && nativeFunctionSignaturesCompatible(modules, moduleIndex, held, expected)
  ) return true;
  // The Slice borrows the array's elements; the array itself isn't replaced.
  if (mode == "inout" && compatibleSliceTypes(modules, moduleIndex, expected, held)) return true;
  // A header's name for a number, and that number.
  const heldNumber = verifiedForeignNumericUnderlyingType(modules, moduleIndex, held);
  if (isNumericTypeName(expected) && heldNumber == expected) return true;
  const expectedNumber = verifiedForeignNumericUnderlyingType(modules, moduleIndex, expected);
  return isNumericTypeName(held) && expectedNumber == held;
}

export function requireExpressionType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in expected: String,
  in actual: String,
  in bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  try requireSettledExpressionType(module, tree, index, actual);
  if (isContextualNumericLiteral(tree, index)) {
    const target = transparentTypeName(modules, moduleIndex, expected);
    try requireNumericLiteralRange(module, tree, index, target);
  }
  if (stringStartsWith(actual, "__z_native_function:borrowed ")) {
    const expandedExpected = transparentTypeName(modules, moduleIndex, expected);
    match (nativeFunctionSignature(expandedExpected)) {
      some(signature) => {
        if (!signature.borrowedEnvironment) try requireOwnedClosureEnvironment(
          module, modules, moduleIndex, actual,
          tree.nodes[index].line, tree.nodes[index].column
        );
      }
      none => {}
    }
  }
  if (
    nativeFunctionSignaturesCompatible(
      modules,
      moduleIndex,
      expected,
      actual
    )
  ) return;
  if (
    actual.byteLength == 0
    || actual == "__z_never"
    || equivalentTypes(modules, moduleIndex, expected, actual)
  ) return;
  const nullableExpectedTarget = nullableTargetType(expected);
  if (
    nullableExpectedTarget.byteLength > 0
    && equivalentTypes(
      modules,
      moduleIndex,
      nullableExpectedTarget,
      actual
    )
  ) return;
  const traitWidening = traitValueWidening(modules, moduleIndex, expected, actual, bindings);
  if (traitWidening == "widens") return;
  if (traitWidening == "affinity") {
    const traitDisplay = sourceTypeDisplayName(modules, moduleIndex, expected);
    const implementorDisplay = sourceTypeDisplayName(modules, moduleIndex, actual);
    let error = moduleResolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `${implementorDisplay} is bound to thread.main, so it can become a ${traitDisplay} value only if ${traitDisplay} is marked \`@thread(main)\``,
      tree.nodes[index].line,
      tree.nodes[index].column
    );
    error.instanceNote = `the ${implementorDisplay} becomes a ${traitDisplay} value here`;
    throw error;
  }
  const actualClass = boundObjectiveCClass(modules, moduleIndex, bindings, actual);
  if (nativeObjectiveCReferenceAssignable(
    modules,
    moduleIndex,
    expected,
    actualClass
  )) return;
  if (foreignHandleWidens(modules, moduleIndex, expected, actual)) return;
  const adapterExpected = transparentTypeName(modules, moduleIndex, expected);
  const adapterActual = transparentTypeName(modules, moduleIndex, actual);
  if (nativeObjectiveCAdapterAssignable(adapterExpected, adapterActual)) return;
  if (
    expected == "String"
    && isNativeObjectiveCStringType(modules, moduleIndex, actual)
  ) return;
  if (actual == "String") {
    let objectiveCExpected = expected.copyBytes(0, expected.byteLength);
    const nullableTarget = nullableTargetType(expected);
    if (nullableTarget.byteLength > 0) {
      objectiveCExpected = move nullableTarget;
    }
    if (isNativeObjectiveCStringType(
      modules,
      moduleIndex,
      objectiveCExpected
    )) return;
  }
  if (
    isNumericTypeName(adapterExpected)
    && isNumericTypeName(actual)
    && isContextualNumericLiteral(tree, index)
  ) return;
  if (isNumericTypeName(expected)) {
    const actualUnderlying = verifiedForeignNumericUnderlyingType(
      modules,
      moduleIndex,
      actual
    );
    if (actualUnderlying == expected) return;
  }
  if (isNumericTypeName(actual)) {
    const expectedUnderlying = verifiedForeignNumericUnderlyingType(
      modules,
      moduleIndex,
      expected
    );
    if (expectedUnderlying == actual) return;
  }
  if (
    isVerifiedForeignNumericType(modules, moduleIndex, expected)
    && isNumericTypeName(actual)
    && isContextualNumericLiteral(tree, index)
  ) return;
  if (
    isUnresolvedExternalType(modules, moduleIndex, expected)
    && !isVerifiedForeignNominalType(modules, moduleIndex, expected)
    && isContextualNumericLiteral(tree, index)
  ) return;
  if (
    expected == "cstring"
    && actual == "String"
    && tree.nodes[index].kind == ExpressionKind.stringExpression
  ) return;
  if (actual == "null" && isNullableTypeName(expected)) return;
  if (compatibleSliceTypes(modules, moduleIndex, expected, actual)) {
    // The Slice borrows the array's own storage for the call, so there must
    // be stored storage to borrow; a temporary array has none.
    const sliceSource = transparentTypeName(modules, moduleIndex, actual);
    if (!isSliceTypeName(sliceSource) && !isNamedStorageNode(tree, index)) {
      throw moduleResolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        "an array-to-Slice borrow requires stored array storage",
        tree.nodes[index].line, tree.nodes[index].column);
    }
    return;
  }
  if (stringStartsWith(expected, "view ")) {
    const target = expected.copyBytes(5, expected.byteLength);
    const kind = tree.nodes[index].kind;
    if (
      equivalentTypes(modules, moduleIndex, target, actual)
      && (
        kind == ExpressionKind.memberExpression
        || kind == ExpressionKind.indexExpression
      )
      && expressionStorageRootName(tree, index) == "this"
    ) return;
    if (equivalentTypes(modules, moduleIndex, target, actual)) {
      throw moduleResolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "a view requires proven borrowed storage",
        tree.nodes[index].line,
        tree.nodes[index].column
      );
    }
  }
  if (stringStartsWith(actual, "view ")) {
    const target = actual.copyBytes(5, actual.byteLength);
    if (
      typeIsBorrowedForeignResource(modules, moduleIndex, actual)
      && equivalentTypes(modules, moduleIndex, expected, target)
    ) {
      throw moduleResolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "a borrowed native resource cannot escape into owned storage or an owned value result",
        tree.nodes[index].line,
        tree.nodes[index].column
      );
    }
    let visiting = Array<String>();
    if (
      equivalentTypes(modules, moduleIndex, expected, target)
      && !typeHasCleanup(modules, moduleIndex, target, visiting)
    ) return;
  }
  const expectedDisplay = sourceTypeDisplayName(modules, moduleIndex, expected);
  const actualDisplay = sourceTypeDisplayName(modules, moduleIndex, actual);
  let error = moduleResolutionError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    `expected ${expectedDisplay}, found ${actualDisplay}`,
    tree.nodes[index].line,
    tree.nodes[index].column
  );
  const compared = vectorElementType(actual);
  if (expected == "boolean" && compared == "boolean") {
    error.help = "comparing vectors answers for each place; any() and all() give one answer";
  }
  throw error;
}

export function requireExpressionSyntaxType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in expression: ExpressionSyntax,
  in expected: String,
  in actual: String,
  in bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  match (in expression.tree) {
    some(tree) => {
      const root = tree.root;
      try requireExpressionType(
        module,
        modules,
        moduleIndex,
        tree,
        root,
        expected,
        actual,
        bindings
      );
    }
    none => {}
  }
}
