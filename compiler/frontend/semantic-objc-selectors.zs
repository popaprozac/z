import { ParsedModule } from "./module-symbols.zs";
import { ExpressionKind, ExpressionTree } from "./parser.zs";
import { ModuleFunctionSignature, ModuleMethodSignature, ModuleResolveError, ModuleResolveErrorKind, ModuleSemanticEvidence, ModuleObjCSelectorResolution, ResolvedModule, codedModuleResolutionError } from "./semantic-model.zs";
import { stringStartsWith } from "./semantic-type-shapes.zs";
import { NativeValueBinding, valueBindingType, valueBindingClassAlias } from "./semantic-flow-state.zs";
import { NativeMethodCallShape, callableMethodCallShape, activeOwnerMatchesMethod, overloadedMethodShapes, typeExpressionName } from "./semantic-member-lookups.zs";
import { typeSymbolLocation, equivalentTypes } from "./semantic-type-identities.zs";
import { nativeObjCSubclassBase } from "./semantic-objc-subclasses.zs";
import { expressionStorageRootName } from "./semantic-expression-ownership.zs";
import { requireNativeAvailability } from "./semantic-native-availability.zs";

function selectorError(in module: ParsedModule, in tree: ExpressionTree, index: usize, in message: String): ModuleResolveError {
  return codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0814", module.path, message, tree.nodes[index].line, tree.nodes[index].column, 1);
}

function sameType(in modules: Array<ResolvedModule>, moduleIndex: usize, in leftSource: String, in rightSource: String): boolean {
  // One Objective-C class can be visible through several header imports.
  // Compare native identity, preserving nullability and source-subclass identity,
  // rather than requiring both names to occupy the same module symbol slot.
  return equivalentTypes(modules, moduleIndex, leftSource, rightSource);
}

// Whether a method has the exact signature a selector registration calls.
function matchesCallback(
  in modules: Array<ResolvedModule>, moduleIndex: usize, in method: NativeMethodCallShape, in callback: ModuleFunctionSignature
): boolean {
  if (method.signature.parameterTypes.length != callback.parameterTypes.length
    || !sameType(modules, moduleIndex, method.signature.returnType, callback.returnType)) return false;
  let parameter: usize = 0;
  while (parameter < callback.parameterTypes.length) {
    if (!sameType(modules, moduleIndex, method.signature.parameterTypes[parameter], callback.parameterTypes[parameter])
      || method.signature.parameterModes[parameter] != callback.parameterModes[parameter]) return false;
    parameter = parameter + 1;
  }
  return true;
}

// Only an inline declaration reference gets evidence. Ordinary SEL values and
// bound methods cannot impersonate one; no closure is synthesized.
export function prepareObjCSelectorReferences(
  in module: ParsedModule, in modules: Array<ResolvedModule>, moduleIndex: usize,
  in tree: ExpressionTree, in arguments: Array<usize>, in method: NativeMethodCallShape,
  in bindings: Array<NativeValueBinding>, inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  for (const callback of method.objectiveCSelectorCallbacks) {
    if (callback.selectorParameter >= arguments.length || callback.targetParameter >= arguments.length) {
      const root = tree.root;
      throw selectorError(module, tree, root, "selector registration lost its target/selector arguments");
    }
    const index = arguments[callback.selectorParameter];
    const targetRoot = expressionStorageRootName(tree, arguments[callback.targetParameter]);
    const phase = valueBindingType(bindings, "__z_native_function_name");
    const identity = valueBindingClassAlias(bindings, targetRoot);
    if ((phase == "constructor" || phase == "deinit") && (targetRoot == "this" || (identity > 0 && identity == valueBindingClassAlias(bindings, "this")))) {
      const targetIndex = arguments[callback.targetParameter];
      throw selectorError(module, tree, targetIndex, "cannot register the constructing or dying native receiver as a selector target; register after new returns");
    }
    const call = view tree.nodes[index];
    if (call.kind != ExpressionKind.callExpression || call.children.length != 2) {
      throw selectorError(module, tree, index, "selector registration requires checked objc.selector(Type.method) evidence, not a bare SEL");
    }
    const callee = view tree.nodes[call.children[0]];
    if (callee.kind != ExpressionKind.memberExpression || callee.value != "selector" || callee.children.length != 1) {
      throw selectorError(module, tree, index, "selector registration requires checked objc.selector(Type.method) evidence");
    }
    const namespace = view tree.nodes[callee.children[0]];
    let imported = false;
    const shadow = valueBindingType(bindings, namespace.value);
    if (namespace.kind == ExpressionKind.identifierExpression && shadow.byteLength == 0) {
      for (const declaration of module.program.imports) {
        if (!declaration.selective && declaration.header == "std/objc" && declaration.moduleName == namespace.value) imported = true;
      }
    }
    if (!imported) throw selectorError(module, tree, index, "selector registration requires objc.selector from std/objc");
    for (const label of call.labels) {
      if (label.byteLength > 0) throw selectorError(module, tree, index, "objc.selector does not accept argument labels");
    }
    const reference = view tree.nodes[call.children[1]];
    if (reference.kind != ExpressionKind.memberExpression || reference.children.length != 1 || reference.optionalAccess) {
      throw selectorError(module, tree, index, "objc.selector expects a native subclass method declaration, Type.method, not a bound method or call");
    }
    const ownerNode = reference.children[0];
    const ownerType = typeExpressionName(tree, ownerNode);
    const root = expressionStorageRootName(tree, ownerNode);
    const bound = valueBindingType(bindings, root);
    const base = nativeObjCSubclassBase(modules, moduleIndex, ownerType);
    if (bound.byteLength > 0 || base.byteLength == 0) {
      throw selectorError(module, tree, index, "objc.selector requires an explicitly declared native subclass method with an as selector");
    }
    const location = match (typeSymbolLocation(modules, moduleIndex, ownerType)) { some(value) => value; none => throw selectorError(module, tree, index, "unknown selector owner type"); };
    let declared = false;
    match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(signature) => for (const candidate of signature.methods) {
        if (candidate.name == reference.value && candidate.objectiveCImplementationSelector.byteLength > 0 && !candidate.staticMethod) declared = true;
      }
      none => {}
    }
    if (!declared) throw selectorError(module, tree, index, "objc.selector requires an explicitly declared native subclass method with an as selector");
    let found = callableMethodCallShape(modules, moduleIndex, bindings, ownerType, reference.value, false, callback.signature.parameterTypes.length, Array<String>());
    // Of an overload set, the member with the callback's signature.
    const overloads = overloadedMethodShapes(modules, moduleIndex, ownerType, reference.value, false);
    if (overloads.length > 0) found = Option<NativeMethodCallShape>.none;
    for (const member of overloads) {
      if (member.objectiveCSelector.byteLength > 0 && matchesCallback(modules, moduleIndex, member, callback.signature)) {
        found = Option.some(copy member);
      }
    }
    const selected = match (found) {
      some(value) => value;
      none => throw selectorError(module, tree, index, "objc.selector method does not match the registration callback signature");
    };
    if (selected.visibility == "private" && !activeOwnerMatchesMethod(modules, moduleIndex, bindings, selected)) throw selectorError(module, tree, index, "selector method is private to its type");
    if (selected.visibility == "internal" && (modules[moduleIndex].packageIdentity.byteLength == 0 || modules[moduleIndex].packageIdentity != modules[selected.ownerModuleIndex].packageIdentity)) throw selectorError(module, tree, index, "selector method is internal to its package");
    const available = valueBindingType(bindings, "__z_native_available");
    try requireNativeAvailability(module, selected.objectiveCAvailability, selected.objectiveCSelector, available, reference.line, reference.column);
    if (!matchesCallback(modules, moduleIndex, selected, callback.signature)) throw selectorError(module, tree, index, "objc.selector method does not match the registration callback signature");
    if (valueBindingType(bindings, "__z_native_executor_context") != "thread.main") throw selectorError(module, tree, index, "native selector registration requires thread.main");
    evidence.objectiveCSelectors.push(ModuleObjCSelectorResolution({ offset: call.offset, line: call.line, column: call.column,
      targetOffset: tree.nodes[arguments[callback.targetParameter]].offset, ownerType, selector: copy selected.objectiveCSelector }));
  }
}

export function validateObjCSelectorTargets(
  in module: ParsedModule, in modules: Array<ResolvedModule>, moduleIndex: usize,
  in tree: ExpressionTree, in arguments: Array<usize>, in method: NativeMethodCallShape,
  in bindings: Array<NativeValueBinding>, in evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  for (const callback of method.objectiveCSelectorCallbacks) {
    const index = arguments[callback.targetParameter];
    const offset = tree.nodes[arguments[callback.selectorParameter]].offset;
    for (const plan of evidence.objectiveCSelectors) {
      if (plan.offset != offset) continue;
      const position = selectorExpressionIndex(evidence, tree.nodes[index].offset);
      const actual = position < evidence.expressionResolutions.length ? copy evidence.expressionResolutions[position].typeName : "";
      if (!sameType(modules, moduleIndex, actual, plan.ownerType)) throw selectorError(module, tree, index, `selector target must be a non-null ${plan.ownerType}, found ${actual}`);
      const phase = valueBindingType(bindings, "__z_native_function_name");
      const root = expressionStorageRootName(tree, index);
      const identity = valueBindingClassAlias(bindings, root);
      if ((phase == "constructor" || phase == "deinit") && (root == "this" || (identity > 0 && identity == valueBindingClassAlias(bindings, "this")))) {
        throw selectorError(module, tree, index, "cannot register the constructing or dying native receiver as a selector target; register after new returns");
      }
    }
  }
}

function selectorExpressionIndex(in evidence: ModuleSemanticEvidence, offset: usize): usize {
  const found = evidence.expressionResolutionIndices.get(offset);
  match (in found) { some(index) => return index; none => return evidence.expressionResolutions.length; }
}

// Responder-chain actions Apple documents that no public header declares.
function standardUndeclaredAction(in selector: String): boolean {
  return selector == "undo:" || selector == "redo:";
}

// `name:` with exactly one colon, at the end.
function actionSelectorSpelling(in selector: String): boolean {
  if (selector.byteLength < 2 || selector.byteAt(selector.byteLength - 1) != 58) return false;
  let index: usize = 0;
  while (index + 1 < selector.byteLength) {
    const byte = selector.byteAt(index);
    const letter = (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122) || byte == 95;
    if (!letter && (index == 0 || byte < 48 || byte > 57)) return false;
    index = index + 1;
  }
  return true;
}

// AppKit's action shape: `- (void)name:(id)sender`.
function actionShaped(in method: ModuleMethodSignature): boolean {
  if (method.staticMethod || method.objectiveCNativeReturnType != "void"
    || method.objectiveCParameterNativeTypes.length != 1 || !actionSelectorSpelling(method.objectiveCSelector)) return false;
  const parameter = view method.objectiveCParameterNativeTypes[0];
  return parameter == "id" || stringStartsWith(parameter, "id<")
    || (parameter.byteLength > 0 && parameter.byteAt(parameter.byteLength - 1) == 42);
}

function editDistance(in left: String, in right: String): usize {
  let previous = Array<usize>();
  let column: usize = 0;
  while (column <= right.byteLength) {
    previous.push(column);
    column = column + 1;
  }
  let row: usize = 1;
  while (row <= left.byteLength) {
    let current = Array<usize>();
    current.push(row);
    column = 1;
    while (column <= right.byteLength) {
      let best = previous[column] + 1;
      if (current[column - 1] + 1 < best) best = current[column - 1] + 1;
      let substitution = previous[column - 1];
      if (left.byteAt(row - 1) != right.byteAt(column - 1)) substitution = substitution + 1;
      if (substitution < best) best = substitution;
      current.push(best);
      column = column + 1;
    }
    previous = move current;
    row = row + 1;
  }
  return previous[right.byteLength];
}

// A nil-target action reaches whatever responder handles it, so every
// Objective-C class, protocol, and native subclass in the program counts.
// Returns none when the selector is declared, else the closest declared action
// within two edits ("" when nothing is that close).
function undeclaredActionSuggestion(in modules: Array<ResolvedModule>, in selector: String): Option<String> {
  let suggestion = "";
  let distance: usize = 3;
  for (const module of modules) {
    for (const symbol of module.symbols) {
      match (in symbol.typeSignature) {
        some(signature) => {
          for (const method of signature.methods) {
            if (!actionShaped(method)) continue;
            if (method.objectiveCSelector == selector) return Option<String>.none;
            const candidate = editDistance(selector, method.objectiveCSelector);
            if (candidate < distance) {
              distance = candidate;
              suggestion = copy method.objectiveCSelector;
            }
          }
          for (const method of signature.foreignObjCUnrepresentableMethods) {
            if (actionShaped(method) && method.objectiveCSelector == selector) return Option<String>.none;
          }
        }
        none => {}
      }
    }
  }
  return Option.some(suggestion);
}

// objc.action("copy:") names a responder-chain action for a nil target. The
// literal is checked at compile time and lowers to @selector(copy:); there is
// no runtime lookup. Registrations that take a target still need objc.selector.
export function resolveObjCActionReference(
  in module: ParsedModule, in modules: Array<ResolvedModule>, in tree: ExpressionTree, index: usize,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  const call = view tree.nodes[index];
  for (const label of call.labels) {
    if (label.byteLength > 0) throw selectorError(module, tree, index, "objc.action does not accept argument labels");
  }
  if (call.children.length != 2 || tree.nodes[call.children[1]].kind != ExpressionKind.stringExpression) {
    throw selectorError(module, tree, index, "objc.action expects one string literal naming an action selector, such as \"copy:\"");
  }
  const literal = call.children[1];
  const selector = view tree.nodes[literal].value;
  if (!actionSelectorSpelling(selector)) {
    throw selectorError(module, tree, literal, `objc.action expects a one-argument action selector such as "copy:", found "${selector}"`);
  }
  for (const plan of evidence.objectiveCSelectors) {
    if (plan.offset == call.offset && plan.line == call.line && plan.column == call.column) return;
  }
  if (!standardUndeclaredAction(selector)) {
    match (undeclaredActionSuggestion(modules, selector)) {
      some(suggestion) => {
        let message = `no imported class or protocol declares action "${selector}"`;
        if (suggestion.byteLength > 0) message = `${message}; did you mean "${suggestion}"?`;
        throw selectorError(module, tree, literal, message);
      }
      none => {}
    }
  }
  evidence.objectiveCSelectors.push(ModuleObjCSelectorResolution({ offset: call.offset, line: call.line, column: call.column,
    targetOffset: 0, ownerType: "", selector: copy selector }));
}
