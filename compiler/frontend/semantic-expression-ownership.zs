import {
  NativeInitializationState,
  NativeOwnershipState,
  NativeValueBinding,
  activeTaskLoanConflict,
  addValueBinding,
  arenaBundleMoveIsAllowed,
  arenaStoreMoveIsAllowed,
  expressionCopiesObjectiveCString,
  lentCaptureBindingName,
  liveViewBindingForOwner,
  markValueBindingMoved,
  taskLoansAreLive,
  valueBindingMoveSite,
  valueBindingType,
  valueBindingInitialization,
  valueBindingIsBorrowed,
  valueBindingIsMatchBorrowed,
  valueBindingIsOwnedViewBearing,
  valueBindingOwnership,
} from "./semantic-flow-state.zs";
import {
  isKnownMatchVariant,
  typeExpressionName,
} from "./semantic-member-lookups.zs";
import {
  substituteGenericType,
  typeMovesOnOwnedUse,
  typeSupportsExplicitCopy,
} from "./semantic-type-ownership.zs";
import { typeSymbolLocation, transparentTypeName } from "./semantic-type-identities.zs";
import { genericTypeShape, nativeFunctionSignature, stringStartsWith } from "./semantic-type-shapes.zs";
import {
  ModuleResolveError,
  ModuleResolveErrorKind,
  ModuleResolveNote,
  ModuleSymbolKind,
  ResolvedModule,
  codedModuleResolutionError,
  moduleResolutionError,
} from "./semantic-model.zs";
import { ParsedModule } from "./module-symbols.zs";
import {
  ExpressionKind,
  ExpressionSyntax,
  ExpressionTree,
} from "./parser.zs";

export function identifierLookupName(in name: String): String {
  let index: usize = 0;
  while (index < name.byteLength) {
    if (name.byteAt(index) == 60) return name.copyBytes(0, index);
    index = index + 1;
  }
  return name.copyBytes(0, name.byteLength);
}

export function requireInitializedBinding(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>,
  in name: String
): void throws ModuleResolveError {
  const initialization = valueBindingInitialization(bindings, name);
  if (initialization != NativeInitializationState.initialized) {
    const message = initialization == NativeInitializationState.uninitialized
      ? `use of uninitialized value "${name}"`
      : `value "${name}" may be uninitialized on another control-flow path`;
    throw moduleResolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      message,
      tree.nodes[index].line,
      tree.nodes[index].column
    );
  }
  if (valueBindingOwnership(bindings, name) == NativeOwnershipState.available) return;
  throw movedValueError(
    module, modules, moduleIndex, bindings, name, "use",
    tree.nodes[index].line, tree.nodes[index].column, name.byteLength
  );
}

// The `action` ("use" or "capture") of `name` at `line`:`column` after it
// moved, or after it may have moved on another path, with a note at the move.
export function movedValueError(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in name: String,
  in action: String,
  line: usize,
  column: usize,
  length: usize
): ModuleResolveError {
  const maybe = valueBindingOwnership(bindings, name) == NativeOwnershipState.maybeMoved;
  const code = maybe ? "Z0202" : "Z0201";
  const message = maybe
    ? `value "${name}" may have been moved on another control-flow path`
    : `${action} of moved value "${name}"`;
  let error = codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch,
    code,
    module.path,
    message,
    line,
    column,
    length
  );
  const site = valueBindingMoveSite(bindings, name);
  if (site.line == 0) return error;
  // Only a loop reaches its own move again.
  const repeated = site.line == line && site.column == column;
  error.notes.push(ModuleResolveNote({
    path: copy module.path,
    line: site.line,
    column: site.column,
    length: site.length,
    message: repeated
      ? `"${name}" was moved here in an earlier iteration`
      : `"${name}" was moved here`,
  }));
  // `copy` is suggested only where it compiles.
  let visiting = Array<String>();
  const typeName = valueBindingType(bindings, name);
  if (typeSupportsExplicitCopy(modules, moduleIndex, typeName, visiting)) {
    error.help = repeated
      ? "copy it here, so each iteration moves its own copy"
      : "copy it at the earlier use, or copy it into a const before both";
  }
  return error;
}

export function requireInitializedOutputParameters(
  in module: ParsedModule,
  line: usize,
  column: usize,
  in bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  for (const binding of bindings) {
    if (
      binding.outputParameter
      && binding.initialization != NativeInitializationState.initialized
    ) {
      throw moduleResolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `out parameter "${binding.name}" may be uninitialized on a successful return path`,
        line,
        column
      );
    }
  }
}

export function expressionStorageRootName(
  in tree: ExpressionTree,
  index: usize
): String {
  const kind = tree.nodes[index].kind;
  if (
    kind == ExpressionKind.identifierExpression
    || kind == ExpressionKind.argumentBindingExpression
  ) return identifierLookupName(tree.nodes[index].value);
  if (
    kind == ExpressionKind.argumentReferenceExpression
    || kind == ExpressionKind.memberExpression
    || kind == ExpressionKind.indexExpression
  ) {
    if (tree.nodes[index].children.length > 0) {
      const child = tree.nodes[index].children[0];
      return expressionStorageRootName(tree, child);
    }
  }
  return "";
}

// The node naming expressionStorageRootName's root: `index` itself when it
// has none.
export function expressionStorageRootNode(
  in tree: ExpressionTree,
  index: usize
): usize {
  const kind = tree.nodes[index].kind;
  if (
    (
      kind == ExpressionKind.argumentReferenceExpression
      || kind == ExpressionKind.memberExpression
      || kind == ExpressionKind.indexExpression
    )
    && tree.nodes[index].children.length > 0
  ) return expressionStorageRootNode(tree, tree.nodes[index].children[0]);
  return index;
}

// `root`, the storage root of the expression at `index`, moved there.
export function markExpressionRootMoved(
  inout bindings: Array<NativeValueBinding>,
  in root: String,
  in tree: ExpressionTree,
  index: usize
): void {
  const at = expressionStorageRootNode(tree, index);
  markValueBindingMoved(inout bindings, root, tree.nodes[at].line, tree.nodes[at].column, root.byteLength);
}

// Plain member reads from a call or `new`: `make().box.n`. The checker lets
// the first read through only from a class, which lives to the end of its
// statement, so the path borrows as a named binding's path does.
export function expressionIsTemporaryMemberPath(
  in tree: ExpressionTree,
  index: usize
): boolean {
  let at = index;
  if (tree.nodes[at].kind != ExpressionKind.memberExpression) return false;
  while (tree.nodes[at].kind == ExpressionKind.memberExpression) {
    if (tree.nodes[at].optionalAccess || tree.nodes[at].children.length != 1) return false;
    at = tree.nodes[at].children[0];
  }
  return tree.nodes[at].kind == ExpressionKind.callExpression
    || tree.nodes[at].kind == ExpressionKind.newExpression;
}

export function requireOwnedClosureEnvironment(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String,
  line: usize,
  column: usize
): void throws ModuleResolveError {
  // This qualifier is inferred, never declared through a source type alias.
  // Avoid resolving ordinary value types on this hot ownership path.
  if (!stringStartsWith(typeName, "__z_native_function:borrowed ")) return;
  const expanded = transparentTypeName(modules, moduleIndex, typeName);
  match (nativeFunctionSignature(expanded)) {
    some(signature) => {
      if (signature.borrowedEnvironment) throw codedModuleResolutionError(
        ModuleResolveErrorKind.typeMismatch,
        "Z0212",
        module.path,
        "a borrowed capturing closure cannot become a function value; use move to own its environment",
        line,
        column,
        1
      );
    }
    none => {}
  }
}

// A closure that can run again gives away a value it captured.
function capturedMoveError(in module: ParsedModule, in capture: String, line: usize, column: usize): ModuleResolveError {
  return codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0203", module.path,
    `cannot move captured value "${capture}" out of a closure that can run again`, line, column, capture.byteLength);
}

// It captured a reference, which plain use shares.
export function sharedCaptureMoveError(
  in module: ParsedModule,
  in capture: String,
  line: usize,
  column: usize
): ModuleResolveError {
  let error = capturedMoveError(module, capture, line, column);
  error.help = `use "${capture}" without move; the closure keeps its own reference`;
  return error;
}

export function lentCaptureMoveError(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in capture: String,
  in typeName: String,
  line: usize,
  column: usize
): ModuleResolveError {
  let error = capturedMoveError(module, capture, line, column);
  let visiting = Array<String>();
  if (typeSupportsExplicitCopy(modules, moduleIndex, typeName, visiting)) {
    error.help = "copy it here, so each run has its own copy";
  }
  return error;
}

export function consumeOwnedExpressionNode(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in typeName: String,
  force: boolean,
  inout bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  try requireOwnedClosureEnvironment(
    module, modules, moduleIndex, typeName,
    tree.nodes[index].line, tree.nodes[index].column
  );
  // Contextual NSString <-> String conversion creates fresh owned storage.
  // The source reference/string is observed, not moved out of its owner.
  if (expressionCopiesObjectiveCString(bindings, tree.nodes[index].offset)) return;
  if (!force && !typeMovesOnOwnedUse(modules, moduleIndex, typeName)) return;
  const kind = tree.nodes[index].kind;
  if (
    kind == ExpressionKind.memberExpression
    && tree.nodes[index].children.length == 1
  ) {
    const receiverIndex = tree.nodes[index].children[0];
    const enumType = typeExpressionName(tree, receiverIndex);
    const variantName = identifierLookupName(tree.nodes[index].value);
    // The destination may name the enum through an alias, as a bare
    // `Option.none` returned as `type MaybeText = Option<String>` does.
    const destinationType = transparentTypeName(modules, moduleIndex, typeName);
    if (
      isKnownMatchVariant(modules, moduleIndex, enumType, variantName)
      || isKnownMatchVariant(modules, moduleIndex, destinationType, variantName)
    ) return;
  }
  let consumesWholeReceiver = false;
  if (
    kind == ExpressionKind.memberExpression
    && tree.nodes[index].children.length == 1
  ) {
    const receiverIndex = tree.nodes[index].children[0];
    if (
      tree.nodes[receiverIndex].kind == ExpressionKind.identifierExpression
      && identifierLookupName(tree.nodes[receiverIndex].value) == "this"
      && !valueBindingIsBorrowed(bindings, "this")
    ) {
      const receiverType = valueBindingType(bindings, "this");
      match (typeSymbolLocation(modules, moduleIndex, receiverType)) {
        some(location) => {
          const symbol = view modules[location.moduleIndex].symbols[
            location.symbolIndex
          ];
          if (symbol.kind == ModuleSymbolKind.structSymbol) {
            match (in symbol.typeSignature) {
              some(signature) => {
                if (!signature.customDeinit) {
                  // A generic receiver's fields have its type arguments.
                  let substitutions = Array<NativeValueBinding>();
                  match (genericTypeShape(receiverType)) {
                    some(shape) => {
                      let parameter: usize = 0;
                      while (parameter < signature.typeParameters.length && parameter < shape.arguments.length) {
                        addValueBinding(inout substitutions, signature.typeParameters[parameter], shape.arguments[parameter]);
                        parameter = parameter + 1;
                      }
                    }
                    none => {}
                  }
                  let foundField = false;
                  let otherOwnedField = false;
                  for (const field of signature.fields) {
                    const fieldType = substituteGenericType(field.typeName, substitutions);
                    if (field.name == tree.nodes[index].value) {
                      foundField = typeMovesOnOwnedUse(
                        modules,
                        location.moduleIndex,
                        fieldType
                      );
                    } else if (typeMovesOnOwnedUse(
                      modules,
                      location.moduleIndex,
                      fieldType
                    )) {
                      otherOwnedField = true;
                    }
                  }
                  consumesWholeReceiver = foundField && !otherOwnedField;
                }
              }
              none => {}
            }
          }
        }
        none => {}
      }
    }
  }
  if (
    (kind == ExpressionKind.memberExpression && !consumesWholeReceiver)
    || kind == ExpressionKind.indexExpression
  ) {
    throw codedModuleResolutionError(
      ModuleResolveErrorKind.typeMismatch,
      "Z0204",
      module.path,
      "cannot move an ownership-bearing field or element out of its owner",
      tree.nodes[index].line,
      tree.nodes[index].column,
      1
    );
  }
  const root = expressionStorageRootName(tree, index);
  if (root.byteLength == 0) return;
  const childLoan = taskLoansAreLive(bindings)
    && !arenaBundleMoveIsAllowed(bindings, tree.nodes[index].offset)
    ? activeTaskLoanConflict(bindings, root, root, false)
    : "";
  if (childLoan.byteLength > 0) {
    throw codedModuleResolutionError(
      ModuleResolveErrorKind.typeMismatch,
      "Z0704",
      module.path,
      `cannot move "${root}" while a child task borrows it`,
      tree.nodes[index].line,
      tree.nodes[index].column,
      1
    );
  }
  const liveView = liveViewBindingForOwner(bindings, root);
  if (
    liveView.byteLength > 0
    && !arenaBundleMoveIsAllowed(bindings, tree.nodes[index].offset)
  ) {
    throw moduleResolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `cannot move "${root}" while view "${liveView}" is live`,
      tree.nodes[index].line,
      tree.nodes[index].column
    );
  }
  if (
    valueBindingIsBorrowed(bindings, root)
    && !arenaBundleMoveIsAllowed(bindings, tree.nodes[index].offset)
    && !(
      valueBindingIsOwnedViewBearing(bindings, root)
      && arenaStoreMoveIsAllowed(bindings, tree.nodes[index].offset)
    )
  ) {
    const lentCapture = lentCaptureBindingName(root);
    if (valueBindingType(bindings, lentCapture) == "true") {
      throw lentCaptureMoveError(module, modules, moduleIndex, root, typeName,
        tree.nodes[index].line, tree.nodes[index].column);
    }
    let message = `cannot move borrowed parameter "${root}"`;
    if (valueBindingIsMatchBorrowed(bindings, root)) {
      message = `cannot move borrowed match binding "${root}"`;
    } else if (valueBindingIsOwnedViewBearing(bindings, root)) {
      message = `view-bearing value "${root}" can only move into the Arena that owns its views`;
    }
    throw moduleResolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      message,
      tree.nodes[index].line,
      tree.nodes[index].column
    );
  }
  markExpressionRootMoved(inout bindings, root, tree, index);
}

export function consumeOwnedExpressionSyntax(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in expression: ExpressionSyntax,
  in typeName: String,
  inout bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  match (in expression.tree) {
    some(tree) => {
      const root = tree.root;
      try consumeOwnedExpressionNode(
        module,
        modules,
        moduleIndex,
        tree,
        root,
        typeName,
        false,
        inout bindings
      );
    }
    none => {}
  }
}
