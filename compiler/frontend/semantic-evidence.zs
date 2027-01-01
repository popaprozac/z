import { NativeValueBinding, valueBindingType } from "./semantic-flow-state.zs";
import {
  identifierLookupName,
} from "./semantic-expression-ownership.zs";
import {
  ModuleSymbolLocation,
  collectTypeIdentities,
} from "./semantic-type-identities.zs";
import { substituteGenericType } from "./semantic-type-ownership.zs";
import { moduleSymbolIndex, reexportSymbolIndex } from "./module-symbols.zs";
import {
  ModuleBindingResolution,
  ModuleCallResolution,
  ModuleExpressionResolution,
  ModuleForeignUnionMatch,
  ModuleForeignArgument,
  ModuleFunctionSignature,
  ModuleObjCRegistrationResolution,
  ModuleObjCAdapterResolution,
  ModuleSemanticEvidence,
  ModuleStaticMethodValue,
  ModuleSymbol,
  ModuleSymbolKind,
  ModuleTypeIdentity,
  ResolvedModule,
} from "./semantic-model.zs";
import { ExpressionKind, ExpressionNode, ExpressionTree } from "./parser.zs";
import { pendingAsyncCallShape, pendingThrowingCallShape } from "./semantic-call-contracts.zs";

export function emptySemanticEvidence(): ModuleSemanticEvidence {
  return ModuleSemanticEvidence({
    callResolutions: Array<ModuleCallResolution>(),
    bindingResolutions: Array<ModuleBindingResolution>(),
    expressionResolutions: Array<ModuleExpressionResolution>(),
    foreignUnionMatches: Array<ModuleForeignUnionMatch>(),
    objectiveCRegistrations: Array<ModuleObjCRegistrationResolution>(),
    objectiveCAdapters: Array<ModuleObjCAdapterResolution>(),
  });
}

export function symbolVisibleToModule(
  in modules: Array<ResolvedModule>,
  ownerModuleIndex: usize,
  requesterModuleIndex: usize,
  in symbol: ModuleSymbol
): boolean {
  if (symbol.exported) return true;
  return symbol.packageVisible
    && modules[ownerModuleIndex].packageIdentity.byteLength > 0
    && modules[ownerModuleIndex].packageIdentity
      == modules[requesterModuleIndex].packageIdentity;
}

function visibleFunctionLocation(
  in modules: Array<ResolvedModule>,
  ownerModuleIndex: usize,
  requesterModuleIndex: usize,
  in name: String
): Option<ModuleSymbolLocation> {
  const symbolIndex = moduleSymbolIndex(modules[ownerModuleIndex], name);
  if (
    symbolIndex < modules[ownerModuleIndex].symbols.length
    && modules[ownerModuleIndex].symbols[symbolIndex].kind
      == ModuleSymbolKind.functionSymbol
  ) {
    // Each member of an overload set keeps its own visibility: the name is
    // visible when any member is, and the call chooses among those.
    let candidate = symbolIndex;
    if (modules[ownerModuleIndex].symbols[symbolIndex].overloaded) {
      candidate = 0;
      while (candidate < modules[ownerModuleIndex].symbols.length && !(
        modules[ownerModuleIndex].symbols[candidate].overloaded
        && modules[ownerModuleIndex].symbols[candidate].name == name
        && symbolVisibleToModule(modules, ownerModuleIndex, requesterModuleIndex,
          modules[ownerModuleIndex].symbols[candidate])
      )) {
        candidate = candidate + 1;
      }
    }
    if (
      candidate < modules[ownerModuleIndex].symbols.length
      && symbolVisibleToModule(
        modules,
        ownerModuleIndex,
        requesterModuleIndex,
        modules[ownerModuleIndex].symbols[candidate]
      )
    ) return Option.some(ModuleSymbolLocation({
      moduleIndex: ownerModuleIndex,
      symbolIndex: candidate,
    }));
  }
  // A re-export resolves where its chain ends (reexportSymbol).
  const reexported = reexportSymbolIndex(modules[ownerModuleIndex], name);
  if (reexported < modules[ownerModuleIndex].reexports.length) {
    match (in modules[ownerModuleIndex].reexports[reexported].targetModule) {
      some(origin) => {
        const originName = copy modules[ownerModuleIndex].reexports[reexported].importedName;
        if (origin != ownerModuleIndex) return visibleFunctionLocation(modules, origin, origin, originName);
      }
      none => {}
    }
  }
  return Option<ModuleSymbolLocation>.none;
}

function visibleValueLocation(
  in modules: Array<ResolvedModule>,
  ownerModuleIndex: usize,
  requesterModuleIndex: usize,
  in name: String
): Option<ModuleSymbolLocation> {
  const symbolIndex = moduleSymbolIndex(modules[ownerModuleIndex], name);
  if (
    symbolIndex < modules[ownerModuleIndex].symbols.length
    && symbolVisibleToModule(
      modules,
      ownerModuleIndex,
      requesterModuleIndex,
      modules[ownerModuleIndex].symbols[symbolIndex]
    )
    && modules[ownerModuleIndex].symbols[symbolIndex].kind
      == ModuleSymbolKind.constantSymbol
  ) return Option.some(ModuleSymbolLocation({
    moduleIndex: ownerModuleIndex,
    symbolIndex,
  }));
  // A re-export resolves where its chain ends (reexportSymbol).
  const reexported = reexportSymbolIndex(modules[ownerModuleIndex], name);
  if (reexported < modules[ownerModuleIndex].reexports.length) {
    match (in modules[ownerModuleIndex].reexports[reexported].targetModule) {
      some(origin) => {
        const originName = copy modules[ownerModuleIndex].reexports[reexported].importedName;
        if (origin != ownerModuleIndex) return visibleValueLocation(modules, origin, origin, originName);
      }
      none => {}
    }
  }
  return Option<ModuleSymbolLocation>.none;
}

export function callableIdentifierLocation(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in sourceName: String
): Option<ModuleSymbolLocation> {
  const name = identifierLookupName(sourceName);
  const symbolIndex = moduleSymbolIndex(modules[moduleIndex], name);
  if (symbolIndex < modules[moduleIndex].symbols.length) {
    if (
      modules[moduleIndex].symbols[symbolIndex].kind
        == ModuleSymbolKind.functionSymbol
    ) {
      return Option.some(ModuleSymbolLocation({
        moduleIndex,
        symbolIndex,
      }));
    }
    if (
      modules[moduleIndex].symbols[symbolIndex].kind
        == ModuleSymbolKind.importedSymbol
    ) {
      const importedName = modules[moduleIndex]
        .symbols[symbolIndex]
        .importedName
        .copyBytes(
          0,
          modules[moduleIndex].symbols[symbolIndex].importedName.byteLength
        );
      const target = match (
        in modules[moduleIndex].symbols[symbolIndex].targetModule
      ) {
        some(target) => visibleFunctionLocation(
          modules,
          target,
          moduleIndex,
          importedName
        );
        none => {
          return match (
            in modules[moduleIndex].symbols[symbolIndex].functionSignature
          ) {
            some(_) => Option<ModuleSymbolLocation>.some(ModuleSymbolLocation({
              moduleIndex,
              symbolIndex,
            }));
            none => Option<ModuleSymbolLocation>.none;
          };
        }
      };
      return target;
    }
  }
  return Option<ModuleSymbolLocation>.none;
}

// The function `calleeIndex` names, bare or through a namespace import. A
// local in `bindings` that shadows the namespace keeps meaning the local.
export function callableSymbolLocation(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  calleeIndex: usize,
  in bindings: Array<NativeValueBinding>
): Option<ModuleSymbolLocation> {
  // `in eight` names the function too, read as a value to lend.
  if (tree.nodes[calleeIndex].kind == ExpressionKind.identifierExpression
    || tree.nodes[calleeIndex].kind == ExpressionKind.argumentBindingExpression) {
    return callableIdentifierLocation(modules, moduleIndex, tree.nodes[calleeIndex].value);
  }
  if (
    tree.nodes[calleeIndex].kind == ExpressionKind.memberExpression
    && tree.nodes[calleeIndex].children.length == 1
  ) {
    const receiverIndex = tree.nodes[calleeIndex].children[0];
    let root = receiverIndex;
    while (tree.nodes[root].kind == ExpressionKind.memberExpression && tree.nodes[root].children.length == 1) {
      root = tree.nodes[root].children[0];
    }
    const rootName = identifierLookupName(tree.nodes[root].value);
    const rootBinding = valueBindingType(bindings, rootName);
    if (
      tree.nodes[root].kind == ExpressionKind.identifierExpression
      && rootBinding.byteLength > 0
    ) return Option<ModuleSymbolLocation>.none;
    const member = tree.nodes[calleeIndex].value.copyBytes(
      0,
      tree.nodes[calleeIndex].value.byteLength
    );
    const memberName = identifierLookupName(member);
    if (
      tree.nodes[receiverIndex].kind == ExpressionKind.memberExpression
    ) return nestedForeignFunctionLocation(
      modules, moduleIndex, tree, receiverIndex, memberName
    );
    if (
      tree.nodes[receiverIndex].kind != ExpressionKind.identifierExpression
    ) return Option<ModuleSymbolLocation>.none;
    const namespace = tree.nodes[receiverIndex].value.copyBytes(
      0,
      tree.nodes[receiverIndex].value.byteLength
    );
    return namespaceFunctionLocation(modules, moduleIndex, namespace, memberName);
  }
  return Option<ModuleSymbolLocation>.none;
}

// The static method the name at `offset` reads as a value.
export function staticMethodValueAt(
  in evidence: ModuleSemanticEvidence,
  offset: usize
): Option<ModuleStaticMethodValue> {
  for (const value of evidence.staticMethodValues) {
    if (value.offset == offset) return Option.some(copy value);
  }
  return Option<ModuleStaticMethodValue>.none;
}

// A function name as lowering spells it: `plain`, or `util.plain` through a
// namespace import.
export function callableNameLocation(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in spelled: String
): Option<ModuleSymbolLocation> {
  let dot: usize = 0;
  while (dot < spelled.byteLength && spelled.byteAt(dot) != 46) {
    dot = dot + 1;
  }
  if (dot == spelled.byteLength) return callableIdentifierLocation(modules, moduleIndex, spelled);
  const namespace = spelled.copyBytes(0, dot);
  const member = spelled.copyBytes(dot + 1, spelled.byteLength);
  const memberName = identifierLookupName(member);
  return namespaceFunctionLocation(modules, moduleIndex, namespace, memberName);
}

function namespaceFunctionLocation(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in namespace: String,
  in memberName: String
): Option<ModuleSymbolLocation> {
  const symbolIndex = moduleSymbolIndex(modules[moduleIndex], namespace);
  if (
    symbolIndex < modules[moduleIndex].symbols.length
    && modules[moduleIndex].symbols[symbolIndex].kind
      == ModuleSymbolKind.namespaceSymbol
  ) {
    return match (
      in modules[moduleIndex].symbols[symbolIndex].targetModule
    ) {
      some(target) => visibleFunctionLocation(
        modules,
        target,
        moduleIndex,
        memberName
      );
      none => {
        const qualified = `${namespace}.${memberName}`;
        const foreignIndex = moduleSymbolIndex(
          modules[moduleIndex],
          qualified
        );
        if (
          foreignIndex < modules[moduleIndex].symbols.length
          && modules[moduleIndex].symbols[foreignIndex].kind
            == ModuleSymbolKind.importedSymbol
        ) return match (
          in modules[moduleIndex].symbols[foreignIndex].functionSignature
        ) {
          some(_) => Option<ModuleSymbolLocation>.some(ModuleSymbolLocation({
            moduleIndex,
            symbolIndex: foreignIndex,
          }));
          none => Option<ModuleSymbolLocation>.none;
        };
        return Option<ModuleSymbolLocation>.none;
      }
    };
  }
  return Option<ModuleSymbolLocation>.none;
}

// `cpp.zcpp.translate`: a C++ namespace path below a foreign import binding.
function foreignNamespacePath(
  in tree: ExpressionTree,
  index: usize
): String {
  if (tree.nodes[index].kind == ExpressionKind.identifierExpression) {
    return identifierLookupName(tree.nodes[index].value);
  }
  if (
    tree.nodes[index].kind != ExpressionKind.memberExpression
    || tree.nodes[index].children.length != 1
    || tree.nodes[index].optionalAccess
  ) return "";
  const receiver = foreignNamespacePath(tree, tree.nodes[index].children[0]);
  if (receiver.byteLength == 0) return "";
  const member = identifierLookupName(tree.nodes[index].value);
  return `${receiver}.${member}`;
}

function nestedForeignFunctionLocation(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  receiverIndex: usize,
  in memberName: String
): Option<ModuleSymbolLocation> {
  const path = foreignNamespacePath(tree, receiverIndex);
  if (path.byteLength == 0) return Option<ModuleSymbolLocation>.none;
  let rootLength: usize = 0;
  while (rootLength < path.byteLength && path.byteAt(rootLength) != 46) {
    rootLength = rootLength + 1;
  }
  const root = path.copyBytes(0, rootLength);
  const rootIndex = moduleSymbolIndex(modules[moduleIndex], root);
  if (
    rootIndex >= modules[moduleIndex].symbols.length
    || modules[moduleIndex].symbols[rootIndex].kind != ModuleSymbolKind.namespaceSymbol
  ) return Option<ModuleSymbolLocation>.none;
  match (in modules[moduleIndex].symbols[rootIndex].targetModule) {
    some(_) => return Option<ModuleSymbolLocation>.none;
    none => {}
  }
  const qualified = `${path}.${memberName}`;
  const foreignIndex = moduleSymbolIndex(modules[moduleIndex], qualified);
  if (
    foreignIndex >= modules[moduleIndex].symbols.length
    || modules[moduleIndex].symbols[foreignIndex].kind != ModuleSymbolKind.importedSymbol
  ) return Option<ModuleSymbolLocation>.none;
  return match (in modules[moduleIndex].symbols[foreignIndex].functionSignature) {
    some(_) => Option<ModuleSymbolLocation>.some(ModuleSymbolLocation({
      moduleIndex,
      symbolIndex: foreignIndex,
    }));
    none => Option<ModuleSymbolLocation>.none;
  };
}

// The module-level value `index` names, bare or through a namespace import.
// A local in `bindings` with that name, or the namespace's, keeps meaning the
// local.
export function foreignValueSymbolLocation(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): Option<ModuleSymbolLocation> {
  if (tree.nodes[index].kind == ExpressionKind.identifierExpression) {
    const name = identifierLookupName(tree.nodes[index].value);
    const shadowing = valueBindingType(bindings, name);
    if (shadowing.byteLength > 0) return Option<ModuleSymbolLocation>.none;
    const symbolIndex = moduleSymbolIndex(modules[moduleIndex], name);
    if (symbolIndex >= modules[moduleIndex].symbols.length) {
      return Option<ModuleSymbolLocation>.none;
    }
    const symbol = view modules[moduleIndex].symbols[symbolIndex];
    if (
      symbol.kind == ModuleSymbolKind.constantSymbol
      && symbol.valueType.byteLength > 0
    ) return Option.some(ModuleSymbolLocation({ moduleIndex, symbolIndex }));
    if (symbol.kind != ModuleSymbolKind.importedSymbol) {
      return Option<ModuleSymbolLocation>.none;
    }
    return match (in symbol.targetModule) {
      some(target) => visibleValueLocation(
        modules,
        target,
        moduleIndex,
        symbol.importedName
      );
      none => {
        if (symbol.valueType.byteLength > 0) {
          return Option.some(ModuleSymbolLocation({
            moduleIndex,
            symbolIndex,
          }));
        }
        return Option<ModuleSymbolLocation>.none;
      }
    };
  } else if (
    tree.nodes[index].kind == ExpressionKind.memberExpression
    && tree.nodes[index].children.length == 1
  ) {
    const receiver = tree.nodes[index].children[0];
    if (
      tree.nodes[receiver].kind != ExpressionKind.identifierExpression
    ) return Option<ModuleSymbolLocation>.none;
    const namespace = identifierLookupName(tree.nodes[receiver].value);
    const shadowing = valueBindingType(bindings, namespace);
    if (shadowing.byteLength > 0) return Option<ModuleSymbolLocation>.none;
    const member = identifierLookupName(tree.nodes[index].value);
    const namespaceIndex = moduleSymbolIndex(
      modules[moduleIndex],
      namespace
    );
    if (
      namespaceIndex < modules[moduleIndex].symbols.length
      && modules[moduleIndex].symbols[namespaceIndex].kind
        == ModuleSymbolKind.namespaceSymbol
    ) return match (
      in modules[moduleIndex].symbols[namespaceIndex].targetModule
    ) {
      some(target) => visibleValueLocation(
        modules,
        target,
        moduleIndex,
        member
      );
      none => {
        const qualified = `${namespace}.${member}`;
        const foreignIndex = moduleSymbolIndex(
          modules[moduleIndex],
          qualified
        );
        if (
          foreignIndex < modules[moduleIndex].symbols.length
          && modules[moduleIndex].symbols[foreignIndex].kind
            == ModuleSymbolKind.importedSymbol
          && modules[moduleIndex].symbols[foreignIndex].valueType.byteLength > 0
        ) return Option.some(ModuleSymbolLocation({
          moduleIndex,
          symbolIndex: foreignIndex,
        }));
        return Option<ModuleSymbolLocation>.none;
      }
    };
  } else return Option<ModuleSymbolLocation>.none;
  return Option<ModuleSymbolLocation>.none;
}

export function valueSymbolTargetName(
  in modules: Array<ResolvedModule>,
  in location: ModuleSymbolLocation
): String {
  const symbol = view modules[location.moduleIndex].symbols[location.symbolIndex];
  if (symbol.kind == ModuleSymbolKind.constantSymbol) {
    return `__z_module_${location.moduleIndex}_${symbol.name}`;
  }
  return symbol.importedName.copyBytes(0, symbol.importedName.byteLength);
}

export function recordCallResolution(
  in tree: ExpressionTree,
  callIndex: usize,
  targetModuleIndex: usize,
  targetSymbolIndex: usize,
  in callKind: String,
  in functionName: String,
  in signature: ModuleFunctionSignature,
  callableTypeParameterCount: usize,
  in substitutions: Array<NativeValueBinding>,
  in receiverMode: String,
  in returnType: String,
  in errorType: String,
  inout evidence: ModuleSemanticEvidence
): void {
  // Lowering reads the type arguments by position: the receiver's first, then
  // the callee's own as declared. Inference binds them in the order the
  // expected result and the arguments settle them, which can differ.
  let typeParameters = Array<String>();
  let typeArguments = Array<String>();
  for (const substitution of substitutions) {
    let own = false;
    for (const typeParameter of signature.typeParameters) {
      if (typeParameter == substitution.name) own = true;
    }
    if (own) continue;
    typeParameters.push(substitution.name.copyBytes(
      0,
      substitution.name.byteLength
    ));
    typeArguments.push(substitution.typeName.copyBytes(
      0,
      substitution.typeName.byteLength
    ));
  }
  for (const typeParameter of signature.typeParameters) {
    const typeArgument = valueBindingType(substitutions, typeParameter);
    if (typeArgument.byteLength == 0) continue;
    typeParameters.push(typeParameter.copyBytes(0, typeParameter.byteLength));
    typeArguments.push(typeArgument);
  }
  let parameterModes = Array<String>();
  let parameterTypes = Array<String>();
  let concreteIndex: usize = 0;
  while (concreteIndex < signature.parameterTypes.length) {
    parameterModes.push(signature.parameterModes[concreteIndex].copyBytes(
      0,
      signature.parameterModes[concreteIndex].byteLength
    ));
    parameterTypes.push(substituteGenericType(
      signature.parameterTypes[concreteIndex],
      substitutions
    ));
    concreteIndex = concreteIndex + 1;
  }
  const offset = tree.nodes[callIndex].offset;
  const resolutionIndex = evidence.callResolutions.length;
  evidence.callResolutions.push(ModuleCallResolution({
    offset,
    line: tree.nodes[callIndex].line,
    column: tree.nodes[callIndex].column,
    targetModuleIndex,
    targetSymbolIndex,
    kind: callKind.copyBytes(0, callKind.byteLength),
    targetName: functionName.copyBytes(0, functionName.byteLength),
    asynchronous: signature.asynchronous,
    receiverMode: receiverMode.copyBytes(0, receiverMode.byteLength),
    callableTypeParameterCount,
    typeParameters,
    typeArguments,
    parameterModes,
    parameterTypes,
    returnType: returnType.copyBytes(0, returnType.byteLength),
    errorType: errorType.copyBytes(0, errorType.byteLength),
    foreignHeader: "",
    foreignSuccessValues: Array<String>(),
    foreignArguments: Array<ModuleForeignArgument>(),
    foreignResultAcquire: copy signature.foreignResultAcquire,
    comCall: copy signature.comCall,
  }));
  if (!evidence.callResolutionIndices.has(offset)) {
    evidence.callResolutionIndices.set(offset, resolutionIndex);
  }
}

function callResolutionIndex(
  in evidence: ModuleSemanticEvidence,
  offset: usize
): usize {
  const found = evidence.callResolutionIndices.get(offset);
  return match (in found) {
    some(index) => index;
    none => evidence.callResolutions.length;
  };
}

export function recordForeignCallFacts(
  in tree: ExpressionTree,
  callIndex: usize,
  in symbol: ModuleSymbol,
  inout evidence: ModuleSemanticEvidence
): void {
  const resolutionIndex = callResolutionIndex(
    evidence,
    tree.nodes[callIndex].offset
  );
  if (resolutionIndex < evidence.callResolutions.length) {
    if (
      evidence.callResolutions[resolutionIndex].line
        == tree.nodes[callIndex].line
      && evidence.callResolutions[resolutionIndex].column
        == tree.nodes[callIndex].column
    ) {
      evidence.callResolutions[resolutionIndex].foreignHeader =
        symbol.foreignHeader.copyBytes(0, symbol.foreignHeader.byteLength);
      // A call checked twice, as an argument whose type picks its callee's
      // shape is, still has one plan.
      evidence.callResolutions[resolutionIndex].foreignSuccessValues = copy symbol.foreignSuccessValues;
      evidence.callResolutions[resolutionIndex].foreignArguments = copy symbol.foreignArguments;
      for (const argument of symbol.foreignArguments) {
        if (
          argument.kind == "argument"
          && argument.source
            < evidence.callResolutions[resolutionIndex].parameterModes.length
        ) {
          const intrinsicCStringBorrow =
            argument.source
              < evidence.callResolutions[resolutionIndex].parameterTypes.length
            && evidence.callResolutions[resolutionIndex].parameterTypes[
              argument.source
            ] == "cstring"
            && evidence.callResolutions[resolutionIndex].parameterModes[
              argument.source
            ] == "in"
            && argument.mode == "value";
          // C's `move` parameter owns what it is given, as a Z function's
          // by-value one does: a shared handle passed on takes a reference.
          if (!intrinsicCStringBorrow && argument.mode != "move") {
            evidence.callResolutions[resolutionIndex].parameterModes[
              argument.source
            ] = argument.mode.copyBytes(0, argument.mode.byteLength);
          }
        }
      }
      return;
    }
  }
}

export function recordObjCCallFacts(
  in tree: ExpressionTree,
  callIndex: usize,
  in header: String,
  in selector: String,
  in receiverNativeType: String,
  in returnNativeType: String,
  in parameterNativeTypes: Array<String>,
  asyncCallbackParameter: Option<usize>,
  asyncResultParameter: Option<usize>,
  asyncErrorParameter: Option<usize>,
  inout evidence: ModuleSemanticEvidence
): void {
  const resolutionIndex = callResolutionIndex(
    evidence,
    tree.nodes[callIndex].offset
  );
  if (resolutionIndex < evidence.callResolutions.length) {
    if (
      evidence.callResolutions[resolutionIndex].line
        == tree.nodes[callIndex].line
      && evidence.callResolutions[resolutionIndex].column
        == tree.nodes[callIndex].column
    ) {
      evidence.callResolutions[resolutionIndex].foreignHeader =
        header.copyBytes(0, header.byteLength);
      evidence.callResolutions[resolutionIndex].objectiveCSelector =
        selector.copyBytes(0, selector.byteLength);
      evidence.callResolutions[resolutionIndex].objectiveCReceiverNativeType =
        receiverNativeType.copyBytes(0, receiverNativeType.byteLength);
      evidence.callResolutions[resolutionIndex].objectiveCNativeReturnType =
        returnNativeType.copyBytes(0, returnNativeType.byteLength);
      for (const typeName of parameterNativeTypes) {
        evidence.callResolutions[resolutionIndex]
          .objectiveCParameterNativeTypes.push(typeName.copyBytes(
            0,
            typeName.byteLength
          ));
      }
      evidence.callResolutions[resolutionIndex]
        .objectiveCAsyncCallbackParameter = asyncCallbackParameter;
      evidence.callResolutions[resolutionIndex]
        .objectiveCAsyncResultParameter = asyncResultParameter;
      evidence.callResolutions[resolutionIndex]
        .objectiveCAsyncErrorParameter = asyncErrorParameter;
      return;
    }
  }
}

export function expressionResolutionIndex(
  in evidence: ModuleSemanticEvidence,
  offset: usize
): usize {
  const found = evidence.expressionResolutionIndices.get(offset);
  match (in found) {
    some(index) => return index;
    none => return evidence.expressionResolutions.length;
  }
}

export function recordExpressionResolution(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in typeName: String,
  inout evidence: ModuleSemanticEvidence
): void {
  recordNodeType(tree.nodes[index].number, typeName, inout evidence);
  recordValueResolutionAt(modules, moduleIndex, tree.nodes[index].offset,
    tree.nodes[index].line, tree.nodes[index].column, typeName, inout evidence);
}

// Saves the type of the expression with this number. One checked again, for the
// type its place expects say, keeps the last answer. A call that may fail or
// has to be awaited has the type of the value it gives.
export function recordNodeType(number: usize, in typeName: String, inout evidence: ModuleSemanticEvidence): void {
  if (number == 0 || typeName.byteLength == 0 || typeName == "__z_never") return;
  const throwing = pendingThrowingCallShape(typeName);
  match (in throwing) {
    some(call) => {
      recordNodeType(number, call.successType, inout evidence);
      return;
    }
    none => {}
  }
  const waiting = pendingAsyncCallShape(typeName);
  match (in waiting) {
    some(call) => {
      recordNodeType(number, call.successType, inout evidence);
      return;
    }
    none => {}
  }
  const found = evidence.nodeTypeNameIndices.get(typeName);
  const known: usize = match (in found) { some(position) => position; none => evidence.nodeTypeNames.length; };
  if (known == evidence.nodeTypeNames.length) {
    evidence.nodeTypeNames.push(copy typeName);
    evidence.nodeTypeNameIndices.set(copy typeName, known);
  }
  evidence.nodeTypes.set(number, known);
}

// The type saved for an expression, or "" for one that was not checked.
export function savedNodeType(in evidence: ModuleSemanticEvidence, in node: ExpressionNode): String {
  const found = evidence.nodeTypes.get(node.number);
  const known: usize = match (in found) { some(position) => position; none => evidence.nodeTypeNames.length; };
  if (known == evidence.nodeTypeNames.length) return "";
  return copy evidence.nodeTypeNames[known];
}

// Where a value-producing `async scope` records its type: one byte into its
// `async` keyword. Evidence is keyed by offset, and an expression that begins
// with the scope (`async scope { ... } > 3`) starts at the scope's own
// offset; no expression starts inside a keyword, so each keeps its record.
// The key an operand's checked type is recorded under when its expression
// holds a match value or a nested `try`: lowering may run the operand ahead
// of it, into a temporary of this type. Expression nodes that start at the
// same source offset share an offset key, so this one is made of the
// expression's start and the node's index, above any source offset and the
// narrowed-read keys. It stays an exact integer for the Stage 0 bridge.
export function operandTypeKey(expressionOffset: usize, node: usize): usize {
  return 6755399441055744 + expressionOffset * 65536 + node;
}

// Where a vector's type is recorded for the operator or call that works on it.
// Lowering may copy a part of an expression out, the condition of an `if`
// value say, which numbers its nodes again, so this key is made of what the
// copy keeps: where the operand starts, and how many operands inside it start
// there too.
export function vectorOperandKey(in tree: ExpressionTree, operand: usize): usize {
  const offset = tree.nodes[operand].offset;
  let inside: usize = 0;
  let current = operand;
  let searching = true;
  while (searching) {
    searching = false;
    for (const child of tree.nodes[current].children) {
      if (tree.nodes[child].offset == offset) {
        inside = inside + 1;
        current = child;
        searching = true;
        break;
      }
    }
  }
  return 4611686018427387904 + offset * 65536 + inside;
}

// Where a `for` loop over an `Iterator<T>` records the type its `next`
// gives, `Option<T>`: the statement's offset, lifted above any source offset
// and below the operand keys. Lowering takes its presence to mean the loop
// steps an iterator.
export function iteratorStepKey(offset: usize): usize {
  return 2305843009213693952 + offset;
}

// Where a `for` loop over a collection whose type is written as an alias
// records the collection itself: the statement's offset, lifted above any
// source offset and below the narrowed-read keys.
export function loopCollectionKey(offset: usize): usize {
  return 2533274790395904 + offset;
}

// Where a read of a local that `instanceof` narrowed records the proved
// class: the identifier's offset, lifted above any source offset and below
// the iterator keys. The local's storage keeps its declared type, so
// lowering casts the read. The key stays an exact integer for the Stage 0
// bridge, which reads this evidence when it checks through this frontend.
export function narrowedReadKey(offset: usize): usize {
  return 4503599627370496 + offset;
}

// Where such a read records the trait whose value the local holds, if it does:
// the proved class is then read out of the trait value, not cast to. Between
// the narrowed-read and the operand keys, and exact as they are.
export function narrowedTraitKey(offset: usize): usize {
  return 5629499534213120 + offset;
}

// Where an object literal that builds a generic instance records the
// instance: the literal's offset, lifted above any source offset and below
// the narrowed-read keys, and exact for the Stage 0 bridge as they are. A
// literal can be the only place a module names the instance, so this
// record is what makes the module generate it, and it carries the type
// arguments a literal took from its destination.
export function constructedTypeKey(offset: usize): usize {
  return 2251799813685248 + offset;
}

// Where an operand that awaits and may not run, a branch of `? :` or the right
// side of `&&` or `||`, records its type, which its own first operand may not
// have: the operand's offset, lifted above any source offset
// and below the constructed-type keys, and exact as they are.
export function awaitedBranchKey(offset: usize): usize {
  return 1125899906842624 + offset;
}

// Where `attempt async scope` records the error type the scope fails with.
export function asyncScopeErrorOffset(offset: usize): usize {
  return offset + 2;
}

export function asyncScopeValueOffset(offset: usize): usize {
  return offset + 1;
}

// The type of the value at a source offset. Besides expressions, a `select`
// statement records the type it hands over at its own offset: the offset of
// its expression is shared with that expression's first operand.
export function recordValueResolutionAt(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  offset: usize,
  line: usize,
  column: usize,
  in typeName: String,
  inout evidence: ModuleSemanticEvidence
): void {
  if (typeName.byteLength == 0 || typeName == "__z_never") return;
  if (evidence.expressionResolutionIndices.has(offset)) return;
  let typeIdentities = Array<ModuleTypeIdentity>();
  collectTypeIdentities(
    modules,
    moduleIndex,
    typeName,
    "",
    inout typeIdentities
  );
  const resolutionIndex = evidence.expressionResolutions.length;
  evidence.expressionResolutions.push(ModuleExpressionResolution({
    offset,
    line,
    column,
    typeName: typeName.copyBytes(0, typeName.byteLength),
    targetName: "",
    typeIdentities,
  }));
  evidence.expressionResolutionIndices.set(offset, resolutionIndex);
}

export function recordForeignValueResolution(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in typeName: String,
  in targetName: String,
  inout evidence: ModuleSemanticEvidence
): void {
  recordExpressionResolution(
    modules,
    moduleIndex,
    tree,
    index,
    typeName,
    inout evidence
  );
  const resolutionIndex = expressionResolutionIndex(
    evidence,
    tree.nodes[index].offset
  );
  if (resolutionIndex >= evidence.expressionResolutions.length) return;
  evidence.expressionResolutions[resolutionIndex].targetName =
    targetName.copyBytes(
      0,
      targetName.byteLength
    );
}

export function recordBindingResolution(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  offset: usize,
  line: usize,
  column: usize,
  in name: String,
  mutableBinding: boolean,
  in typeName: String,
  inout evidence: ModuleSemanticEvidence
): void {
  let typeIdentities = Array<ModuleTypeIdentity>();
  collectTypeIdentities(
    modules,
    moduleIndex,
    typeName,
    "",
    inout typeIdentities
  );
  evidence.bindingResolutions.push(ModuleBindingResolution({
    offset,
    line,
    column,
    name: name.copyBytes(0, name.byteLength),
    mutableBinding,
    typeName: typeName.copyBytes(0, typeName.byteLength),
    typeIdentities,
  }));
}
