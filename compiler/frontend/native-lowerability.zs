import {
  AggregateDeclaration,
  DeclarationKind,
  ExpressionKind,
  ExpressionSyntax,
  ExpressionTree,
  FunctionDeclaration,
  Parameter,
  ParameterMode,
  Program,
  ReceiverMode,
  Statement,
  StatementArena,
  StatementKind,
  TypeParameter,
} from "./parser.zs";
import { checkInterrupted } from "./check-interrupt.zs";
import { ParsedModule } from "./module-symbols.zs";
import { isNativeThreadBinding } from "./native-thread-shape.zs";
import { functionUsesReturnedMatchTailAwait } from "./native-tail-match-shape.zs";
import { asyncClosureBodyRunsAsFrame, asyncClosureFrameHoldsBody, statementHoistedScopes, statementRunsValueScope, closureOwnedStatements, hopCapturesReceiver, mainPlacementThreadNames, nestedClosureMainTask, normalizeMainHops, normalizeMainPlacements, normalizeWorkerHops, workerHops, functionAwaitsStreamStep, functionRunsMatchPrelude, functionContainsFrameDelay, functionContainsFrameSpawn, functionContainsNamedScope, functionSpawnsTask, functionUsesGeneralFrame, functionUsesYieldFrame, generalFrameRejection, isFrameSchedulerYield, mainAffineUsesGeneralFrame } from "./async-yield-shape.zs";
import {
  fixedArrayShape,
  genericTypeShape,
  isIntegerTypeName,
  isPlainValueTypeName,
  nativeFunctionSignature,
  nullableTargetType,
  stringStartsWith,
} from "./semantic-type-shapes.zs";
import { typeHasCleanup, typeIsNativeFormattable, typeIsNativeObjCReference, typeIsThreadTransferable } from "./semantic-type-ownership.zs";
import { channelTypeKind, programUsesChannels } from "./channel-shapes.zs";
import { declaredMethodName } from "./semantic-overloads.zs";
import { expressionResolutionIndex, iteratorStepKey, staticMethodValueAt } from "./semantic-evidence.zs";
import { iteratorElementType, symbolIsZTrait, transparentTypeName, typeSymbolLocation } from "./semantic-type-identities.zs";
import { typeMentionsParameter } from "./semantic-generic-inference.zs";
import { aggregateFieldShape } from "./semantic-member-lookups.zs";
import { collectionHasLength, iterationElementType } from "./semantic-intrinsics.zs";
import { isNativeObjectiveCStringType, verifiedForeignNumericUnderlyingType } from "./semantic-expression-types.zs";
import {
  ModuleCallResolution,
  ModuleFunctionSignature,
  ModuleGraph,
  ModuleResolveError,
  ResolvedModule,
  ModuleResolveErrorKind,
  ModuleSemanticEvidence,
  ModuleSymbolKind,
  codedModuleResolutionError,
} from "./semantic-model.zs";

function loweringBoundary(
  in path: String,
  in code: String,
  in message: String,
  line: usize,
  column: usize,
  length: usize
): ModuleResolveError {
  return codedModuleResolutionError(
    ModuleResolveErrorKind.unsupportedLowering,
    code,
    path,
    message,
    line,
    column,
    length
  );
}

function validateMainTimerExpression(
  in program: Program, in arena: StatementArena, in tree: ExpressionTree,
  index: usize, in path: String
): void throws ModuleResolveError {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.closureExpression) return;
  if (node.kind == ExpressionKind.awaitExpression && node.children.length == 1) {
    const call = node.children[0];
    if (tree.nodes[call].kind == ExpressionKind.callExpression && tree.nodes[call].children.length == 2) {
      const callee = tree.nodes[call].children[0];
      if (tree.nodes[callee].kind == ExpressionKind.identifierExpression) {
        for (const imported of program.imports) {
          if (imported.header != "std/time") continue;
          for (const binding of imported.bindings) {
            if (binding.importedName == "delay" && binding.localName == tree.nodes[callee].value) {
              throw loweringBoundary(path, "Z0700",
                "direct timer awaits in main require a resumable native entry frame, which is not implemented yet; z check and the Stage 0 runner support this shape",
                node.line, node.column, 5);
            }
          }
        }
      }
    }
  }
  for (const child of node.children) { try validateMainTimerExpression(program, arena, tree, child, path); }
  for (const child of node.statements) { try validateMainTimerStatement(program, arena, child, path); }
}

function validateMainTimerStatement(
  in program: Program, in arena: StatementArena, index: usize, in path: String
): void throws ModuleResolveError {
  match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const root = tree.root;
        try validateMainTimerExpression(program, arena, tree, root, path);
      }
      none => {}
    }
    none => {}
  }
  for (const child of arena.nodes[index].children) { try validateMainTimerStatement(program, arena, child, path); }
}

function stringContains(in value: String, in candidate: String): boolean {
  if (candidate.byteLength == 0) return true;
  if (candidate.byteLength > value.byteLength) return false;
  let start: usize = 0;
  while (start + candidate.byteLength <= value.byteLength) {
    let offset: usize = 0;
    while (
      offset < candidate.byteLength
      && value.byteAt(start + offset) == candidate.byteAt(offset)
    ) {
      offset = offset + 1;
    }
    if (offset == candidate.byteLength) return true;
    start = start + 1;
  }
  return false;
}

function nativeFixedArrayTypeSupported(in name: String): boolean {
  return match (fixedArrayShape(name)) {
    some(_) => true;
    none => false;
  };
}

function typeUsesGeneric(in name: String, in base: String): boolean {
  return stringContains(name, `${base}<`);
}


function nativeOwnerExecutorAffinity(
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in owner: String
): String {
  if (owner.byteLength == 0 || moduleIndex >= modules.length) return "";
  for (const aggregate of modules[moduleIndex].program.aggregates) {
    if (aggregate.name != owner) continue;
    return aggregate.executorAffinity.copyBytes(
      0,
      aggregate.executorAffinity.byteLength
    );
  }
  return "";
}

function nativeTemplateInterpolationTypeSupported(in name: String): boolean {
  return name == "String"
    || name == "view String"
    || name == "cstring"
    || name == "view cstring"
    || name == "boolean"
    || isIntegerTypeName(name)
    || name == "f64";
}

function nativeExplicitCopyTypeSupported(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in name: String
): boolean {
  if (stringStartsWith(name, "readonly ")) {
    const target = name.copyBytes(9, name.byteLength);
    return nativeExplicitCopyTypeSupported(graph, moduleIndex, target);
  }
  // A view of a value that owns storage copies what it looks at. A view of a
  // number, boolean, or vector has no copy lowering yet.
  if (stringStartsWith(name, "view ") && name.byteLength > 5) {
    const viewedSource = name.copyBytes(5, name.byteLength);
    const viewed = transparentTypeName(graph.modules, moduleIndex, viewedSource);
    if (viewed == "cstring" || isPlainValueTypeName(viewed)) return false;
    return nativeExplicitCopyTypeSupported(graph, moduleIndex, viewed);
  }
  const actual = transparentTypeName(graph.modules, moduleIndex, name);
  if (actual != name) return nativeExplicitCopyTypeSupported(graph, moduleIndex, actual);
  match (fixedArrayShape(name)) {
    some(shape) => return nativeExplicitCopyTypeSupported(
      graph,
      moduleIndex,
      shape.elementType
    );
    none => {}
  }
  if (
    name == "String"
    || name == "cstring"
    || isPlainValueTypeName(name)
  ) return true;
  // A shared value copies by retaining it.
  if (
    typeIsNativeObjCReference(graph.modules, moduleIndex, name)
    || stringStartsWith(name, "Weak<")
    || stringStartsWith(name, "Sender<")
    || stringStartsWith(name, "SyncSender<")
    || stringStartsWith(name, "OneshotSender<")
    || stringStartsWith(name, "__z_native_function:")
  ) return true;
  match (nativeFunctionSignature(name)) {
    some(_) => return true;
    none => {}
  }
  match (genericTypeShape(name)) {
    some(generic) => {
      if (
        (generic.base == "Array" || generic.base == "Option")
        && generic.arguments.length == 1
      ) {
        return nativeExplicitCopyTypeSupported(
          graph,
          moduleIndex,
          generic.arguments[0]
        );
      }
    }
    none => {}
  }
  // An instance of a source generic struct or enum copies as its declaration.
  match (typeSymbolLocation(graph.modules, moduleIndex, name)) {
    some(location) => {
      const kind = graph.modules[location.moduleIndex].symbols[
        location.symbolIndex
      ].kind;
      return kind == ModuleSymbolKind.structSymbol
        || kind == ModuleSymbolKind.enumSymbol
        || kind == ModuleSymbolKind.classSymbol;
    }
    none => return false;
  }
}

function expressionIsStructSpreadCapability(
  in tree: ExpressionTree,
  index: usize
): boolean {
  for (const candidate of tree.nodes) {
    if (
      candidate.kind == ExpressionKind.objectExpression
      && candidate.labels.length > 0
      && candidate.labels[0] == "..."
      && candidate.children.length > 0
      && candidate.children[0] == index
    ) return true;
  }
  return false;
}

// The C++ value tier executes copyable values held directly, in fields, and
// in calls. Move-only values (`std::move` at Z move points) and C++ values
// inside unions (Option, Result, enum payloads) or containers are later tiers.
function cxxValueTierLimit(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in typeName: String,
  contained: boolean,
  depth: usize
): String {
  if (depth > 8 || typeName.byteLength == 0) return "";
  let name = typeName.copyBytes(0, typeName.byteLength);
  if (stringStartsWith(name, "view ")) name = name.copyBytes(5, name.byteLength);
  if (stringStartsWith(name, "readonly ")) name = name.copyBytes(9, name.byteLength);
  const nullable = nullableTargetType(name);
  if (nullable.byteLength > 0) {
    return cxxValueTierLimit(graph, moduleIndex, nullable, true, depth + 1);
  }
  match (fixedArrayShape(name)) {
    some(shape) => return cxxValueTierLimit(graph, moduleIndex, shape.elementType, true, depth + 1);
    none => {}
  }
  match (genericTypeShape(name)) {
    some(generic) => {
      // An Array constructs, moves, and destroys C++ elements in place; an
      // Option or Result is a C++-payload enum like a Z enum.
      const elementStorage = (generic.base == "Array" && generic.arguments.length == 1)
        || generic.base == "Option" || generic.base == "Result";
      // A Map constructs, moves, and destroys C++ values in its entries; its
      // keys hash and compare Z values only.
      if (generic.base == "Map" && generic.arguments.length == 2) {
        const keyLimit = cxxValueTierLimit(graph, moduleIndex, generic.arguments[0], true, depth + 1);
        if (keyLimit.byteLength > 0) return keyLimit;
        return cxxValueTierLimit(graph, moduleIndex, generic.arguments[1], false, depth + 1);
      }
      for (const argument of generic.arguments) {
        const limit = cxxValueTierLimit(graph, moduleIndex, argument, !elementStorage, depth + 1);
        if (limit.byteLength > 0) return limit;
      }
      return "";
    }
    none => {}
  }
  match (typeSymbolLocation(graph.modules, moduleIndex, name)) {
    some(location) => {
      match (in graph.modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
        some(signature) => {
          if (signature.foreignKind == "value" || signature.foreignKind == "moveValue") {
            if (!contained) return "";
            return `C++ value "${signature.foreignNativeName}" stored in a class, Option, Result, enum payload, or collection is not executable in the native compiler yet`;
          }
          if (signature.foreignNativeName.byteLength > 0) return "";
          // A class instance is heap storage freed without C++ member destructors.
          const heapOwned = contained
            || graph.modules[location.moduleIndex].symbols[location.symbolIndex].kind
              == ModuleSymbolKind.classSymbol;
          for (const field of signature.fields) {
            const limit = cxxValueTierLimit(graph, location.moduleIndex, field.typeName, heapOwned, depth + 1);
            if (limit.byteLength > 0) return limit;
          }
          // A Z enum with a C++ payload is a C++ struct with an explicit
          // union lifetime; its payloads are storage like struct fields.
          for (const variant of signature.variants) {
            const limit = cxxValueTierLimit(graph, location.moduleIndex, variant.payloadType, heapOwned, depth + 1);
            if (limit.byteLength > 0) return limit;
          }
        }
        none => {}
      }
    }
    none => {}
  }
  return "";
}

// An async function whose result, error, or by-value parameter holds a C++
// value takes the general frame, which constructs and destroys C++ frame
// storage. Mirrors asyncSignatureHoldsCxx (lowering).
function nativeAsyncSignatureHoldsCxx(
  in graph: ModuleGraph, moduleIndex: usize, in declaration: FunctionDeclaration
): boolean {
  if (!declaration.asynchronous) return false;
  if (nativeTypeNameHoldsCxx(graph, moduleIndex, declaration.returnType.name, 0)) return true;
  match (in declaration.errorType) {
    some(errorType) => {
      if (nativeTypeNameHoldsCxx(graph, moduleIndex, errorType.name, 0)) return true;
    }
    none => {}
  }
  for (const parameter of declaration.parameters) {
    if (parameter.mode == ParameterMode.value
      && nativeTypeNameHoldsCxx(graph, moduleIndex, parameter.type.name, 0)) return true;
  }
  return false;
}

// A value holding a C++ value inline: directly, in struct fields, or in enum,
// Option, and Result payloads (collections and classes hold it on the heap).
function nativeTypeNameHoldsCxx(
  in graph: ModuleGraph, moduleIndex: usize, in typeName: String, depth: usize
): boolean {
  if (depth > 8 || typeName.byteLength == 0) return false;
  let name = typeName.copyBytes(0, typeName.byteLength);
  if (stringStartsWith(name, "readonly ")) name = name.copyBytes(9, name.byteLength);
  if (stringStartsWith(name, "view ")) return false;
  const nullable = nullableTargetType(name);
  if (nullable.byteLength > 0) return nativeTypeNameHoldsCxx(graph, moduleIndex, nullable, depth + 1);
  match (genericTypeShape(name)) {
    some(generic) => {
      if (generic.base != "Option" && generic.base != "Result") return false;
      for (const argument of generic.arguments) {
        if (nativeTypeNameHoldsCxx(graph, moduleIndex, argument, depth + 1)) return true;
      }
      return false;
    }
    none => {}
  }
  const location = match (typeSymbolLocation(graph.modules, moduleIndex, name)) {
    some(found) => found;
    none => return false;
  };
  const symbol = view graph.modules[location.moduleIndex].symbols[location.symbolIndex];
  if (symbol.kind == ModuleSymbolKind.classSymbol) return false;
  match (in symbol.typeSignature) {
    some(signature) => {
      if (signature.foreignKind == "value" || signature.foreignKind == "moveValue") return true;
      if (signature.foreignNativeName.byteLength > 0) return false;
      for (const field of signature.fields) {
        if (nativeTypeNameHoldsCxx(graph, location.moduleIndex, field.typeName, depth + 1)) return true;
      }
      for (const variant of signature.variants) {
        if (nativeTypeNameHoldsCxx(graph, location.moduleIndex, variant.payloadType, depth + 1)) return true;
      }
    }
    none => {}
  }
  return false;
}

// An async function whose body yields and returns an AsyncGenerator.
function nativeAsyncGeneratorBody(in declaration: FunctionDeclaration): boolean {
  if (!declaration.asynchronous || !stringStartsWith(declaration.returnType.name, "AsyncGenerator<")) return false;
  for (const node of declaration.body.nodes) {
    if (node.kind == StatementKind.yieldStatement) return true;
  }
  return false;
}

function moduleUsesCxxValues(in graph: ModuleGraph, moduleIndex: usize): boolean {
  for (const symbol of graph.modules[moduleIndex].symbols) {
    match (in symbol.typeSignature) {
      some(signature) => {
        if (signature.foreignKind == "value" || signature.foreignKind == "moveValue") return true;
      }
      none => {}
    }
  }
  return false;
}

function validateNativeCxxValueTypeName(
  in path: String,
  in graph: ModuleGraph,
  moduleIndex: usize,
  in typeName: String,
  line: usize,
  column: usize,
  length: usize
): void throws ModuleResolveError {
  const limit = cxxValueTierLimit(graph, moduleIndex, typeName, false, 0);
  if (limit.byteLength == 0) return;
  throw loweringBoundary(path, "Z1000", limit, line, column, length);
}

// Whether `index` awaits in its own expression, outside any closure.
function expressionAwaits(in tree: ExpressionTree, index: usize): boolean {
  if (tree.nodes[index].kind == ExpressionKind.awaitExpression) return true;
  if (tree.nodes[index].kind == ExpressionKind.closureExpression) return false;
  for (const child of tree.nodes[index].children) {
    if (expressionAwaits(tree, child)) return true;
  }
  return false;
}

function expressionSourceLength(
  in tree: ExpressionTree,
  index: usize
): usize {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.identifierExpression) {
    return node.value.byteLength;
  }
  if (
    node.kind == ExpressionKind.memberExpression
    && node.children.length == 1
  ) {
    return expressionSourceLength(tree, node.children[0])
      + 1
      + node.value.byteLength;
  }
  if (node.value.byteLength > 0) return node.value.byteLength;
  return 1;
}

function expressionTreeContainsSuspension(
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize
): boolean {
  if (
    tree.nodes[index].kind == ExpressionKind.awaitExpression
    || tree.nodes[index].kind == ExpressionKind.executorPlacementExpression
  ) return true;
  if (tree.nodes[index].kind == ExpressionKind.closureExpression) return false;
  for (const statement of tree.nodes[index].statements) {
    if (statementContainsSuspension(arena, statement)) return true;
  }
  for (const child of tree.nodes[index].children) {
    if (expressionTreeContainsSuspension(arena, tree, child)) return true;
  }
  return false;
}

function statementContainsSuspension(
  in arena: StatementArena,
  index: usize
): boolean {
  if (
    arena.nodes[index].kind == StatementKind.asyncScopeStatement
    || arena.nodes[index].kind == StatementKind.forAwaitStatement
    || arena.nodes[index].kind == StatementKind.forTryAwaitStatement
  ) return true;
  match (in arena.nodes[index].expression) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        const root = tree.root;
        if (expressionTreeContainsSuspension(arena, tree, root)) return true;
      }
      none => {}
    }
    none => {}
  }
  match (in arena.nodes[index].secondExpression) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        const root = tree.root;
        if (expressionTreeContainsSuspension(arena, tree, root)) return true;
      }
      none => {}
    }
    none => {}
  }
  for (const child of arena.nodes[index].children) {
    if (statementContainsSuspension(arena, child)) return true;
  }
  return false;
}

// Whether a statement yields, or anything nested in its statements or in
// the statements its expressions hold (a match arm's body) does.
function statementContainsYield(in arena: StatementArena, index: usize): boolean {
  if (arena.nodes[index].kind == StatementKind.yieldStatement) return true;
  for (const child of arena.nodes[index].children) {
    if (statementContainsYield(arena, child)) return true;
  }
  return expressionHoldsYield(arena, arena.nodes[index].expression, false, false)
    || expressionHoldsYield(arena, arena.nodes[index].secondExpression, false, false);
}

// Whether a statement the expression holds yields. `matchArmsOnly` looks
// only in the arms of a match that produces a value; `statementMatch` says
// the match at the root is a statement, which produces none.
function expressionHoldsYield(
  in arena: StatementArena, in syntax: Option<ExpressionSyntax>, matchArmsOnly: boolean, statementMatch: boolean
): boolean {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        let node: usize = 0;
        while (node < tree.nodes.length) {
          if (!matchArmsOnly) {
            for (const held of tree.nodes[node].statements) {
              if (statementContainsYield(arena, held)) return true;
            }
          } else if (tree.nodes[node].kind == ExpressionKind.matchExpression
            && !(statementMatch && node == tree.root)) {
            for (const arm of tree.nodes[node].children) {
              for (const held of tree.nodes[arm].statements) {
                if (statementContainsYield(arena, held)) return true;
              }
            }
          }
          node = node + 1;
        }
      }
      none => {}
    }
    none => {}
  }
  return false;
}

// A generator's frame stores one binding per name, and a `yield` resumes at
// a statement, not inside a value. Stage 0 has both rules, in these words.
function validateGeneratorFrameShape(
  in path: String, in declaration: FunctionDeclaration
): void throws ModuleResolveError {
  let names = Array<String>();
  for (const parameter of declaration.parameters) {
    names.push(copy parameter.name);
  }
  const closureOwned = closureOwnedStatements(declaration.body);
  let index: usize = 0;
  while (index < declaration.body.nodes.length) {
    const statement = view declaration.body.nodes[index];
    if (!closureOwned[index]) {
      const statementMatch = statement.kind == StatementKind.matchStatement;
      if (expressionHoldsYield(declaration.body, statement.expression, true, statementMatch)
        || expressionHoldsYield(declaration.body, statement.secondExpression, true, false)) {
        throw loweringBoundary(path, "Z1000",
          "yield inside a value-producing match expression is deferred beyond the persistent match-statement tier",
          statement.line, statement.column, 5);
      }
      if (statement.kind == StatementKind.variableStatement) {
        for (const name of names) {
          if (name == statement.name) {
            throw loweringBoundary(path, "Z1000",
              `generator frame binding "${name}" shadows another stored binding`,
              statement.nameLine, statement.nameColumn, name.byteLength);
          }
        }
        names.push(copy statement.name);
      }
    }
    index = index + 1;
  }
}

function functionContainsSuspension(in declaration: FunctionDeclaration): boolean {
  for (const root of declaration.body.roots) {
    if (statementContainsSuspension(declaration.body, root)) return true;
  }
  return false;
}

function importedStandardBinding(
  in program: Program,
  in header: String,
  in importedName: String,
  in localName: String
): boolean {
  for (const declaration of program.imports) {
    if (declaration.header != header) continue;
    for (const binding of declaration.bindings) {
      if (
        binding.importedName == importedName
        && binding.localName == localName
      ) return true;
    }
  }
  return false;
}

function expressionIsSchedulerYieldAwait(
  in program: Program,
  in tree: ExpressionTree,
  index: usize
): boolean {
  if (
    tree.nodes[index].kind != ExpressionKind.awaitExpression
    || tree.nodes[index].children.length != 1
  ) return false;
  const operation = tree.nodes[index].children[0];
  if (
    tree.nodes[operation].kind != ExpressionKind.callExpression
    || tree.nodes[operation].children.length != 1
  ) return false;
  const callee = tree.nodes[operation].children[0];
  if (
    tree.nodes[callee].kind != ExpressionKind.memberExpression
    || tree.nodes[callee].value != "yield"
    || tree.nodes[callee].children.length != 1
  ) return false;
  const namespace = tree.nodes[callee].children[0];
  return tree.nodes[namespace].kind == ExpressionKind.identifierExpression
    && importedStandardBinding(
      program,
      "std/async",
      "scheduler",
      tree.nodes[namespace].value
    );
}

function statementIsSchedulerYieldAwait(
  in program: Program,
  in arena: StatementArena,
  index: usize
): boolean {
  if (arena.nodes[index].kind != StatementKind.expressionStatement) {
    return false;
  }
  return match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const root = tree.root;
        select expressionIsSchedulerYieldAwait(program, tree, root);
      }
      none => false;
    }
    none => false;
  };
}

function functionUsesFirstTierSchedulerYield(
  in program: Program,
  in declaration: FunctionDeclaration
): boolean {
  if (declaration.body.roots.length < 2) return false;
  const firstRoot = declaration.body.roots[0];
  if (!statementIsSchedulerYieldAwait(
    program,
    declaration.body,
    firstRoot
  )) return false;
  let rootIndex: usize = 1;
  while (rootIndex < declaration.body.roots.length) {
    const root = declaration.body.roots[rootIndex];
    if (statementContainsSuspension(
      declaration.body,
      root
    )) return false;
    rootIndex = rootIndex + 1;
  }
  return true;
}

function statementIsFirstTierTailAwait(
  in arena: StatementArena,
  index: usize
): boolean {
  if (arena.nodes[index].kind != StatementKind.returnStatement) {
    return false;
  }
  match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        let awaitRoot = tree.root;
        if (
          (
            tree.nodes[awaitRoot].kind == ExpressionKind.tryExpression
            || tree.nodes[awaitRoot].kind
              == ExpressionKind.attemptExpression
          )
          && tree.nodes[awaitRoot].children.length == 1
        ) awaitRoot = tree.nodes[awaitRoot].children[0];
        if (
          tree.nodes[awaitRoot].kind != ExpressionKind.awaitExpression
          || tree.nodes[awaitRoot].children.length != 1
        ) return false;
        const operation = tree.nodes[awaitRoot].children[0];
        if (
          tree.nodes[operation].kind != ExpressionKind.callExpression
          || tree.nodes[operation].children.length == 0
        ) return false;
        // A `try` among the operands can fail before the await; the general
        // frame runs it and propagates its failure.
        if (expressionHoldsTry(tree, operation)) return false;
        const callee = tree.nodes[operation].children[0];
        return tree.nodes[callee].kind
            == ExpressionKind.identifierExpression
          || tree.nodes[callee].kind
            == ExpressionKind.memberExpression;
      }
      none => return false;
    }
    none => return false;
  }
}

// Whether a `try` sits in the expression, outside its closures.
function expressionHoldsTry(in tree: ExpressionTree, index: usize): boolean {
  if (tree.nodes[index].kind == ExpressionKind.tryExpression) return true;
  if (tree.nodes[index].kind == ExpressionKind.closureExpression) return false;
  for (const child of tree.nodes[index].children) {
    if (expressionHoldsTry(tree, child)) return true;
  }
  return false;
}

function functionUsesFirstTierTailAwait(
  in declaration: FunctionDeclaration
): boolean {
  if (declaration.body.roots.length != 1) return false;
  const root = declaration.body.roots[0];
  return statementIsFirstTierTailAwait(
    declaration.body,
    root
  );
}

function functionUsesFirstTierPlacedAsyncMethodTailAwait(
  moduleIndex: usize,
  in graph: ModuleGraph,
  in declaration: FunctionDeclaration
): boolean {
  if (
    moduleIndex >= graph.modules.length
    || declaration.body.roots.length != 1
  ) return false;
  const root = declaration.body.roots[0];
  if (
    declaration.body.nodes[root].kind != StatementKind.returnStatement
  ) return false;
  return match (in declaration.body.nodes[root].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const placement = tree.root;
        if (
          tree.nodes[placement].kind
            != ExpressionKind.executorPlacementExpression
          || tree.nodes[placement].value != "await"
          || tree.nodes[placement].labels.length < 3
          || tree.nodes[placement].labels[2] != "call"
          || tree.nodes[placement].children.length != 3
        ) return false;
        const operation = tree.nodes[placement].children[2];
        if (
          tree.nodes[operation].kind != ExpressionKind.callExpression
          || tree.nodes[operation].children.length == 0
        ) return false;
        const callee = tree.nodes[operation].children[0];
        if (
          tree.nodes[callee].kind != ExpressionKind.memberExpression
        ) return false;
        for (const resolution of graph.modules[moduleIndex]
          .semanticEvidence.callResolutions) {
          if (
            resolution.offset == tree.nodes[operation].offset
            && resolution.line == tree.nodes[operation].line
            && resolution.column == tree.nodes[operation].column
          ) return resolution.asynchronous
              && resolution.kind == "method";
        }
        return false;
      }
      none => false;
    }
    none => false;
  };
}

function functionUsesFirstTierPlacedAsyncFunctionTailAwaitSyntax(
  in declaration: FunctionDeclaration
): boolean {
  if (declaration.body.roots.length != 1) return false;
  const root = declaration.body.roots[0];
  if (
    declaration.body.nodes[root].kind != StatementKind.returnStatement
  ) return false;
  return match (in declaration.body.nodes[root].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const placement = tree.root;
        if (
          tree.nodes[placement].kind
            != ExpressionKind.executorPlacementExpression
          || tree.nodes[placement].value != "await"
          || tree.nodes[placement].labels.length < 3
          || tree.nodes[placement].labels[2] != "call"
          || tree.nodes[placement].children.length != 3
        ) return false;
        const operation = tree.nodes[placement].children[2];
        if (
          tree.nodes[operation].kind != ExpressionKind.callExpression
          || tree.nodes[operation].children.length == 0
        ) return false;
        const callee = tree.nodes[operation].children[0];
        return tree.nodes[callee].kind
          == ExpressionKind.identifierExpression;
      }
      none => false;
    }
    none => false;
  };
}

function placedAsyncFunctionCallIsTaskifiable(
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in tree: ExpressionTree,
  callIndex: usize
): boolean {
  if (moduleIndex >= graph.modules.length) return false;
  for (const resolution of graph.modules[moduleIndex]
    .semanticEvidence.callResolutions) {
    if (
      resolution.offset != tree.nodes[callIndex].offset
      || resolution.line != tree.nodes[callIndex].line
      || resolution.column != tree.nodes[callIndex].column
    ) continue;
    if (
      !resolution.asynchronous
      || resolution.kind != "function"
    ) return false;
    const targetModule = parsedModuleIndexForGraphModule(
      modules,
      graph,
      resolution.targetModuleIndex
    );
    if (targetModule >= modules.length) return false;
    let targetName = resolution.targetName.copyBytes(
      0,
      resolution.targetName.byteLength
    );
    if (
      resolution.targetModuleIndex < graph.modules.length
      && resolution.targetSymbolIndex < graph.modules[
        resolution.targetModuleIndex
      ].symbols.length
    ) {
      targetName = graph.modules[resolution.targetModuleIndex]
        .symbols[resolution.targetSymbolIndex].name.copyBytes(
          0,
          graph.modules[resolution.targetModuleIndex]
            .symbols[resolution.targetSymbolIndex].name.byteLength
        );
    }
    const targetOffset = resolvedTargetOffset(graph, resolution);
    for (const target of modules[targetModule].program.functions) {
      if (target.name != targetName || (targetOffset > 0 && target.offset != targetOffset)) continue;
      for (const targetRoot of target.body.roots) {
        if (
          statementContainsSuspension(target.body, targetRoot)
          && target.body.nodes[targetRoot].kind
            != StatementKind.expressionStatement
        ) return false;
      }
      return true;
    }
    return false;
  }
  return false;
}

// The offset of the overload member a call resolved to, or 0 for a name with
// one declaration: members of a set share their name.
function resolvedTargetOffset(in graph: ModuleGraph, in resolution: ModuleCallResolution): usize {
  if (
    resolution.targetModuleIndex >= graph.modules.length
    || resolution.targetSymbolIndex >= graph.modules[resolution.targetModuleIndex].symbols.length
  ) return 0;
  const symbol = view graph.modules[resolution.targetModuleIndex].symbols[resolution.targetSymbolIndex];
  return symbol.overloaded ? symbol.offset : 0;
}

function placedAsyncCallIsTaskifiable(
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in tree: ExpressionTree,
  callIndex: usize
): boolean {
  if (
    moduleIndex >= graph.modules.length
    || tree.nodes[callIndex].kind != ExpressionKind.callExpression
    || tree.nodes[callIndex].children.length == 0
  ) return false;
  const callee = tree.nodes[callIndex].children[0];
  if (
    tree.nodes[callee].kind == ExpressionKind.identifierExpression
  ) return placedAsyncFunctionCallIsTaskifiable(
      moduleIndex,
      modules,
      graph,
      tree,
      callIndex
    );
  if (tree.nodes[callee].kind != ExpressionKind.memberExpression) {
    return false;
  }
  for (const resolution of graph.modules[moduleIndex]
    .semanticEvidence.callResolutions) {
    if (
      resolution.offset == tree.nodes[callIndex].offset
      && resolution.line == tree.nodes[callIndex].line
      && resolution.column == tree.nodes[callIndex].column
    ) return resolution.asynchronous && resolution.kind == "method";
  }
  return false;
}

function functionUsesFirstTierPlacedAsyncFunctionTailAwait(
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in declaration: FunctionDeclaration
): boolean {
  if (
    moduleIndex >= graph.modules.length
    || !functionUsesFirstTierPlacedAsyncFunctionTailAwaitSyntax(
      declaration
    )
  ) return false;
  const root = declaration.body.roots[0];
  if (
    declaration.body.nodes[root].kind != StatementKind.returnStatement
  ) return false;
  return match (in declaration.body.nodes[root].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const placement = tree.root;
        if (
          tree.nodes[placement].kind
            != ExpressionKind.executorPlacementExpression
          || tree.nodes[placement].value != "await"
          || tree.nodes[placement].labels.length < 3
          || tree.nodes[placement].labels[2] != "call"
          || tree.nodes[placement].children.length != 3
        ) return false;
        const operation = tree.nodes[placement].children[2];
        if (
          tree.nodes[operation].kind != ExpressionKind.callExpression
          || tree.nodes[operation].children.length == 0
        ) return false;
        const callee = tree.nodes[operation].children[0];
        if (
          tree.nodes[callee].kind != ExpressionKind.identifierExpression
        ) return false;
        return placedAsyncFunctionCallIsTaskifiable(
          moduleIndex,
          modules,
          graph,
          tree,
          operation
        );
      }
      none => false;
    }
    none => false;
  };
}

function statementIsFirstTierPlacedAsyncAwaitLocalSyntax(
  in arena: StatementArena,
  index: usize
): boolean {
  if (arena.nodes[index].kind != StatementKind.variableStatement) {
    return false;
  }
  return match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        let placement = tree.root;
        if (
          (
            tree.nodes[placement].kind == ExpressionKind.tryExpression
            || tree.nodes[placement].kind
              == ExpressionKind.attemptExpression
          )
          && tree.nodes[placement].children.length == 1
        ) placement = tree.nodes[placement].children[0];
        if (
          tree.nodes[placement].kind
            != ExpressionKind.executorPlacementExpression
          || tree.nodes[placement].value != "await"
          || tree.nodes[placement].labels.length < 3
          || tree.nodes[placement].labels[2] != "call"
          || tree.nodes[placement].children.length != 3
        ) return false;
        const operation = tree.nodes[placement].children[2];
        if (
          tree.nodes[operation].kind != ExpressionKind.callExpression
          || tree.nodes[operation].children.length == 0
        ) return false;
        const callee = tree.nodes[operation].children[0];
        for (const child of tree.nodes[placement].children) {
          if (expressionTreeContainsSuspension(
            arena,
            tree,
            child
          )) return false;
        }
        return tree.nodes[callee].kind
            == ExpressionKind.identifierExpression
          || tree.nodes[callee].kind
            == ExpressionKind.memberExpression;
      }
      none => false;
    }
    none => false;
  };
}

function functionUsesFirstTierPlacedAsyncLinearAwaitSyntax(
  in declaration: FunctionDeclaration
): boolean {
  if (declaration.body.roots.length < 2) return false;
  let awaitCount: usize = 0;
  for (const root of declaration.body.roots) {
    if (statementIsFirstTierPlacedAsyncAwaitLocalSyntax(
      declaration.body,
      root
    )) {
      awaitCount = awaitCount + 1;
      continue;
    }
    if (statementContainsSuspension(declaration.body, root)) return false;
  }
  return awaitCount == 1;
}

function functionUsesFirstTierPlacedAsyncLinearAwait(
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in declaration: FunctionDeclaration
): boolean {
  if (
    !functionUsesFirstTierPlacedAsyncLinearAwaitSyntax(
      declaration
    )
  ) return false;
  for (const root of declaration.body.roots) {
    if (!statementIsFirstTierPlacedAsyncAwaitLocalSyntax(
      declaration.body,
      root
    )) continue;
    return match (in declaration.body.nodes[root].expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          let placement = tree.root;
          if (
            (
              tree.nodes[placement].kind == ExpressionKind.tryExpression
              || tree.nodes[placement].kind
                == ExpressionKind.attemptExpression
            )
            && tree.nodes[placement].children.length == 1
          ) placement = tree.nodes[placement].children[0];
          const operation = tree.nodes[placement].children[2];
          return placedAsyncCallIsTaskifiable(
            moduleIndex,
            modules,
            graph,
            tree,
            operation
          );
        }
        none => false;
      }
      none => false;
    };
  }
  return false;
}

function statementUsesOnlyFirstTierTailAwaitSuspension(
  in arena: StatementArena,
  index: usize
): boolean {
  if (!statementContainsSuspension(arena, index)) return true;
  if (statementIsFirstTierTailAwait(arena, index)) return true;
  if (
    arena.nodes[index].kind == StatementKind.asyncScopeStatement
    || arena.nodes[index].kind == StatementKind.forAwaitStatement
    || arena.nodes[index].kind == StatementKind.forTryAwaitStatement
  ) return false;
  match (in arena.nodes[index].expression) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        const root = tree.root;
        if (!expressionTreeUsesOnlyFirstTierTailAwaitSuspension(
          arena,
          tree,
          root
        )) return false;
      }
      none => {}
    }
    none => {}
  }
  match (in arena.nodes[index].secondExpression) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        const root = tree.root;
        if (!expressionTreeUsesOnlyFirstTierTailAwaitSuspension(
          arena,
          tree,
          root
        )) return false;
      }
      none => {}
    }
    none => {}
  }
  for (const child of arena.nodes[index].children) {
    if (!statementUsesOnlyFirstTierTailAwaitSuspension(
      arena,
      child
    )) return false;
  }
  return true;
}

function expressionTreeUsesOnlyFirstTierTailAwaitSuspension(
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize
): boolean {
  if (
    tree.nodes[index].kind == ExpressionKind.awaitExpression
    || tree.nodes[index].kind
      == ExpressionKind.executorPlacementExpression
  ) return false;
  if (tree.nodes[index].kind == ExpressionKind.closureExpression) return true;
  for (const statement of tree.nodes[index].statements) {
    if (!statementUsesOnlyFirstTierTailAwaitSuspension(
      arena,
      statement
    )) return false;
  }
  for (const child of tree.nodes[index].children) {
    if (!expressionTreeUsesOnlyFirstTierTailAwaitSuspension(
      arena,
      tree,
      child
    )) return false;
  }
  return true;
}

function expressionTreeFirstTierTailAwaitCount(
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize
): usize {
  if (tree.nodes[index].kind == ExpressionKind.closureExpression) return 0;
  let count: usize = 0;
  for (const statement of tree.nodes[index].statements) {
    count = count + statementFirstTierTailAwaitCount(arena, statement);
  }
  for (const child of tree.nodes[index].children) {
    count = count + expressionTreeFirstTierTailAwaitCount(
      arena,
      tree,
      child
    );
  }
  return count;
}

function statementFirstTierTailAwaitCount(
  in arena: StatementArena,
  index: usize
): usize {
  if (statementIsFirstTierTailAwait(arena, index)) return 1;
  let count: usize = 0;
  match (in arena.nodes[index].expression) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        const root = tree.root;
        count = count + expressionTreeFirstTierTailAwaitCount(
          arena,
          tree,
          root
        );
      }
      none => {}
    }
    none => {}
  }
  match (in arena.nodes[index].secondExpression) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        const root = tree.root;
        count = count + expressionTreeFirstTierTailAwaitCount(
          arena,
          tree,
          root
        );
      }
      none => {}
    }
    none => {}
  }
  for (const child of arena.nodes[index].children) {
    count = count + statementFirstTierTailAwaitCount(arena, child);
  }
  return count;
}

function functionUsesFirstTierMatchedTailAwait(
  in declaration: FunctionDeclaration
): boolean {
  if (functionUsesReturnedMatchTailAwait(declaration)) return true;
  if (declaration.body.roots.length == 0) return false;
  let position: usize = 0;
  while (position + 1 < declaration.body.roots.length) {
    const root = declaration.body.roots[position];
    if (statementContainsSuspension(declaration.body, root)) return false;
    position = position + 1;
  }
  const tail = declaration.body.roots[
    declaration.body.roots.length - 1
  ];
  return declaration.body.nodes[tail].kind == StatementKind.matchStatement
    && statementFirstTierTailAwaitCount(declaration.body, tail) == 1
    && statementUsesOnlyFirstTierTailAwaitSuspension(
      declaration.body,
      tail
    );
}

function statementContainsNestedLoopOrMatch(
  in arena: StatementArena,
  index: usize
): boolean {
  if (
    arena.nodes[index].kind == StatementKind.whileStatement
    || arena.nodes[index].kind == StatementKind.forStatement
    || arena.nodes[index].kind == StatementKind.matchStatement
  ) return true;
  for (const child of arena.nodes[index].children) {
    if (statementContainsNestedLoopOrMatch(arena, child)) return true;
  }
  return false;
}

function functionUsesFirstTierBranchedTailAwait(
  in declaration: FunctionDeclaration
): boolean {
  if (declaration.body.roots.length < 2) return false;
  let awaitCount: usize = 0;
  for (const root of declaration.body.roots) {
    if (!statementContainsSuspension(declaration.body, root)) continue;
    const kind = declaration.body.nodes[root].kind;
    if (
      kind != StatementKind.ifStatement
      && kind != StatementKind.returnStatement
    ) return false;
    if (statementContainsNestedLoopOrMatch(
      declaration.body,
      root
    )) return false;
    if (!statementUsesOnlyFirstTierTailAwaitSuspension(
      declaration.body,
      root
    )) return false;
    awaitCount = awaitCount + statementFirstTierTailAwaitCount(
      declaration.body,
      root
    );
  }
  return awaitCount > 1;
}

function statementIsFirstTierAwaitLocal(
  in arena: StatementArena,
  index: usize
): boolean {
  if (arena.nodes[index].kind != StatementKind.variableStatement) {
    return false;
  }
  return match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        let root = tree.root;
        // `attempt` materializes the awaited Result in the local rather than
        // propagating it.  The native linear frame already stores that Result
        // verbatim, so this has the same suspension shape as a bare await.
        if (
          tree.nodes[root].kind == ExpressionKind.attemptExpression
          && tree.nodes[root].children.length == 1
        ) root = tree.nodes[root].children[0];
        if (
          tree.nodes[root].kind != ExpressionKind.awaitExpression
          || tree.nodes[root].children.length != 1
        ) return false;
        const operation = tree.nodes[root].children[0];
        if (
          tree.nodes[operation].kind != ExpressionKind.callExpression
          || tree.nodes[operation].children.length == 0
        ) return false;
        // As for a tail await, a `try` among the operands needs the frame.
        if (expressionHoldsTry(tree, operation)) return false;
        const callee = tree.nodes[operation].children[0];
        select tree.nodes[callee].kind
            == ExpressionKind.identifierExpression
          || tree.nodes[callee].kind == ExpressionKind.memberExpression;
      }
      none => false;
    }
    none => false;
  };
}

function statementContainsLexicalFrameLocal(in arena: StatementArena, index: usize): boolean {
  const kind = arena.nodes[index].kind;
  if (kind == StatementKind.variableStatement || kind == StatementKind.destructureStatement) return true;
  for (const child of arena.nodes[index].children) {
    if (statementContainsLexicalFrameLocal(arena, child)) return true;
  }
  return false;
}

function statementIsStructuredJoinAwait(
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in arena: StatementArena,
  index: usize
): boolean {
  if (arena.nodes[index].kind != StatementKind.expressionStatement) return false;
  const parsedModule = parsedModuleIndexForGraphModule(modules, graph, moduleIndex);
  if (parsedModule >= modules.length) return false;
  return match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const root = tree.root;
        if (tree.nodes[root].kind != ExpressionKind.awaitExpression
          || tree.nodes[root].children.length != 1) return false;
        const call = tree.nodes[root].children[0];
        if (tree.nodes[call].kind != ExpressionKind.callExpression
          || tree.nodes[call].children.length != 1) return false;
        const callee = tree.nodes[call].children[0];
        if (tree.nodes[callee].kind != ExpressionKind.memberExpression
          || tree.nodes[callee].children.length != 1
          || (tree.nodes[callee].value != "close" && tree.nodes[callee].value != "cancel")) return false;
        const receiver = tree.nodes[callee].children[0];
        const typeName = resolvedExpressionType(graph, moduleIndex, tree, receiver);
        if (tree.nodes[callee].value == "cancel"
          && isNativeThreadBinding(modules[parsedModule].program, arena, tree, receiver)) return true;
        // The intrinsic Task identity, not a method's spelling, authorizes a
        // worker cancellation join. Ordinary user-defined cancel methods do
        // not acquire continuation semantics here.
        if (tree.nodes[callee].value == "cancel") {
          match (genericTypeShape(typeName)) {
            some(shape) => if (shape.base == "Task") return true;
            none => {}
          }
        }
        for (const imported of modules[parsedModule].program.imports) {
          if (imported.header != "std/async") continue;
          for (const binding of imported.bindings) {
            if (binding.importedName == "TaskScope" && binding.localName == typeName) return true;
          }
        }
        return false;
      }
      none => false;
    }
    none => false;
  };
}

function functionUsesFirstTierLinearAwait(
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in declaration: FunctionDeclaration
): boolean {
  if (declaration.body.roots.length < 2) return false;
  let awaitCount: usize = 0;
  for (const root of declaration.body.roots) {
    if (!statementContainsSuspension(declaration.body, root)) continue;
    if (awaitCount == 1 && statementIsStructuredJoinAwait(
      moduleIndex, modules, graph, declaration.body, root
    )) continue;
    if (awaitCount == 0) {
      const kind = declaration.body.nodes[root].kind;
      if (
        (kind == StatementKind.ifStatement || kind == StatementKind.returnStatement)
        && !statementContainsNestedLoopOrMatch(declaration.body, root)
        && !statementContainsLexicalFrameLocal(declaration.body, root)
        && statementUsesOnlyFirstTierTailAwaitSuspension(declaration.body, root)
      ) continue;
    }
    if (!statementIsFirstTierAwaitLocal(
      declaration.body,
      root
    )) return false;
    awaitCount = awaitCount + 1;
  }
  return awaitCount == 1;
}

function functionUsesFirstTierDoubleAwait(
  in declaration: FunctionDeclaration
): boolean {
  if (declaration.body.roots.length < 3) return false;
  let awaitCount: usize = 0;
  for (const root of declaration.body.roots) {
    if (!statementContainsSuspension(declaration.body, root)) continue;
    if (
      !statementIsFirstTierAwaitLocal(declaration.body, root)
      && !statementIsFirstTierPlacedAsyncAwaitLocalSyntax(
        declaration.body,
        root
      )
    ) return false;
    awaitCount = awaitCount + 1;
  }
  return awaitCount == 2;
}

function functionUsesFirstTierDoubleAwaitWithTaskifiablePlacements(
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in declaration: FunctionDeclaration
): boolean {
  if (!functionUsesFirstTierDoubleAwait(declaration)) return false;
  for (const root of declaration.body.roots) {
    if (!statementIsFirstTierPlacedAsyncAwaitLocalSyntax(
      declaration.body,
      root
    )) continue;
    const taskifiable = match (in declaration.body.nodes[root].expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          let placement = tree.root;
          if (
            (
              tree.nodes[placement].kind == ExpressionKind.tryExpression
              || tree.nodes[placement].kind
                == ExpressionKind.attemptExpression
            )
            && tree.nodes[placement].children.length == 1
          ) placement = tree.nodes[placement].children[0];
          const operation = tree.nodes[placement].children[2];
          select placedAsyncCallIsTaskifiable(
            moduleIndex,
            modules,
            graph,
            tree,
            operation
          );
        }
        none => false;
      }
      none => false;
    };
    if (!taskifiable) return false;
  }
  return true;
}

function functionUsesFirstTierPrefixedTailAwait(
  in declaration: FunctionDeclaration
): boolean {
  if (declaration.body.roots.length < 2) return false;
  let position: usize = 0;
  while (position + 1 < declaration.body.roots.length) {
    const root = declaration.body.roots[position];
    if (
      statementContainsSuspension(declaration.body, root)
    ) return false;
    const kind = declaration.body.nodes[root].kind;
    if (
      kind != StatementKind.variableStatement
      && kind != StatementKind.ifStatement
      && kind != StatementKind.whileStatement
      && kind != StatementKind.assignmentStatement
      && kind != StatementKind.expressionStatement
    ) return false;
    if (kind == StatementKind.variableStatement) {
      if (declaration.body.nodes[root].children.length > 0) return false;
      match (in declaration.body.nodes[root].expression) {
        some(_) => {}
        none => return false;
      }
    }
    position = position + 1;
  }
  const tail = declaration.body.roots[
    declaration.body.roots.length - 1
  ];
  return statementIsFirstTierTailAwait(declaration.body, tail);
}

function functionHasFirstTierTailAwaitStorage(
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in declaration: FunctionDeclaration,
  in owner: String
): boolean {
  if (
    moduleIndex >= modules.length
    || moduleIndex >= graph.modules.length
    || (
      !functionUsesFirstTierTailAwait(declaration)
      && !functionUsesFirstTierPlacedAsyncFunctionTailAwait(
        moduleIndex,
        modules,
        graph,
        declaration
      )
      && !functionUsesFirstTierPlacedAsyncLinearAwait(
        moduleIndex,
        modules,
        graph,
        declaration
      )
      && !functionUsesFirstTierPlacedAsyncMethodTailAwait(
        moduleIndex,
        graph,
        declaration
      )
      && !functionUsesFirstTierPrefixedTailAwait(declaration)
      && !functionUsesFirstTierMatchedTailAwait(declaration)
      && !(
        owner.byteLength == 0
        && functionUsesFirstTierBranchedTailAwait(declaration)
      )
      && !functionUsesFirstTierLinearAwait(moduleIndex, modules, graph, declaration)
      && !functionUsesFirstTierDoubleAwaitWithTaskifiablePlacements(
        moduleIndex,
        modules,
        graph,
        declaration
      )
    )
  ) return false;
  match (in declaration.errorType) {
    some(_) => if (
      !functionUsesReturnedMatchTailAwait(declaration)
      &&
      !functionUsesFirstTierLinearAwait(moduleIndex, modules, graph, declaration)
      && !functionUsesFirstTierPlacedAsyncLinearAwait(
        moduleIndex,
        modules,
        graph,
        declaration
      )
    ) return false;
    none => {}
  }
  if (owner.byteLength > 0) {
    let supportedOwner = false;
    for (const aggregate of modules[moduleIndex].program.aggregates) {
      if (aggregate.name != owner) continue;
      supportedOwner = aggregate.kind == DeclarationKind.classDeclaration
        && declaration.receiverMode == ReceiverMode.none;
    }
    if (!supportedOwner) return false;
  }
  for (const parameter of declaration.parameters) {
    if (parameter.mode == ParameterMode.input) continue;
    if (parameter.mode != ParameterMode.value) return false;
  }
  return true;
}

function functionHasFirstTierSchedulerYieldStorage(
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in declaration: FunctionDeclaration,
  in owner: String
): boolean {
  if (
    moduleIndex >= modules.length
    || moduleIndex >= graph.modules.length
    || !functionUsesFirstTierSchedulerYield(
      modules[moduleIndex].program,
      declaration
    )
  ) return false;
  match (in declaration.errorType) {
    some(_) => return false;
    none => {}
  }
  let visiting = Array<String>();
  if (owner.byteLength > 0) {
    let supportedOwner = false;
    for (const aggregate of modules[moduleIndex].program.aggregates) {
      if (aggregate.name != owner) continue;
      supportedOwner = aggregate.kind == DeclarationKind.classDeclaration
        && declaration.receiverMode == ReceiverMode.none;
    }
    if (!supportedOwner) return false;
  } else {
    if (typeHasCleanup(
      graph.modules,
      moduleIndex,
      declaration.returnType.name,
      visiting
    )) return false;
  }
  for (const parameter of declaration.parameters) {
    if (
      owner.byteLength > 0
      && parameter.mode == ParameterMode.input
    ) continue;
    if (parameter.mode != ParameterMode.value) return false;
    visiting = Array<String>();
    if (typeHasCleanup(
      graph.modules,
      moduleIndex,
      parameter.type.name,
      visiting
    )) return false;
  }
  return true;
}

function parsedModuleIndexForGraphModule(
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  graphModuleIndex: usize
): usize {
  if (graphModuleIndex >= graph.modules.length) return modules.length;
  const path = graph.modules[graphModuleIndex].path.copyBytes(
    0,
    graph.modules[graphModuleIndex].path.byteLength
  );
  let index: usize = 0;
  while (index < modules.length) {
    if (modules[index].path == path) return index;
    index = index + 1;
  }
  return modules.length;
}

// The type one instance's evidence recorded for an expression.
function instanceExpressionType(
  in evidence: ModuleSemanticEvidence,
  in tree: ExpressionTree,
  index: usize
): String {
  for (const resolution of evidence.expressionResolutions) {
    if (
      resolution.offset == tree.nodes[index].offset
      && resolution.line == tree.nodes[index].line
      && resolution.column == tree.nodes[index].column
    ) return copy resolution.typeName;
  }
  if (tree.nodes[index].kind != ExpressionKind.identifierExpression) return "";
  let selectedOffset: usize = 0;
  let selectedType = "";
  for (const binding of evidence.bindingResolutions) {
    if (
      binding.name == tree.nodes[index].value
      && binding.offset < tree.nodes[index].offset
      && (selectedType.byteLength == 0 || binding.offset >= selectedOffset)
    ) {
      selectedOffset = binding.offset;
      selectedType = copy binding.typeName;
    }
  }
  return selectedType;
}

function requireInstanceExpressionCopies(
  in path: String,
  in graph: ModuleGraph,
  moduleIndex: usize,
  in syntax: Option<ExpressionSyntax>,
  in evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        let index: usize = 0;
        while (index < tree.nodes.length) {
          const node = view tree.nodes[index];
          if (
            node.kind == ExpressionKind.unaryExpression
            && node.value == "copy"
            && node.children.length == 1
            && !expressionIsStructSpreadCapability(tree, index)
          ) {
            const operandType = instanceExpressionType(evidence, tree, node.children[0]);
            if (operandType.byteLength > 0 && !nativeExplicitCopyTypeSupported(graph, moduleIndex, operandType)) {
              throw loweringBoundary(path, "Z1000",
                `explicit copy of "${operandType}" is not executable in the native compiler yet`,
                node.line, node.column, 4);
            }
          }
          index = index + 1;
        }
      }
      none => {}
    }
    none => {}
  }
}

// The explicit copies in one instance of a generic body, held with the
// instance's own types to what the native compiler copies: at definition a
// type parameter waited for this.
export function requireNativeInstanceCopies(
  in path: String,
  in graph: ModuleGraph,
  moduleIndex: usize,
  in body: StatementArena,
  in evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  for (const statement of body.nodes) {
    try requireInstanceExpressionCopies(path, graph, moduleIndex, statement.expression, evidence);
    try requireInstanceExpressionCopies(path, graph, moduleIndex, statement.secondExpression, evidence);
  }
}

function resolvedExpressionType(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize
): String {
  if (moduleIndex >= graph.modules.length) return "";
  for (const resolution of graph.modules[moduleIndex].semanticEvidence.expressionResolutions) {
    if (
      resolution.offset == tree.nodes[index].offset
      && resolution.line == tree.nodes[index].line
      && resolution.column == tree.nodes[index].column
    ) return resolution.typeName.copyBytes(0, resolution.typeName.byteLength);
  }
  const nodeKind = tree.nodes[index].kind;
  const nodeValue = tree.nodes[index].value.copyBytes(
    0,
    tree.nodes[index].value.byteLength
  );
  const nodeOffset = tree.nodes[index].offset;
  if (nodeKind == ExpressionKind.identifierExpression) {
    return resolvedLocalBindingType(
      graph,
      moduleIndex,
      nodeValue,
      nodeOffset
    );
  }
  if (
    nodeKind == ExpressionKind.arrayExpression
    && tree.nodes[index].children.length > 0
  ) {
    const first = tree.nodes[index].children[0];
    const elementType = resolvedExpressionType(
      graph,
      moduleIndex,
      tree,
      first
    );
    if (elementType.byteLength > 0) {
      return `${elementType}[${tree.nodes[index].children.length}]`;
    }
  }
  if (
    nodeKind == ExpressionKind.memberExpression
    && tree.nodes[index].children.length == 1
  ) {
    if (nodeValue == "byteLength") return "usize";
    if (nodeValue == "isEmpty") return "boolean";
    const receiver = tree.nodes[index].children[0];
    const receiverType = resolvedExpressionType(
      graph,
      moduleIndex,
      tree,
      receiver
    );
    match (aggregateFieldShape(
      graph.modules,
      moduleIndex,
      receiverType,
      nodeValue
    )) {
      some(field) => return field.typeName.copyBytes(
        0,
        field.typeName.byteLength
      );
      none => {}
    }
    if (nodeValue == "length") {
      const lengthOwnerType = transparentTypeName(graph.modules, moduleIndex, receiverType);
      if (collectionHasLength(lengthOwnerType)) return "usize";
    }
  }
  return "";
}

function resolvedLocalBindingType(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in name: String,
  useOffset: usize
): String {
  if (moduleIndex >= graph.modules.length) return "";
  let selectedOffset: usize = 0;
  let selectedType = "";
  for (const binding of graph.modules[moduleIndex].semanticEvidence.bindingResolutions) {
    if (
      binding.name == name
      && binding.offset < useOffset
      && (selectedType.byteLength == 0 || binding.offset >= selectedOffset)
    ) {
      selectedOffset = binding.offset;
      selectedType = binding.typeName.copyBytes(0, binding.typeName.byteLength);
    }
  }
  return selectedType;
}

// Closures of this function that capture a `TaskScope`: lowering keeps such a
// worker on the tier that propagates scope cancellation, not a lifted frame.
function scopeCapturingClosures(
  in graph: ModuleGraph, moduleIndex: usize, in declaration: FunctionDeclaration
): Array<usize> {
  let offsets = Array<usize>();
  if (moduleIndex >= graph.modules.length) return offsets;
  for (const entry of graph.modules[moduleIndex].semanticEvidence.closureCaptures) {
    for (const name of entry.names) {
      let typeName = resolvedLocalBindingType(graph, moduleIndex, name, entry.offset);
      for (const parameter of declaration.parameters) {
        if (parameter.name == name) typeName = copy parameter.type.name;
      }
      if (typeName == "TaskScope") offsets.push(entry.offset);
    }
  }
  return offsets;
}

function closureParameterNamed(
  in tree: ExpressionTree,
  closureIndex: usize,
  in name: String
): boolean {
  for (const child of tree.nodes[closureIndex].children) {
    if (
      tree.nodes[child].kind == ExpressionKind.closureParameterExpression
      && tree.nodes[child].value == name
    ) return true;
  }
  return false;
}

// A value of `typeName` captured into a thread.spawn closure moves to the
// worker thread, which then owns it; shareable classes, task scopes,
// endpoints, and lifetimes are shared instead.
function requireNativeThreadCaptureType(
  in path: String,
  moduleIndex: usize,
  in graph: ModuleGraph,
  in captureName: String,
  in typeName: String,
  line: usize,
  column: usize,
  framed: boolean
): void throws ModuleResolveError {
  const actualType = transparentTypeName(graph.modules, moduleIndex, typeName);
  // An endpoint crosses only with a message type that can; an optional one
  // is an ownership-bearing Option.
  const optionalTarget = nullableTargetType(actualType);
  const channelEndpoint = optionalTarget.byteLength == 0 && (
    stringStartsWith(actualType, "Sender<")
    || stringStartsWith(actualType, "SyncSender<")
    || stringStartsWith(actualType, "OneshotSender<")
    || stringStartsWith(actualType, "Receiver<")
    || stringStartsWith(actualType, "SyncReceiver<")
  ) && typeIsThreadTransferable(graph.modules, moduleIndex, actualType);
  const sharedOnceLifetime = stringStartsWith(actualType, "OnceLifetime<")
    && typeIsThreadTransferable(graph.modules, moduleIndex, actualType);
  if (
    typeName.byteLength > 0
    && typeName != "String"
    && typeName != "TextBuffer"
    && typeName != "TaskScope"
    && !channelEndpoint
    && !sharedOnceLifetime
    && moduleIndex < graph.modules.length
  ) {
    let visiting = Array<String>();
    if (typeHasCleanup(
      graph.modules,
      moduleIndex,
      typeName,
      visiting
    )) {
      let sharedClassCandidate = false;
      match (typeSymbolLocation(graph.modules, moduleIndex, typeName)) {
        some(location) => {
          sharedClassCandidate = graph.modules[location.moduleIndex].symbols[location.symbolIndex].kind
            == ModuleSymbolKind.classSymbol;
        }
        none => {}
      }
      // A framed worker owns a moved value as a frame parameter. A plain
      // worker's context holds one it knows to be transferable, as C
      // storage, which a C++ value cannot be.
      const cxxLimit = cxxValueTierLimit(graph, moduleIndex, typeName, true, 0);
      if (!sharedClassCandidate && !framed
        && (cxxLimit.byteLength > 0 || !typeIsThreadTransferable(graph.modules, moduleIndex, actualType))) {
        let length = captureName.byteLength;
        if (length == 0) length = 1;
        throw loweringBoundary(
          path,
          "Z1000",
          `ownership-bearing thread.spawn capture "${captureName}" of type "${typeName}" is not executable in the native compiler yet`,
          line,
          column,
          length
        );
      }
    }
  }
}

function validateNativeThreadCaptureExpression(
  in path: String,
  moduleIndex: usize,
  in graph: ModuleGraph,
  in tree: ExpressionTree,
  closureIndex: usize,
  index: usize,
  directCallee: boolean
): void throws ModuleResolveError {
  const node = view tree.nodes[index];
  if (
    node.kind == ExpressionKind.identifierExpression
    && !directCallee
    && !closureParameterNamed(tree, closureIndex, node.value)
  ) {
    const typeName = resolvedLocalBindingType(graph, moduleIndex, node.value, node.offset);
    try requireNativeThreadCaptureType(path, moduleIndex, graph, node.value, typeName, node.line, node.column, false);
  }
  let childIndex: usize = 0;
  while (childIndex < node.children.length) {
    const child = node.children[childIndex];
    try validateNativeThreadCaptureExpression(
      path,
      moduleIndex,
      graph,
      tree,
      closureIndex,
      child,
      node.kind == ExpressionKind.callExpression && childIndex == 0
    );
    childIndex = childIndex + 1;
  }
}

// The enclosing declaration of a block-bodied thread closure: its first
// offset, its parameters, and the closure's own first offset.
struct ThreadBlockScope {
  start: usize;
  parameters: Array<Parameter>;
  closureOffset: usize;
  // An async worker body runs as a general frame that owns its captures.
  framed: boolean = false;
}

// The type a name used inside a block-bodied thread closure carries across:
// that of the binding it names, a parameter, an annotated declaration, or an
// inferred one, when that binding comes before the closure; "" for the
// closure's own locals or for a name that binds nothing there.
function threadBlockCaptureType(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in body: StatementArena,
  in enclosing: ThreadBlockScope,
  in name: String,
  useOffset: usize
): String {
  if (moduleIndex >= graph.modules.length) return "";
  let found = false;
  let selectedOffset: usize = 0;
  let selectedType = "";
  for (const parameter of enclosing.parameters) {
    if (parameter.name == name) {
      found = true;
      selectedOffset = parameter.offset;
      selectedType = copy parameter.type.name;
    }
  }
  for (const statement of body.nodes) {
    if (statement.name != name || statement.nameOffset < enclosing.start || statement.nameOffset >= useOffset) continue;
    if (found && statement.nameOffset < selectedOffset) continue;
    match (in statement.typeAnnotation) {
      some(annotation) => {
        found = true;
        selectedOffset = statement.nameOffset;
        selectedType = copy annotation.name;
      }
      none => {}
    }
  }
  for (const binding of graph.modules[moduleIndex].semanticEvidence.bindingResolutions) {
    if (
      binding.name == name
      && binding.offset >= enclosing.start
      && binding.offset < useOffset
      && (!found || binding.offset >= selectedOffset)
    ) {
      found = true;
      selectedOffset = binding.offset;
      selectedType = copy binding.typeName;
    }
  }
  if (!found || selectedOffset >= enclosing.closureOffset) return "";
  return selectedType;
}

// The block-bodied closure the call at `index` hands to `thread.spawn`, or
// past the end of the tree.
function threadSpawnBlockClosure(in tree: ExpressionTree, index: usize): usize {
  const none = tree.nodes.length;
  if (tree.nodes[index].kind != ExpressionKind.callExpression || tree.nodes[index].children.length != 2) return none;
  const callee = tree.nodes[index].children[0];
  if (
    tree.nodes[callee].kind != ExpressionKind.memberExpression
    || tree.nodes[callee].value != "spawn"
    || tree.nodes[callee].children.length != 1
  ) return none;
  const receiver = tree.nodes[callee].children[0];
  if (tree.nodes[receiver].kind != ExpressionKind.identifierExpression || tree.nodes[receiver].value != "thread") return none;
  const closure = tree.nodes[index].children[1];
  if (
    tree.nodes[closure].kind != ExpressionKind.closureExpression
    || tree.nodes[closure].labels.length < 3
    || tree.nodes[closure].labels[2] != "block"
  ) return none;
  return closure;
}

function validateThreadBlockSyntaxCaptures(
  in path: String,
  moduleIndex: usize,
  in graph: ModuleGraph,
  in body: StatementArena,
  in enclosing: ThreadBlockScope,
  in syntax: Option<ExpressionSyntax>
): void throws ModuleResolveError {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        // A called name is a function, not a value that crosses.
        let callees = Array<boolean>();
        callees.appendRepeated(false, tree.nodes.length);
        for (const node of tree.nodes) {
          if (node.kind == ExpressionKind.callExpression && node.children.length > 0) {
            callees[node.children[0]] = true;
          }
        }
        let index: usize = 0;
        while (index < tree.nodes.length) {
          const node = view tree.nodes[index];
          if (node.kind == ExpressionKind.identifierExpression && !callees[index]) {
            const typeName = threadBlockCaptureType(graph, moduleIndex, body, enclosing, node.value, node.offset);
            if (typeName.byteLength > 0) {
              try requireNativeThreadCaptureType(path, moduleIndex, graph, node.value, typeName, node.line,
                node.column, enclosing.framed);
            }
          }
          for (const statement of node.statements) {
            try validateThreadBlockStatementCaptures(path, moduleIndex, graph, body, enclosing, statement);
          }
          index = index + 1;
        }
      }
      none => {}
    }
    none => {}
  }
}

function validateThreadBlockStatementCaptures(
  in path: String,
  moduleIndex: usize,
  in graph: ModuleGraph,
  in body: StatementArena,
  in enclosing: ThreadBlockScope,
  index: usize
): void throws ModuleResolveError {
  const statement = view body.nodes[index];
  try validateThreadBlockSyntaxCaptures(path, moduleIndex, graph, body, enclosing, statement.expression);
  try validateThreadBlockSyntaxCaptures(path, moduleIndex, graph, body, enclosing, statement.secondExpression);
  for (const child of statement.children) {
    try validateThreadBlockStatementCaptures(path, moduleIndex, graph, body, enclosing, child);
  }
}

// What a block-bodied thread.spawn closure uses from outside it crosses to
// the worker thread, held to what native lowering transfers, as an
// expression body's captures are.
function validateNativeThreadBlockCaptures(
  in path: String,
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in body: StatementArena,
  scopeStart: usize,
  in parameters: Array<Parameter>
): void throws ModuleResolveError {
  for (const statement of body.nodes) {
    try validateThreadSpawnBlocks(path, moduleIndex, modules, graph, body, scopeStart, parameters, statement.expression);
    try validateThreadSpawnBlocks(path, moduleIndex, modules, graph, body, scopeStart, parameters,
      statement.secondExpression);
  }
}

function validateThreadSpawnBlocks(
  in path: String,
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in body: StatementArena,
  scopeStart: usize,
  in parameters: Array<Parameter>,
  in syntax: Option<ExpressionSyntax>
): void throws ModuleResolveError {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        let index: usize = 0;
        while (index < tree.nodes.length) {
          const closure = threadSpawnBlockClosure(tree, index);
          if (closure < tree.nodes.length) {
            const enclosing = ThreadBlockScope({
              start: scopeStart,
              parameters: copy parameters,
              closureOffset: tree.nodes[closure].offset,
              framed: tree.nodes[closure].labels.length >= 4 && tree.nodes[closure].labels[3] == "async",
            });
            for (const statement of tree.nodes[closure].statements) {
              try validateThreadBlockStatementCaptures(path, moduleIndex, graph, body, enclosing, statement);
              // An async worker runs as a general frame, which hoists its
              // nested awaits as a function's frame does.
              if (enclosing.framed) try validateWorkerHoistedAwaits(path, moduleIndex, modules, graph, body, statement);
            }
          }
          index = index + 1;
        }
      }
      none => {}
    }
    none => {}
  }
}

function validateWorkerHoistedAwaits(
  in path: String,
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in body: StatementArena,
  index: usize
): void throws ModuleResolveError {
  const statement = view body.nodes[index];
  match (in statement.expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => try validateHoistedAwaitResults(path, moduleIndex, modules, graph, statement, tree, true, false);
      none => {}
    }
    none => {}
  }
  match (in statement.secondExpression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => try validateHoistedAwaitResults(path, moduleIndex, modules, graph, statement, tree, false, false);
      none => {}
    }
    none => {}
  }
  for (const child of statement.children) {
    try validateWorkerHoistedAwaits(path, moduleIndex, modules, graph, body, child);
  }
}

function timerSegmentExpressionCanComplete(
  in arena: StatementArena, in tree: ExpressionTree, index: usize
): boolean {
  const node = view tree.nodes[index];
  // A nested closure returns to its own function, not the timer frame.
  if (node.kind == ExpressionKind.closureExpression) return false;
  if (node.kind == ExpressionKind.tryExpression) return true;
  for (const child of node.children) {
    if (timerSegmentExpressionCanComplete(arena, tree, child)) return true;
  }
  for (const statement of node.statements) {
    if (timerSegmentStatementCanComplete(arena, statement)) return true;
  }
  return false;
}

function timerSegmentStatementCanComplete(in arena: StatementArena, index: usize): boolean {
  const statement = view arena.nodes[index];
  if (statement.kind == StatementKind.returnStatement
    || statement.kind == StatementKind.throwStatement) return true;
  match (in statement.expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const root = tree.root;
        if (timerSegmentExpressionCanComplete(arena, tree, root)) return true;
      }
      none => {}
    }
    none => {}
  }
  for (const child of statement.children) {
    if (timerSegmentStatementCanComplete(arena, child)) return true;
  }
  return false;
}

function statementIsDirectTimer(
  in program: Program, in arena: StatementArena, index: usize
): boolean {
  if (arena.nodes[index].kind != StatementKind.expressionStatement) return false;
  match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const root = tree.root;
        if (tree.nodes[root].kind != ExpressionKind.awaitExpression
          || tree.nodes[root].children.length != 1) return false;
        const call = tree.nodes[root].children[0];
        if (tree.nodes[call].kind != ExpressionKind.callExpression
          || tree.nodes[call].children.length != 2) return false;
        const callee = tree.nodes[call].children[0];
        return tree.nodes[callee].kind == ExpressionKind.identifierExpression
          && importedStandardBinding(program, "std/time", "delay", tree.nodes[callee].value);
      }
      none => {}
    }
    none => {}
  }
  return false;
}

function linearTimerNeedsCompletionForwarding(
  in program: Program, in declaration: FunctionDeclaration
): boolean {
  // Structured suspending branches/loops have their own completion protocol.
  for (const root of declaration.body.roots) {
    if (declaration.body.nodes[root].kind != StatementKind.expressionStatement
      && statementContainsSuspension(declaration.body, root)) return false;
  }
  let canComplete = false;
  for (const root of declaration.body.roots) {
    if (statementIsDirectTimer(program, declaration.body, root) && canComplete) return true;
    if (timerSegmentStatementCanComplete(declaration.body, root)) canComplete = true;
  }
  return false;
}

function placedCallTargetSuspends(
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  moduleIndex: usize,
  in tree: ExpressionTree,
  callIndex: usize,
  requireUnforwardedCompletion: boolean
): boolean {
  if (moduleIndex >= graph.modules.length) return false;
  for (const resolution of graph.modules[moduleIndex].semanticEvidence.callResolutions) {
    if (
      resolution.offset != tree.nodes[callIndex].offset
      || resolution.line != tree.nodes[callIndex].line
      || resolution.column != tree.nodes[callIndex].column
    ) continue;
    const targetModule = parsedModuleIndexForGraphModule(
      modules,
      graph,
      resolution.targetModuleIndex
    );
    if (targetModule >= modules.length) return false;
    let targetName = resolution.targetName.copyBytes(
      0,
      resolution.targetName.byteLength
    );
    if (
      resolution.targetModuleIndex < graph.modules.length
      && resolution.targetSymbolIndex
        < graph.modules[resolution.targetModuleIndex].symbols.length
    ) {
      targetName = graph.modules[resolution.targetModuleIndex]
        .symbols[resolution.targetSymbolIndex]
        .name.copyBytes(
          0,
          graph.modules[resolution.targetModuleIndex]
            .symbols[resolution.targetSymbolIndex].name.byteLength
        );
    }
    const targetOffset = resolvedTargetOffset(graph, resolution);
    for (const declaration of modules[targetModule].program.functions) {
      if (declaration.name == targetName && (targetOffset == 0 || declaration.offset == targetOffset)) {
        if (requireUnforwardedCompletion) {
          return linearTimerNeedsCompletionForwarding(modules[targetModule].program, declaration);
        }
        return functionContainsSuspension(declaration);
      }
    }
    return false;
  }
  return false;
}

function expressionIsTailPlacement(
  in tree: ExpressionTree,
  current: usize,
  placement: usize
): boolean {
  if (current == placement) return true;
  if (
    tree.nodes[current].kind == ExpressionKind.tryExpression
    && tree.nodes[current].children.length == 1
  ) {
    const child = tree.nodes[current].children[0];
    return expressionIsTailPlacement(
      tree,
      child,
      placement
    );
  }
  return false;
}

// The type parameters of the declarations a body belongs to.
function declaredTypeParameterNames(
  in outer: Array<String>,
  in declared: Array<TypeParameter>
): Array<String> {
  let names = copy outer;
  for (const parameter of declared) {
    names.push(copy parameter.name);
  }
  return names;
}

function typeMentionsAnyParameter(in typeName: String, in typeParameters: Array<String>): boolean {
  for (const parameter of typeParameters) {
    if (typeMentionsParameter(typeName, parameter)) return true;
  }
  return false;
}

// std/objc operations with no native lowering yet are located tier limits.
// Semantic checking still accepts them, as Stage 0 does.
function validateNativeObjCCall(
  in path: String,
  in program: Program,
  in tree: ExpressionTree,
  index: usize
): void throws ModuleResolveError {
  const node = view tree.nodes[index];
  if (node.kind != ExpressionKind.callExpression || node.children.length == 0) return;
  const callee = view tree.nodes[node.children[0]];
  if (callee.kind != ExpressionKind.memberExpression || callee.children.length != 1) return;
  const receiver = view tree.nodes[callee.children[0]];
  if (receiver.kind != ExpressionKind.identifierExpression) return;
  let objcNamespace = false;
  for (const declaration of program.imports) {
    if (declaration.header == "std/objc" && declaration.moduleName == receiver.value) objcNamespace = true;
  }
  if (!objcNamespace) return;
  if (callee.value != "pool" || node.children.length != 2) return;
  const operation = view tree.nodes[node.children[1]];
  if (operation.kind != ExpressionKind.closureExpression) return;
  if (operation.labels.length >= 3 && operation.labels[2] == "block") return;
  throw loweringBoundary(
    path,
    "Z1000",
    "objc.pool with an expression-bodied closure is not executable in the native compiler yet; use a block body that returns the value",
    operation.line,
    operation.column,
    1
  );
}

// `fill(inout values, 7)` lends an array's storage as a Slice the caller
// holds for the call. An async callee keeps running after the statement
// that started it: a caller that runs as a frame holds the Slice there, and
// `main` without one drives the callee to its end inside the statement. No
// other caller has a place for it yet.
function validateLentSliceCalls(
  in path: String,
  in graph: ModuleGraph,
  moduleIndex: usize,
  in body: StatementArena
): void throws ModuleResolveError {
  for (const statement of body.nodes) {
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          let index: usize = 0;
          while (index < tree.nodes.length) {
            if (tree.nodes[index].kind == ExpressionKind.callExpression) {
              try validateLentSliceCall(path, graph, moduleIndex, tree, index);
            }
            index = index + 1;
          }
        }
        none => {}
      }
      none => {}
    }
    match (in statement.secondExpression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          let index: usize = 0;
          while (index < tree.nodes.length) {
            if (tree.nodes[index].kind == ExpressionKind.callExpression) {
              try validateLentSliceCall(path, graph, moduleIndex, tree, index);
            }
            index = index + 1;
          }
        }
        none => {}
      }
      none => {}
    }
  }
}

function validateLentSliceCall(
  in path: String,
  in graph: ModuleGraph,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize
): void throws ModuleResolveError {
  if (moduleIndex >= graph.modules.length) return;
  for (const resolution of graph.modules[moduleIndex].semanticEvidence.callResolutions) {
    if (resolution.offset != tree.nodes[index].offset || resolution.line != tree.nodes[index].line
      || resolution.column != tree.nodes[index].column || !resolution.asynchronous) continue;
    let argument: usize = 1;
    while (argument < tree.nodes[index].children.length && argument <= resolution.parameterTypes.length
      && argument <= resolution.parameterModes.length) {
      const input = tree.nodes[index].children[argument];
      const parameterType = transparentTypeName(graph.modules, moduleIndex, resolution.parameterTypes[argument - 1]);
      if (resolution.parameterModes[argument - 1] == "inout" && typeUsesGeneric(parameterType, "Slice")
        && tree.nodes[input].kind == ExpressionKind.argumentReferenceExpression
        && tree.nodes[input].children.length == 1) {
        const lent = tree.nodes[input].children[0];
        let lentType = resolvedExpressionType(graph, moduleIndex, tree, lent);
        if (lentType.byteLength == 0) {
          const lentName = copy tree.nodes[lent].value;
          lentType = resolvedLocalBindingType(graph, moduleIndex, lentName, tree.nodes[lent].offset);
        }
        const lentStorage = transparentTypeName(graph.modules, moduleIndex, lentType);
        if (lentStorage.byteLength > 0 && !typeUsesGeneric(lentStorage, "Slice")) {
          throw loweringBoundary(path, "Z0700",
            "an array lent as an `inout` Slice to an async call is not executable in the native compiler yet; the callee outlives the statement that lends it",
            tree.nodes[input].line, tree.nodes[input].column, 5);
        }
      }
      argument = argument + 1;
    }
  }
}

// Whether a field pattern belongs to a loop value's binding
// (`for (const { name } of entries) { ... } else { ... }`), not to a match.
function isLoopPatternField(in tree: ExpressionTree, index: usize): boolean {
  for (const node of tree.nodes) {
    if (node.kind != ExpressionKind.forBindingExpression) continue;
    for (const child of node.children) {
      if (child == index) return true;
    }
  }
  return false;
}

function validateNativeExpressionTree(
  in path: String,
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in tree: ExpressionTree,
  tailPosition: boolean,
  allowNonTailPlacedAsyncCall: boolean,
  in typeParameters: Array<String>
): void throws ModuleResolveError {
  const treeRoot = tree.root;
  let index: usize = 0;
  while (index < tree.nodes.length) {
    const node = view tree.nodes[index];
    try validateNativeObjCCall(path, modules[moduleIndex].program, tree, index);
    if (node.kind == ExpressionKind.arrayExpression && moduleUsesCxxValues(graph, moduleIndex)) {
      const literalType = resolvedExpressionType(graph, moduleIndex, tree, index);
      match (genericTypeShape(literalType)) {
        some(generic) => {
          let elementLimit = "";
          if (generic.base == "Array" && generic.arguments.length == 1) {
            elementLimit = cxxValueTierLimit(graph, moduleIndex, generic.arguments[0], true, 0);
          }
          if (elementLimit.byteLength > 0) throw loweringBoundary(path, "Z1000",
            "an Array literal of C++ values is not executable in the native compiler yet; push the values instead",
            node.line, node.column, 1);
        }
        none => {}
      }
    }
    if (node.kind == ExpressionKind.arrayExpression) {
      const typeName = resolvedExpressionType(
        graph,
        moduleIndex,
        tree,
        index
      );
      if (
        typeName.byteLength > 0
        && !nativeFixedArrayTypeSupported(typeName)
      ) {
        throw loweringBoundary(
          path,
          "Z1000",
          `native array literal resolved to unsupported storage "${typeName}"`,
          node.line,
          node.column,
          1
        );
      }
    }
    if (
      node.kind == ExpressionKind.unsafeExpression
      && index != treeRoot
    ) {
      throw loweringBoundary(
        path,
        "Z1000",
        "nested unsafe expressions are not executable in the native compiler yet; bind the selected value first",
        node.line,
        node.column,
        6
      );
    }
    if (node.kind == ExpressionKind.templateExpression) {
      for (const child of node.children) {
        if (tree.nodes[child].kind == ExpressionKind.templateTextExpression) {
          continue;
        }
        const interpolationType = resolvedExpressionType(
          graph,
          moduleIndex,
          tree,
          child
        );
        if (interpolationType.byteLength == 0) {
          let length = tree.nodes[child].value.byteLength;
          if (length == 0) length = 1;
          throw loweringBoundary(
            path,
            "Z1000",
            "the native compiler cannot yet prove this template interpolation's type",
            tree.nodes[child].line,
            tree.nodes[child].column,
            length
          );
        }
        const actualType = transparentTypeName(graph.modules, moduleIndex, interpolationType);
        // A number that a header names, such as a status, is written as one.
        const number = verifiedForeignNumericUnderlyingType(graph.modules, moduleIndex, actualType);
        if (nativeTemplateInterpolationTypeSupported(number)) continue;
        // A non-null NSString is copied out as a fresh String the template
        // frees; ARC releases a temporary one, so it needs no storage.
        if (isNativeObjectiveCStringType(graph.modules, moduleIndex, actualType)) continue;
        // A nullable one is narrowed first, so nil never reaches the text.
        const nonNullType = nullableTargetType(actualType);
        if (isNativeObjectiveCStringType(graph.modules, moduleIndex, nonNullType)) {
          throw codedModuleResolutionError(
            ModuleResolveErrorKind.typeMismatch,
            "Z0401",
            path,
            `template interpolation of "${interpolationType}" requires a non-null value; narrow it with a != null check first`,
            tree.nodes[child].line,
            tree.nodes[child].column,
            1
          );
        }
        // A struct, enum, class, or collection is written by a generated
        // function that reads it in place, so one that owns storage has to
        // be in storage: a temporary would have no owner to release it.
        // A number the template cannot hold yet (f32) keeps its own boundary.
        const formatVisiting = Array<String>();
        const scalar = isIntegerTypeName(actualType) || actualType == "f32" || actualType == "f64"
          || actualType == "boolean";
        if (!scalar && !nativeTemplateInterpolationTypeSupported(actualType)
          && typeIsNativeFormattable(graph.modules, moduleIndex, interpolationType, formatVisiting)) {
          let place = child;
          while ((tree.nodes[place].kind == ExpressionKind.memberExpression && tree.nodes[place].children.length == 1)
            || (tree.nodes[place].kind == ExpressionKind.indexExpression && tree.nodes[place].children.length > 0)) {
            place = tree.nodes[place].children[0];
          }
          const cleanupVisiting = Array<String>();
          if (tree.nodes[place].kind != ExpressionKind.identifierExpression
            && typeHasCleanup(graph.modules, moduleIndex, interpolationType, cleanupVisiting)) {
            throw loweringBoundary(
              path,
              "Z1000",
              `template interpolation of a temporary "${interpolationType}" that owns storage is not executable in the native compiler yet; bind it with const first`,
              tree.nodes[child].line,
              tree.nodes[child].column,
              1
            );
          }
          continue;
        }
        if (!nativeTemplateInterpolationTypeSupported(actualType)) {
          let length = tree.nodes[child].value.byteLength;
          if (length == 0) length = 1;
          throw loweringBoundary(
            path,
            "Z1000",
            `template interpolation of "${interpolationType}" is not executable in the native compiler yet; supported native interpolation types are String (owned or viewed), cstring, boolean, all integer types, f64, and non-null NSString`,
            tree.nodes[child].line,
            tree.nodes[child].column,
            length
          );
        }
      }
    }
    if (
      node.kind == ExpressionKind.unaryExpression
      && node.value == "copy"
      && node.children.length == 1
      && !expressionIsStructSpreadCapability(tree, index)
    ) {
      const operand = node.children[0];
      const operandType = resolvedExpressionType(
        graph,
        moduleIndex,
        tree,
        operand
      );
      // A type naming a type parameter waits for each instance, checked
      // with its own type.
      if (
        operandType.byteLength > 0
        && !typeMentionsAnyParameter(operandType, typeParameters)
        && !nativeExplicitCopyTypeSupported(
          graph,
          moduleIndex,
          operandType
        )
      ) {
        throw loweringBoundary(
          path,
          "Z1000",
          `explicit copy of "${operandType}" is not executable in the native compiler yet`,
          node.line,
          node.column,
          4
        );
      }
    }
    // A hop (value "hop") runs as an awaited frame on the main executor.
    if (
      node.kind == ExpressionKind.executorPlacementExpression
      && node.value == "await"
      && node.labels.length > 2
      && node.labels[2] == "call"
      && node.children.length > 0
    ) {
      const callIndex = node.children[node.children.length - 1];
      if (!allowNonTailPlacedAsyncCall && placedCallTargetSuspends(
        modules, graph, moduleIndex, tree, callIndex, true
      )) {
        throw loweringBoundary(path, "Z0700",
          "native worker-to-main timer segments with early return or error propagation require completion forwarding; use a main-executor task until this worker bridge tier is expanded",
          node.line, node.column, 5);
      }
      if (
        placedCallTargetSuspends(
          modules,
          graph,
          moduleIndex,
          tree,
          callIndex,
          false
        )
        && (
          !tailPosition
          || !expressionIsTailPlacement(tree, treeRoot, index)
        )
        && !allowNonTailPlacedAsyncCall
      ) {
        throw loweringBoundary(
          path,
          "Z0700",
          "a suspending thread.main call must be the worker closure's tail return in the current native compiler tier",
          node.line,
          node.column,
          5
        );
      }
    }
    // A loop value steps the collections a statement loop does, not yet an
    // Iterator<T>.
    if (node.kind == ExpressionKind.forExpression && node.children.length == 4) {
      const steppedType = resolvedExpressionType(graph, moduleIndex, tree, node.children[1]);
      const steppedElement = steppedType.byteLength > 0
        ? iteratorElementType(graph.modules, moduleIndex, steppedType)
        : "";
      let stepsIterator = steppedElement.byteLength > 0;
      for (const parameter of typeParameters) {
        if (parameter == steppedType) stepsIterator = true;
      }
      if (stepsIterator) {
        throw loweringBoundary(path, "Z1000",
          "a value-producing for loop over an Iterator<T> is not executable in the native compiler yet; use a statement loop",
          node.line, node.column, 3);
      }
    }
    if (
      node.kind == ExpressionKind.memberExpression
      && node.optionalAccess
      && node.children.length == 1
    ) {
      const optionalReceiverType = resolvedExpressionType(graph, moduleIndex, tree, node.children[0]);
      match (genericTypeShape(optionalReceiverType)) {
        some(receiver) => {
          if (receiver.base == "Option" && receiver.arguments.length == 1
            && typeIsNativeObjCReference(graph.modules, moduleIndex, receiver.arguments[0])) {
            throw loweringBoundary(path, "Z1000",
              "optional chaining on an Objective-C reference is not executable in the native compiler yet; match on the receiver",
              node.line, node.column, node.value.byteLength > 0 ? node.value.byteLength : usize(1));
          }
        }
        none => {}
      }
    }
    if (
      node.kind == ExpressionKind.callExpression
      && node.children.length > 0
    ) {
      const callee = view tree.nodes[node.children[0]];
      if (
        callee.kind == ExpressionKind.identifierExpression
        && (
          isIntegerTypeName(callee.value)
          || callee.value == "f32"
          || callee.value == "f64"
        )
        && node.children.length == 2
      ) {
        const source = node.children[1];
        const sourceType = resolvedExpressionType(
          graph,
          moduleIndex,
          tree,
          source
        );
        if (sourceType.byteLength == 0) {
          let sourceStart = source;
          while (
            tree.nodes[sourceStart].kind == ExpressionKind.memberExpression
            && tree.nodes[sourceStart].children.length == 1
          ) {
            sourceStart = tree.nodes[sourceStart].children[0];
          }
          const sourceLine = tree.nodes[sourceStart].line;
          const sourceColumn = tree.nodes[sourceStart].column;
          const sourceLength = expressionSourceLength(tree, source);
          throw loweringBoundary(
            path,
            "Z1000",
            "the native compiler cannot yet prove this numeric conversion operand's type",
            sourceLine,
            sourceColumn,
            sourceLength
          );
        }
      }
      if (
        callee.kind == ExpressionKind.memberExpression
        && callee.value == "spawn"
        && callee.children.length == 1
        && tree.nodes[callee.children[0]].kind == ExpressionKind.identifierExpression
        && tree.nodes[callee.children[0]].value == "thread"
        && node.children.length == 2
      ) {
        const closureIndex = node.children[1];
        if (
          tree.nodes[closureIndex].kind == ExpressionKind.closureExpression
          && tree.nodes[closureIndex].labels.length > 2
          && tree.nodes[closureIndex].labels[2] == "expression"
          && tree.nodes[closureIndex].children.length > 0
        ) {
          const bodyIndex = tree.nodes[closureIndex].children[
            tree.nodes[closureIndex].children.length - 1
          ];
          try validateNativeThreadCaptureExpression(
            path,
            moduleIndex,
            graph,
            tree,
            closureIndex,
            bodyIndex,
            false
          );
        }
      }
      // A call through `?.` borrows the receiver's payload while its
      // arguments run, and a borrow does not live across a suspension.
      if (callee.kind == ExpressionKind.memberExpression && callee.optionalAccess) {
        let optionalArgument: usize = 1;
        while (optionalArgument < node.children.length) {
          if (expressionAwaits(tree, node.children[optionalArgument])) {
            throw loweringBoundary(path, "Z0704",
              "cannot await in the arguments of a call through `?.`: its receiver is borrowed until the call returns; bind the awaited value first",
              tree.nodes[node.children[optionalArgument]].line, tree.nodes[node.children[optionalArgument]].column, 1);
          }
          optionalArgument = optionalArgument + 1;
        }
      }
    }
    index = index + 1;
  }
}

function validateNativeExpression(
  in path: String,
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in expression: ExpressionSyntax,
  tailPosition: boolean,
  allowNonTailPlacedAsyncCall: boolean,
  in typeParameters: Array<String>
): void throws ModuleResolveError {
  match (in expression.tree) {
    some(tree) => try validateNativeExpressionTree(
      path,
      moduleIndex,
      modules,
      graph,
      tree,
      tailPosition,
      allowNonTailPlacedAsyncCall,
      typeParameters
    );
    none => throw loweringBoundary(
      path,
      "Z1000",
      "the native compiler has no syntax tree for this expression",
      expression.line,
      expression.column,
      1
    );
  }
}

// An unsafe statement whose body is only `values.uncheckedSet(index, value)`
// calls: a store native lowering executes as an ordinary block, since it
// needs none of the native-pointer operations other unsafe bodies may use.
function nativeUncheckedStoreBlock(
  in body: StatementArena,
  index: usize
): boolean {
  if (body.nodes[index].children.length != 1) return false;
  const block = body.nodes[index].children[0];
  if (
    body.nodes[block].kind != StatementKind.blockStatement
    || body.nodes[block].children.length == 0
  ) return false;
  for (const child of body.nodes[block].children) {
    if (body.nodes[child].kind != StatementKind.expressionStatement) return false;
    let store = false;
    match (in body.nodes[child].expression) {
      some(expression) => match (in expression.tree) {
        some(tree) => {
          const root = tree.root;
          if (
            tree.nodes[root].kind == ExpressionKind.callExpression
            && tree.nodes[root].children.length == 3
          ) {
            const callee = tree.nodes[root].children[0];
            store = tree.nodes[callee].kind == ExpressionKind.memberExpression
              && tree.nodes[callee].value == "uncheckedSet";
          }
        }
        none => {}
      }
      none => {}
    }
    if (!store) return false;
  }
  return true;
}

function nativeCallableTaskScopeCandidate(
  in body: StatementArena,
  index: usize
): boolean {
  if (
    body.nodes[index].kind != StatementKind.asyncScopeStatement
    || body.nodes[index].name.byteLength > 0
    || body.nodes[index].children.length != 1
  ) return false;
  const block = body.nodes[index].children[0];
  if (
    body.nodes[block].kind != StatementKind.blockStatement
    || (
      body.nodes[block].children.length != 4
      && body.nodes[block].children.length != 5
    )
  ) return false;
  const statements = view body.nodes[block].children;
  let rootOffset: usize = 0;
  if (statements.length == 5) {
    if (body.nodes[statements[0]].kind != StatementKind.variableStatement) {
      return false;
    }
    rootOffset = 1;
  }
  const callable = statements[rootOffset];
  const task = statements[rootOffset + 1];
  const join = statements[rootOffset + 2];
  const finish = statements[rootOffset + 3];
  if (
    body.nodes[callable].kind != StatementKind.variableStatement
    || body.nodes[task].kind != StatementKind.variableStatement
    || body.nodes[join].kind != StatementKind.expressionStatement
    || body.nodes[finish].kind != StatementKind.returnStatement
  ) return false;
  let startsTask = false;
  match (in body.nodes[task].expression) {
    some(expression) => match (in expression.tree) {
      some(tree) => startsTask = tree.nodes[tree.root].kind
        == ExpressionKind.spawnExpression;
      none => {}
    }
    none => {}
  }
  let joinsTask = false;
  match (in body.nodes[join].expression) {
    some(expression) => match (in expression.tree) {
      some(tree) => joinsTask = tree.nodes[tree.root].kind
        == ExpressionKind.awaitExpression;
      none => {}
    }
    none => {}
  }
  return startsTask && joinsTask;
}

// A value-producing `async scope` runs ahead of its statement, into the
// frame. One that would have to run conditionally, repeatedly, or inside
// another operation has no such place yet.
function validateValueScopePosition(
  in path: String,
  in body: StatementArena,
  index: usize,
  second: boolean
): void throws ModuleResolveError {
  let scopes = Array<usize>();
  if (statementHoistedScopes(body, index, second, inout scopes)) return;
  const site = scopes[scopes.length - 1];
  if (second) {
    match (in body.nodes[index].secondExpression) {
      some(syntax) => try rejectValueScopePosition(path, syntax, site);
      none => {}
    }
  } else {
    match (in body.nodes[index].expression) {
      some(syntax) => try rejectValueScopePosition(path, syntax, site);
      none => {}
    }
  }
}

// The statements that give a value-producing match arm its value: the arm's
// own statement, or the last one of its block. Lowering stores such a value
// straight into the match's destination, with no place to run a prelude.
function matchArmValueStatements(in body: StatementArena): Array<boolean> {
  let values = Array<boolean>();
  while (values.length < body.nodes.length) {
    values.push(false);
  }
  let statement: usize = 0;
  while (statement < body.nodes.length) {
    markMatchArmValues(body, statement, false, inout values);
    markMatchArmValues(body, statement, true, inout values);
    statement = statement + 1;
  }
  return values;
}

function markMatchArmValues(in body: StatementArena, statement: usize, second: boolean, inout values: Array<boolean>): void {
  const syntax = second ? copy body.nodes[statement].secondExpression : copy body.nodes[statement].expression;
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        let node: usize = 0;
        while (node < tree.nodes.length) {
          const armOfValue = tree.nodes[node].kind == ExpressionKind.matchExpression
            && !(!second && body.nodes[statement].kind == StatementKind.matchStatement && node == tree.root);
          if (armOfValue) {
            for (const arm of tree.nodes[node].children) {
              if (tree.nodes[arm].kind != ExpressionKind.matchArmExpression) continue;
              for (const armBody of tree.nodes[arm].statements) {
                let value = armBody;
                if (body.nodes[value].kind == StatementKind.blockStatement && body.nodes[value].children.length > 0) {
                  value = body.nodes[value].children[body.nodes[value].children.length - 1];
                }
                if (value < values.length) values[value] = true;
              }
            }
          }
          node = node + 1;
        }
      }
      none => {}
    }
    none => {}
  }
}

// A `match` value runs wherever an expression may: as its statement's whole
// value, or ahead of the statement as a prelude, after the operands written
// before it (lowering's appendNestedMatchPreludes); in a branch that may not
// run, inside that branch; in a synchronous closure's expression body, in the
// `return <body>;` that body lowers as. What has no place to run a prelude is
// still out: a loop condition, which runs again each pass; an asynchronous
// closure's expression body; and the value of an arm of another
// value-producing match, where only the whole value may be a match.
function validateMatchValuePosition(
  in path: String,
  in graph: ModuleGraph,
  moduleIndex: usize,
  in body: StatementArena,
  index: usize,
  second: boolean,
  armValue: boolean
): void throws ModuleResolveError {
  const kind = body.nodes[index].kind;
  const syntax = second ? copy body.nodes[index].secondExpression : copy body.nodes[index].expression;
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        let node: usize = 0;
        while (node < tree.nodes.length) {
          if (tree.nodes[node].kind == ExpressionKind.matchExpression
            && !matchValueHasPlace(graph, moduleIndex, tree, node, kind, second, armValue)) {
            throw loweringBoundary(path, "Z1000",
              "a match value is not executable here in the native compiler yet; bind it with `const` or `let` first",
              tree.nodes[node].line, tree.nodes[node].column, 5);
          }
          node = node + 1;
        }
      }
      none => {}
    }
    none => {}
  }
}

// Whether the checker resolved this call to a function or method. An enum
// variant constructor is not one: it has no target.
function callHasTarget(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in tree: ExpressionTree,
  call: usize
): boolean {
  if (moduleIndex >= graph.modules.length) return false;
  for (const resolution of graph.modules[moduleIndex].semanticEvidence.callResolutions) {
    if (resolution.offset == tree.nodes[call].offset
      && resolution.line == tree.nodes[call].line
      && resolution.column == tree.nodes[call].column) return true;
  }
  return false;
}

function matchValueHasPlace(
  in graph: ModuleGraph,
  moduleIndex: usize,
  in tree: ExpressionTree,
  site: usize,
  kind: StatementKind,
  second: boolean,
  armValue: boolean
): boolean {
  // Inside a closure the nearest closure decides: its body is a statement of
  // its own.
  let enclosing = site;
  while (enclosing != tree.root) {
    let parent = tree.nodes.length;
    let candidate: usize = 0;
    while (candidate < tree.nodes.length) {
      for (const child of tree.nodes[candidate].children) {
        if (child == enclosing) parent = candidate;
      }
      candidate = candidate + 1;
    }
    if (parent >= tree.nodes.length) return false;
    if (tree.nodes[parent].kind == ExpressionKind.closureExpression) {
      const labels = view tree.nodes[parent].labels;
      const expressionBody = labels.length > 2 && labels[2] == "expression";
      const asynchronous = labels.length > 3 && labels[3] == "async";
      return expressionBody && !asynchronous
        && tree.nodes[enclosing].kind != ExpressionKind.closureParameterExpression;
    }
    enclosing = parent;
  }
  if (armValue) {
    // The whole value, or the payload of enum constructors that are.
    let payload = tree.root;
    while (!second
      && tree.nodes[payload].kind == ExpressionKind.callExpression
      && tree.nodes[payload].children.length == 2
      && tree.nodes[tree.nodes[payload].children[0]].kind == ExpressionKind.memberExpression
      && tree.nodes[tree.nodes[payload].children[0]].children.length == 1
      && !callHasTarget(graph, moduleIndex, tree, payload)) {
      payload = tree.nodes[payload].children[1];
    }
    return site == tree.root || site == payload;
  }
  return !(kind == StatementKind.whileStatement && !second);
}

// The first `select` a statement holds of its own, or the node count.
function heldSelect(in body: StatementArena, index: usize): usize {
  if (body.nodes[index].kind == StatementKind.selectStatement) return index;
  if (body.nodes[index].kind == StatementKind.matchStatement) {
    match (in body.nodes[index].expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => for (const arm of tree.nodes[tree.root].children) {
          if (tree.nodes[arm].kind != ExpressionKind.matchArmExpression) continue;
          for (const armStatement of tree.nodes[arm].statements) {
            const found = heldSelect(body, armStatement);
            if (found < body.nodes.length) return found;
          }
        }
        none => {}
      }
      none => {}
    }
  }
  for (const child of body.nodes[index].children) {
    const found = heldSelect(body, child);
    if (found < body.nodes.length) return found;
  }
  return body.nodes.length;
}

// A `select` before the end of a value match's arm block leaves the block
// with the value. An async function's frame does not run that yet.
// Whether `name` is a function declared in this module or imported as one.
function nameIsModuleFunction(in graph: ModuleGraph, moduleIndex: usize, in name: String): boolean {
  for (const symbol of graph.modules[moduleIndex].symbols) {
    if (symbol.name == name && (symbol.kind == ModuleSymbolKind.functionSymbol
      || symbol.kind == ModuleSymbolKind.importedSymbol)) return true;
  }
  return false;
}

// Whether a closure at `offset` captures nothing, as the checker recorded.
function closureCapturesNothing(in graph: ModuleGraph, moduleIndex: usize, offset: usize): boolean {
  for (const entry of graph.modules[moduleIndex].semanticEvidence.closureCaptures) {
    if (entry.offset == offset) return entry.names.length == 0;
  }
  return false;
}

// Whether an assignment in the body stores into the local `name`.
function localIsAssigned(in body: StatementArena, in name: String): boolean {
  for (const statement of body.nodes) {
    if (statement.kind != StatementKind.assignmentStatement) continue;
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(target) => {
          if (target.nodes[target.root].kind == ExpressionKind.identifierExpression
            && target.nodes[target.root].value == name) return true;
        }
        none => {}
      }
      none => {}
    }
  }
  return false;
}

// A function value with no environment, written where it is used: a named
// function, a static method, or a closure that captures nothing.
function expressionIsEnvironmentFreeFunction(
  in graph: ModuleGraph, moduleIndex: usize, in body: StatementArena,
  in parameters: Array<Parameter>, in tree: ExpressionTree, index: usize, throughLocals: boolean
): boolean {
  let node = index;
  if (tree.nodes[node].kind == ExpressionKind.argumentReferenceExpression && tree.nodes[node].children.length == 1) {
    node = tree.nodes[node].children[0];
  }
  if (tree.nodes[node].kind == ExpressionKind.closureExpression) {
    return closureCapturesNothing(graph, moduleIndex, tree.nodes[node].offset);
  }
  if (tree.nodes[node].kind == ExpressionKind.memberExpression) {
    return match (staticMethodValueAt(graph.modules[moduleIndex].semanticEvidence, tree.nodes[node].offset)) {
      some(_) => true;
      none => false;
    };
  }
  if (tree.nodes[node].kind != ExpressionKind.identifierExpression) return false;
  const name = view tree.nodes[node].value;
  for (const parameter of parameters) {
    if (parameter.name == name) return false;
  }
  let declared = false;
  let direct = false;
  for (const statement of body.nodes) {
    if (statement.kind != StatementKind.variableStatement || statement.name != name) continue;
    declared = true;
    if (!throughLocals || localIsAssigned(body, name)) continue;
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(initializer) => direct = expressionIsEnvironmentFreeFunction(graph, moduleIndex, body, parameters,
          initializer, initializer.root, false);
        none => {}
      }
      none => {}
    }
  }
  if (declared) return direct;
  return nameIsModuleFunction(graph, moduleIndex, name);
}

// A C callback with no context parameter has nowhere to carry an
// environment: its function is a named one or a closure that captures
// nothing, given directly or through a local bound to one and never
// assigned again. Stage 0 has the same rule, in these words.
function validateContextFreeCallbacks(
  in path: String, in graph: ModuleGraph, moduleIndex: usize, in body: StatementArena,
  in parameters: Array<Parameter>, in tree: ExpressionTree
): void throws ModuleResolveError {
  let index: usize = 0;
  while (index < tree.nodes.length) {
    if (tree.nodes[index].kind == ExpressionKind.callExpression) {
      for (const resolution of graph.modules[moduleIndex].semanticEvidence.callResolutions) {
        if (resolution.offset != tree.nodes[index].offset || resolution.line != tree.nodes[index].line
          || resolution.column != tree.nodes[index].column || resolution.kind != "foreign") continue;
        for (const argument of resolution.foreignArguments) {
          if (argument.kind != "callbackDirect" || argument.source + 1 >= tree.nodes[index].children.length) continue;
          const input = tree.nodes[index].children[argument.source + 1];
          if (!expressionIsEnvironmentFreeFunction(graph, moduleIndex, body, parameters, tree, input, true)) {
            throw loweringBoundary(path, "Z0213",
              "this function value carries or may carry an environment; this C callback has no context parameter",
              tree.nodes[input].line, tree.nodes[input].column, 1);
          }
        }
      }
    }
    index = index + 1;
  }
}

// `await Class.method()` where the method's completion handler is projected
// as the awaited value: a number or boolean crosses over as it is. An
// Objective-C object would have to be owned across the threads and frames in
// between, which the native helper frame does not do yet.
function validateObjectiveCCompletionValues(
  in path: String, in graph: ModuleGraph, moduleIndex: usize, in tree: ExpressionTree
): void throws ModuleResolveError {
  let index: usize = 0;
  while (index < tree.nodes.length) {
    if (tree.nodes[index].kind == ExpressionKind.callExpression) {
      for (const resolution of graph.modules[moduleIndex].semanticEvidence.callResolutions) {
        if (resolution.offset != tree.nodes[index].offset || resolution.line != tree.nodes[index].line
          || resolution.column != tree.nodes[index].column) continue;
        const projected = match (resolution.objectiveCAsyncCallbackParameter) {
          some(_) => true;
          none => false;
        };
        if (projected && typeIsNativeObjCReference(graph.modules, moduleIndex, resolution.returnType)) {
          throw loweringBoundary(path, "Z1000",
            `an awaited completion that gives an Objective-C object ("${resolution.returnType}") is not executable in the native compiler yet`,
            tree.nodes[index].line, tree.nodes[index].column, 1);
        }
      }
    }
    index = index + 1;
  }
}

// A frame runs a value-producing `if` whose branches give the value last.
// A `select` earlier in a branch stores the value and jumps past the `if`,
// which only a plain function's lowering does.
function validateFrameIfValueSelects(in path: String, in body: StatementArena): void throws ModuleResolveError {
  for (const statement of body.nodes) {
    match (in statement.expression) {
      some(expression) => match (in expression.tree) {
        some(tree) => {
          for (const node of tree.nodes) {
            if (node.kind != ExpressionKind.ifExpression || node.children.length != 3) continue;
            let branches = Array<usize>(node.children[1]);
            if (tree.nodes[node.children[2]].kind != ExpressionKind.ifExpression) branches.push(node.children[2]);
            for (const branch of branches) {
              const count = tree.nodes[branch].statements.length;
              let position: usize = 0;
              while (position < count) {
                const child = tree.nodes[branch].statements[position];
                const lastSelect = position + 1 == count && body.nodes[child].kind == StatementKind.selectStatement;
                const early = lastSelect ? body.nodes.length : heldSelect(body, child);
                if (early < body.nodes.length) {
                  throw loweringBoundary(path, "Z1000",
                    "a `select` before the end of a value-producing if's branch is not executable in a generator or a suspending async function in the native compiler yet; make it the branch's last statement",
                    body.nodes[early].line, body.nodes[early].column, 6);
                }
                position = position + 1;
              }
            }
          }
        }
        none => {}
      }
      none => {}
    }
  }
}

function validateArmEarlySelects(
  in path: String,
  in body: StatementArena,
  index: usize,
  second: boolean,
  asynchronous: boolean
): void throws ModuleResolveError {
  if (!asynchronous) return;
  const syntax = second ? copy body.nodes[index].secondExpression : copy body.nodes[index].expression;
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        let node: usize = 0;
        while (node < tree.nodes.length) {
          const armOfValue = tree.nodes[node].kind == ExpressionKind.matchExpression
            && !(!second && body.nodes[index].kind == StatementKind.matchStatement && node == tree.root);
          if (armOfValue) {
            for (const arm of tree.nodes[node].children) {
              if (tree.nodes[arm].kind != ExpressionKind.matchArmExpression) continue;
              for (const armBody of tree.nodes[arm].statements) {
                if (body.nodes[armBody].kind != StatementKind.blockStatement) continue;
                const count = body.nodes[armBody].children.length;
                let position: usize = 0;
                while (position < count) {
                  const child = body.nodes[armBody].children[position];
                  const lastSelect = position + 1 == count
                    && body.nodes[child].kind == StatementKind.selectStatement;
                  const early = lastSelect ? body.nodes.length : heldSelect(body, child);
                  if (early < body.nodes.length) {
                    throw loweringBoundary(path, "Z1000",
                      "a `select` before the end of a match arm's block is not executable in an async function in the native compiler yet; make it the block's last statement",
                      body.nodes[early].line, body.nodes[early].column, 6);
                  }
                  position = position + 1;
                }
              }
            }
          }
          node = node + 1;
        }
      }
      none => {}
    }
    none => {}
  }
}

// The `if` that starts the chain an `else if` continues.
function ifValueChainStart(in tree: ExpressionTree, node: usize): usize {
  let first = node;
  let parent: usize = 0;
  while (parent < tree.nodes.length) {
    if (tree.nodes[parent].kind == ExpressionKind.ifExpression && tree.nodes[parent].children.length == 3
      && tree.nodes[parent].children[2] == first) {
      first = parent;
      parent = 0;
      continue;
    }
    parent = parent + 1;
  }
  return first;
}

// A loop value (`for ... else` or `while ... else` where a value goes) runs
// as the whole value of a `const` or `let`, in a synchronous function: the
// loop initializes that binding. Anywhere else it has no local to fill yet,
// and an async function's frame does not run one (Stage 0 has the same rule).
//
// An `if` value runs the same way, and also as the whole value of a
// `return`, where each branch returns, and as the whole value of a match
// arm, where it gives the match its value. An `else if` belongs to its `if`.
function validateLoopValuePosition(
  in path: String,
  in body: StatementArena,
  index: usize,
  second: boolean,
  asynchronous: boolean,
  armValue: boolean
): void throws ModuleResolveError {
  const syntax = second ? copy body.nodes[index].secondExpression : copy body.nodes[index].expression;
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        let node: usize = 0;
        while (node < tree.nodes.length) {
          const iterates = tree.nodes[node].kind == ExpressionKind.forExpression;
          if (iterates || tree.nodes[node].kind == ExpressionKind.whileExpression) {
            const subject = iterates ? "for" : "while";
            if (asynchronous) {
              throw loweringBoundary(path, "Z0700",
                `value-producing ${subject} expressions are not executable in async functions yet`,
                tree.nodes[node].line, tree.nodes[node].column, subject.byteLength);
            }
            const wholeValue = !second && node == tree.root
              && body.nodes[index].kind == StatementKind.variableStatement;
            if (!wholeValue) {
              throw loweringBoundary(path, "Z1000",
                `a value-producing ${subject} loop is not executable here in the native compiler yet; bind it with \`const\` or \`let\` first`,
                tree.nodes[node].line, tree.nodes[node].column, subject.byteLength);
            }
          }
          // An object pattern's names read a payload the arm holds in a local;
          // a frame has no such local for them yet.
          if (asynchronous && tree.nodes[node].kind == ExpressionKind.matchObjectFieldExpression
            && !isLoopPatternField(tree, node)) {
            throw loweringBoundary(path, "Z1000",
              "an object pattern in a match arm is not executable in an async function in the native compiler yet; bind the payload and read its fields",
              tree.nodes[node].line, tree.nodes[node].column, 1);
          }
          // An `unsafe` block that is one `select` is the selected expression.
          // One that runs statements first is a value block, like an `if`.
          const unsafeBlock = tree.nodes[node].kind == ExpressionKind.unsafeExpression
            && (tree.nodes[node].statements.length != 1
              || body.nodes[tree.nodes[node].statements[0]].kind != StatementKind.selectStatement);
          if (unsafeBlock) {
            if (asynchronous) {
              throw loweringBoundary(path, "Z1000",
                "an unsafe block that runs statements before its `select` is not executable in an async function in the native compiler yet; move the statements into a synchronous function",
                tree.nodes[node].line, tree.nodes[node].column, 6);
            }
            const wholeValue = !second && node == tree.root
              && (body.nodes[index].kind == StatementKind.variableStatement
                || body.nodes[index].kind == StatementKind.returnStatement);
            if (!wholeValue) {
              throw loweringBoundary(path, "Z1000",
                "an unsafe block that runs statements before its `select` is not executable here in the native compiler yet; bind it with `const` or `let` first",
                tree.nodes[node].line, tree.nodes[node].column, 6);
            }
          }
          if (tree.nodes[node].kind == ExpressionKind.ifExpression) {
            const first = ifValueChainStart(tree, node);
            const wholeValue = !second && first == tree.root
              && (body.nodes[index].kind == StatementKind.variableStatement
                || body.nodes[index].kind == StatementKind.returnStatement
                || armValue);
            if (!wholeValue) {
              throw loweringBoundary(path, "Z1000",
                "a value-producing if is not executable here in the native compiler yet; bind it with `const` or `let` first",
                tree.nodes[node].line, tree.nodes[node].column, 2);
            }
          }
          node = node + 1;
        }
      }
      none => {}
    }
    none => {}
  }
}

function rejectValueScopePosition(
  in path: String,
  in syntax: ExpressionSyntax,
  site: usize
): void throws ModuleResolveError {
  match (in syntax.tree) {
    some(tree) => throw loweringBoundary(path, "Z1000",
      "a value-producing async scope is not executable here in the native compiler yet; bind it with `const` or `let` first",
      tree.nodes[site].line, tree.nodes[site].column, 1);
    none => {}
  }
}

// The first local or parameter name a function declares twice, or "". Frame
// storage is named by binding, so a repeat keeps a function out of the
// general frame (frameLocalNamesAreUnique).
function repeatedFrameLocalName(in body: StatementArena, in parameters: Array<Parameter>): String {
  let names = Array<String>();
  for (const parameter of parameters) {
    names.push(copy parameter.name);
  }
  const closureOwned = closureOwnedStatements(body);
  let index: usize = 0;
  while (index < body.nodes.length) {
    if (!closureOwned[index] && body.nodes[index].kind == StatementKind.variableStatement) {
      for (const name of names) {
        if (name == body.nodes[index].name) return copy name;
      }
      names.push(copy body.nodes[index].name);
    }
    index = index + 1;
  }
  return "";
}

// A `for` loop over a type that implements `Iterator<T>`, or a type parameter
// it bounds, steps the iterator with `next` until `none`. Returns whether the
// statement is such a loop: the checker left the type `next` gives, `Option<T>`,
// under the loop's step key. The tier native runs: a synchronous function, and
// elements the binding can own.
function validateIteratorLoop(
  in path: String,
  in graph: ModuleGraph,
  moduleIndex: usize,
  in body: StatementArena,
  index: usize,
  asynchronous: boolean
): boolean throws ModuleResolveError {
  let iterableType = "";
  let temporary = true;
  match (in body.nodes[index].expression) {
    some(iterable) => match (in iterable.tree) {
      some(tree) => {
        iterableType = resolvedExpressionType(graph, moduleIndex, tree, tree.root);
        let place = tree.root;
        while ((tree.nodes[place].kind == ExpressionKind.memberExpression && tree.nodes[place].children.length == 1)
          || (tree.nodes[place].kind == ExpressionKind.indexExpression && tree.nodes[place].children.length > 0)) {
          place = tree.nodes[place].children[0];
        }
        temporary = tree.nodes[place].kind != ExpressionKind.identifierExpression;
      }
      none => {}
    }
    none => {}
  }
  const evidence = view graph.modules[moduleIndex].semanticEvidence;
  const step = expressionResolutionIndex(evidence, iteratorStepKey(body.nodes[index].offset));
  if (step >= evidence.expressionResolutions.length) return false;
  const element = match (genericTypeShape(evidence.expressionResolutions[step].typeName)) {
    some(option) => copy option.arguments[0];
    none => return false;
  };
  const line = body.nodes[index].line;
  const column = body.nodes[index].column;
  // Stage 0 has the same rule, in these words.
  if (asynchronous) {
    throw loweringBoundary(path, "Z0700",
      "persistent async for...of currently requires Array, fixed array, Slice, Map, or Set storage",
      line, column, 3);
  }
  // What a type parameter stands for may own storage.
  const declaredElement = iteratorElementType(graph.modules, moduleIndex, iterableType);
  const typeParameter = declaredElement.byteLength == 0;
  if (body.nodes[index].objectBindings.length > 0 || body.nodes[index].arrayBindings.length > 0) {
    throw loweringBoundary(path, "Z1000",
      "destructuring for bindings over an Iterator<T> are not executable in the native compiler yet",
      line, column, 3);
  }
  if (stringStartsWith(element, "view ")) {
    throw loweringBoundary(path, "Z1000",
      `a for loop over an Iterator<T> that yields "${element}" is not executable in the native compiler yet; step it with next()`,
      line, column, 3);
  }
  const iteratorVisiting = Array<String>();
  if (temporary && (typeParameter || typeHasCleanup(graph.modules, moduleIndex, iterableType, iteratorVisiting))) {
    throw loweringBoundary(path, "Z1000",
      "a for loop over a temporary Iterator<T> that owns storage is not executable in the native compiler yet; bind it with `let` and iterate it `inout`",
      line, column, 3);
  }
  return true;
}

// A loop finds the iterator it steps again at each pass. An index would then
// be read again too, and a field of a temporary would be a new one.
function validateSteppedPlace(
  in path: String,
  in tree: ExpressionTree,
  line: usize,
  column: usize
): void throws ModuleResolveError {
  let place = tree.root;
  while (tree.nodes[place].kind == ExpressionKind.memberExpression && tree.nodes[place].children.length == 1) {
    place = tree.nodes[place].children[0];
  }
  if (tree.nodes[place].kind == ExpressionKind.indexExpression) {
    throw loweringBoundary(path, "Z1000",
      "a for loop over an iterator inside a collection element is not executable in the native compiler yet; step it with next()",
      line, column, 3);
  }
  if (place != tree.root && tree.nodes[place].kind != ExpressionKind.identifierExpression) {
    throw loweringBoundary(path, "Z1000",
      "a for loop over a field of a temporary iterator owner is not executable in the native compiler yet; bind the owner first",
      line, column, 3);
  }
}

function validateNativeBody(
  in path: String,
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in body: StatementArena,
  asynchronous: boolean,
  allowNonTailPlacedAsyncCall: boolean,
  in typeParameters: Array<String>,
  scopeStart: usize,
  in parameters: Array<Parameter>,
  frameScopes: boolean
): void throws ModuleResolveError {
  try validateNativeThreadBlockCaptures(path, moduleIndex, modules, graph, body, scopeStart, parameters);
  const armValues = matchArmValueStatements(body);
  let statementIndex: usize = 0;
  while (statementIndex < body.nodes.length) {
    const statement = view body.nodes[statementIndex];
    if (moduleIndex < graph.modules.length) {
      match (in statement.expression) {
        some(syntax) => match (in syntax.tree) {
          some(tree) => {
            try validateContextFreeCallbacks(path, graph, moduleIndex, body, parameters, tree);
            try validateObjectiveCCompletionValues(path, graph, moduleIndex, tree);
            try validateNestedTryAwaitOrder(path, tree);
          }
          none => {}
        }
        none => {}
      }
      match (in statement.secondExpression) {
        some(syntax) => match (in syntax.tree) {
          some(tree) => {
            try validateContextFreeCallbacks(path, graph, moduleIndex, body, parameters, tree);
            try validateObjectiveCCompletionValues(path, graph, moduleIndex, tree);
            try validateNestedTryAwaitOrder(path, tree);
          }
          none => {}
        }
        none => {}
      }
    }
    match (in statement.expression) {
      some(expression) => try validateNativeExpression(
        path,
        moduleIndex,
        modules,
        graph,
        expression,
        statement.kind == StatementKind.returnStatement,
        allowNonTailPlacedAsyncCall,
        typeParameters
      );
      none => {}
    }
    match (in statement.secondExpression) {
      some(expression) => try validateNativeExpression(
        path,
        moduleIndex,
        modules,
        graph,
        expression,
        false,
        allowNonTailPlacedAsyncCall,
        typeParameters
      );
      none => {}
    }
    try validateValueScopePosition(path, body, statementIndex, false);
    try validateValueScopePosition(path, body, statementIndex, true);
    try validateArmEarlySelects(path, body, statementIndex, false, asynchronous);
    try validateArmEarlySelects(path, body, statementIndex, true, asynchronous);
    try validateLoopValuePosition(path, body, statementIndex, false, asynchronous, armValues[statementIndex]);
    try validateLoopValuePosition(path, body, statementIndex, true, asynchronous, false);
    try validateMatchValuePosition(path, graph, moduleIndex, body, statementIndex, false, armValues[statementIndex]);
    try validateMatchValuePosition(path, graph, moduleIndex, body, statementIndex, true, armValues[statementIndex]);
    // An async generator's `yield` runs in the general frame only.
    if (statement.kind == StatementKind.yieldStatement && asynchronous && !frameScopes) {
      throw loweringBoundary(
        path,
        "Z0700",
        "async-generator yield is not executable in the native compiler yet",
        statement.line,
        statement.column,
        5
      );
    }
    // A value-producing scope leaves its value in the general frame; a
    // function that cannot run as one has nowhere to put it.
    if (!frameScopes && statementRunsValueScope(body, statementIndex)) {
      const repeated = repeatedFrameLocalName(body, parameters);
      const reason = repeated.byteLength > 0
        ? `; a frame stores one binding per name, and "${repeated}" is declared twice`
        : "";
      throw loweringBoundary(
        path,
        "Z0700",
        `a value-producing async scope is not executable in this function in the native compiler yet${reason}`,
        statement.line,
        statement.column,
        5
      );
    }
    // A general async frame joins its unnamed scopes' spawn slots itself.
    if (statement.kind == StatementKind.asyncScopeStatement && !frameScopes) {
      if (!nativeCallableTaskScopeCandidate(body, statementIndex)) {
        throw loweringBoundary(
          path,
          "Z0700",
          "async scope is not executable in the native compiler yet",
          statement.line,
          statement.column,
          5
        );
      }
    }
    if (
      statement.kind == StatementKind.unsafeStatement
      && !nativeUncheckedStoreBlock(body, statementIndex)
    ) {
      throw loweringBoundary(
        path,
        "Z1000",
        "unsafe statements are not executable in the native compiler yet",
        statement.line,
        statement.column,
        6
      );
    }
    if (statement.kind == StatementKind.destructureStatement) {
      if (statement.arrayBindings.length > 0) {
        let sourceType = "";
        let viewed = false;
        match (in statement.expression) {
          some(expression) => match (in expression.tree) {
            some(tree) => {
              const root = tree.root;
              sourceType = resolvedExpressionType(
                graph,
                moduleIndex,
                tree,
                root
              );
              viewed = stringStartsWith(sourceType, "view ");
              if (viewed && sourceType.byteLength > 5) {
                sourceType = sourceType.copyBytes(5, sourceType.byteLength);
              }
            }
            none => {}
          }
          none => {}
        }
        let positionalStorage = false;
        match (genericTypeShape(sourceType)) {
          some(generic) => positionalStorage = (
              generic.base == "Array"
              || generic.base == "Slice"
            )
            && generic.arguments.length == 1;
          none => {}
        }
        if (nativeFixedArrayTypeSupported(sourceType)) {
          positionalStorage = true;
        }
        if (!positionalStorage) throw loweringBoundary(
            path,
            "Z1000",
            `native array destructuring currently requires fixed-array, Array<T>, or Slice<T> storage, found ${sourceType}`,
            statement.line,
            statement.column,
            5
          );
      }
    }
    if (
      statement.kind == StatementKind.forAwaitStatement
      || statement.kind == StatementKind.forTryAwaitStatement
    ) {
      // A general frame steps async generators; destructured bindings are a later tier.
      if (!frameScopes) {
        throw loweringBoundary(path, "Z0700", "asynchronous iteration is not executable in the native compiler yet",
          statement.line, statement.column, 3);
      }
      if (statement.objectBindings.length > 0 || statement.arrayBindings.length > 0) {
        throw loweringBoundary(path, "Z1000", "destructuring for bindings are not executable in the native compiler yet",
          statement.line, statement.column, 3);
      }
    }
    if (statement.kind == StatementKind.forStatement) {
      const stepped = try validateIteratorLoop(path, graph, moduleIndex, body, statementIndex, asynchronous);
      if (statement.mutableBinding && !stepped) {
        throw loweringBoundary(
          path,
          "Z1000",
          "inout iteration is not executable in the native compiler yet",
          statement.line,
          statement.column,
          3
        );
      }
      // An object pattern reads each element's fields; a positional one
      // has no lowering yet.
      if (statement.arrayBindings.length > 0) {
        throw loweringBoundary(
          path,
          "Z1000",
          "destructuring for bindings are not executable in the native compiler yet",
          statement.line,
          statement.column,
          3
        );
      }
      match (in statement.expression) {
        some(iterable) => match (in iterable.tree) {
          some(tree) => {
            const root = tree.root;
            const writtenType = resolvedExpressionType(
              graph,
              moduleIndex,
              tree,
              root
            );
            const iterableType = transparentTypeName(graph.modules, moduleIndex, writtenType);
            if (stepped || stringStartsWith(iterableType, "Generator<")) {
              try validateSteppedPlace(path, tree, statement.line, statement.column);
            }
            if (
              iterableType.byteLength > 0
              && !stepped
              && !typeUsesGeneric(iterableType, "Array")
              && !typeUsesGeneric(iterableType, "Map")
              && !typeUsesGeneric(iterableType, "Set")
              && !typeUsesGeneric(iterableType, "Slice")
              && !stringStartsWith(iterableType, "Generator<")
              && !nativeFixedArrayTypeSupported(iterableType)
            ) {
              throw loweringBoundary(
                path,
                "Z1000",
                `iteration over "${iterableType}" is not executable in the native compiler yet; Array, fixed arrays, Slice, Map, Set, Generator, and a type that implements Iterator<T> are supported`,
                statement.line,
                statement.column,
                3
              );
            }
            // A value a generator gives is the loop's own. A pattern takes
            // its fields only when they own nothing: Stage 0 has the same
            // rule, in these words.
            if (statement.objectBindings.length > 0 && stringStartsWith(iterableType, "Generator<")) {
              const yielded = iterationElementType(iterableType);
              const yieldedVisiting = Array<String>();
              if (typeHasCleanup(graph.modules, moduleIndex, yielded, yieldedVisiting)) {
                throw loweringBoundary(path, "Z0311",
                  "destructuring ownership-bearing Iterator elements is deferred in the synchronous iterator tier",
                  statement.line, statement.column, 3);
              }
            }
            // An async frame steps a collection only: it has no place for a
            // generator's handle. Stage 0 has the same rule, in these words.
            if (frameScopes && stringStartsWith(iterableType, "Generator<")) {
              throw loweringBoundary(path, "Z0700",
                "persistent async for...of currently requires Array, fixed array, Slice, Map, or Set storage",
                tree.nodes[root].line, tree.nodes[root].column, 3);
            }
            // A generator's frame keeps a collection loop's position across
            // a `yield`. It has no place yet for an iterator and the value
            // it last gave: Stage 0 has the same rule, in these words. An
            // async generator names its own limit.
            if (!asynchronous && (stepped || stringStartsWith(iterableType, "Generator<"))
              && statementContainsYield(body, statementIndex)) {
              throw loweringBoundary(path, "Z1000",
                "yield inside custom Iterator for...of is deferred beyond the persistent collection-loop tier",
                statement.line, statement.column, 3);
            }
          }
          none => {}
        }
        none => {}
      }
    }
    statementIndex = statementIndex + 1;
  }
}

function nativeYieldFrameStorageSupported(
  in modules: Array<ParsedModule>, in graph: ModuleGraph, moduleIndex: usize, in name: String,
  in visiting: Array<String>
): boolean {
  if (name == "String" || name == "cstring" || isPlainValueTypeName(name)
    || name == "__z_std_text_Utf8Error"
    || name == "TaskScope" || name == "TaskControl") return true;
  const parsedModule = parsedModuleIndexForGraphModule(modules, graph, moduleIndex);
  if (parsedModule < modules.length) {
    for (const declaration of modules[parsedModule].program.imports) {
      if (declaration.header != "std/async") continue;
      for (const binding of declaration.bindings) {
        if (binding.localName == name
          && (binding.importedName == "TaskScope" || binding.importedName == "TaskControl")) return true;
      }
    }
  }
  if (stringStartsWith(name, "readonly ")) {
    const target = name.copyBytes(9, name.byteLength);
    return nativeYieldFrameStorageSupported(modules, graph, moduleIndex, target, visiting);
  }
  const actual = transparentTypeName(graph.modules, moduleIndex, name);
  if (actual != name) {
    return nativeYieldFrameStorageSupported(modules, graph, moduleIndex, actual, visiting);
  }
  const nullable = nullableTargetType(name);
  if (nullable.byteLength > 0) {
    return nativeYieldFrameStorageSupported(modules, graph, moduleIndex, nullable, visiting);
  }
  // A function value owns a retained context and releases it as a frame owner.
  match (nativeFunctionSignature(name)) {
    some(_) => return true;
    none => {}
  }
  // A fixed array is inline storage of its elements.
  match (fixedArrayShape(name)) {
    some(shape) => return nativeYieldFrameStorageSupported(modules, graph, moduleIndex, shape.elementType, visiting);
    none => {}
  }
  match (genericTypeShape(name)) {
    some(generic) => {
      // The lifetime of a `Once` initialization holds the cell, not its value.
      if (generic.base == "OnceLifetime" && generic.arguments.length == 1) return true;
      // A frame's Task<T> local is its spawn's invocation slot (the shape rule
      // admits only spawn-initialized task locals).
      if (generic.base != "Array" && generic.base != "Option"
        && generic.base != "Result" && generic.base != "Mutex"
        && generic.base != "Map" && generic.base != "Task"
        && generic.base != "GeneratorStep" && generic.base != "Generator"
        && generic.base != "AsyncGenerator") {
        if (parsedModule >= modules.length) return false;
        const channelKind = channelTypeKind(modules[parsedModule].program, generic.base);
        if (channelKind.byteLength == 0) return false;
      }
      let argumentIndex: usize = 0;
      for (const argument of generic.arguments) {
        // Result<void, E> has a payload-free success variant, not a void slot;
        // a Task<void> slot holds no result.
        if (((generic.base == "Result" || generic.base == "Task") && argumentIndex == 0 && argument == "void")
          || ((generic.base == "Generator" || generic.base == "AsyncGenerator") && argument == "void")) {
          argumentIndex = argumentIndex + 1;
          continue;
        }
        if (!nativeYieldFrameStorageSupported(modules, graph, moduleIndex, argument, visiting)) return false;
        argumentIndex = argumentIndex + 1;
      }
      return true;
    }
    none => {}
  }
  const location = match (typeSymbolLocation(graph.modules, moduleIndex, name)) {
    some(found) => found;
    none => return false;
  };
  const identity = `${location.moduleIndex}:${location.symbolIndex}`;
  for (const seen of visiting) { if (seen == identity) return true; }
  const symbol = view graph.modules[location.moduleIndex].symbols[location.symbolIndex];
  match (in symbol.typeSignature) {
    some(signature) => {
      if (signature.foreignKind == "objcInterface"
        || signature.foreignKind == "objcProtocol") return true;
      // A C++ value lives in constructed frame storage (Z_FrameCxx).
      if (signature.foreignKind == "value" || signature.foreignKind == "moveValue") return true;
    }
    none => {}
  }
  // A trait value owns its box and drops it through its vtable.
  if (symbolIsZTrait(symbol)) return true;
  if (symbol.kind != ModuleSymbolKind.structSymbol
    && symbol.kind != ModuleSymbolKind.classSymbol
    && symbol.kind != ModuleSymbolKind.enumSymbol) return false;
  return match (in symbol.typeSignature) {
    some(signature) => {
      if (signature.foreignKind.byteLength != 0) return false;
      // A class value in a frame is a counted reference; its fields stay in
      // the instance, so they need no frame storage of their own.
      if (symbol.kind == ModuleSymbolKind.classSymbol) return true;
      let next = copy visiting;
      next.push(identity);
      for (const field of signature.fields) {
        if (!nativeYieldFrameStorageSupported(modules, graph, location.moduleIndex, field.typeName, next)) return false;
      }
      for (const variant of signature.variants) {
        if (variant.payloadType.byteLength > 0
          && !nativeYieldFrameStorageSupported(modules, graph, location.moduleIndex, variant.payloadType, next)) return false;
      }
      select true;
    }
    none => false;
  };
}

// The endpoint kind ("Sender", "Receiver") when this node calls that
// endpoint's asynchronous operation (`send`, `receive`), else "".
function asyncChannelOperationKind(
  moduleIndex: usize, in program: Program, in graph: ModuleGraph, in tree: ExpressionTree, index: usize
): String {
  const call = view tree.nodes[index];
  if (call.kind != ExpressionKind.callExpression || call.children.length == 0) return "";
  const callee = view tree.nodes[call.children[0]];
  if (callee.kind != ExpressionKind.memberExpression || callee.children.length != 1) return "";
  if (callee.value != "send" && callee.value != "receive") return "";
  const receiver = resolvedExpressionType(graph, moduleIndex, tree, callee.children[0]);
  const actual = transparentTypeName(graph.modules, moduleIndex, receiver);
  return match (genericTypeShape(actual)) {
    some(shape) => {
      const kind = channelTypeKind(program, shape.base);
      if ((kind == "Sender" && callee.value == "send") || (kind == "Receiver" && callee.value == "receive")) return kind;
      select "";
    }
    none => "";
  };
}

// Whether the function awaits a channel operation itself, outside closures.
function functionAwaitsChannelOperation(
  moduleIndex: usize, in program: Program, in graph: ModuleGraph, in declaration: FunctionDeclaration
): boolean {
  if (!declaration.asynchronous || !programUsesChannels(program)) return false;
  const closureOwned = closureOwnedStatements(declaration.body);
  let statementIndex: usize = 0;
  for (const statement of declaration.body.nodes) {
    statementIndex = statementIndex + 1;
    if (closureOwned[statementIndex - 1]) continue;
    if (syntaxAwaitsChannelOperation(moduleIndex, program, graph, statement.expression)
      || syntaxAwaitsChannelOperation(moduleIndex, program, graph, statement.secondExpression)) return true;
  }
  return false;
}

function syntaxAwaitsChannelOperation(
  moduleIndex: usize, in program: Program, in graph: ModuleGraph, in syntax: Option<ExpressionSyntax>
): boolean {
  return match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => treeAwaitsChannelOperation(moduleIndex, program, graph, tree, tree.root);
      none => false;
    }
    none => false;
  };
}

function treeAwaitsChannelOperation(
  moduleIndex: usize, in program: Program, in graph: ModuleGraph, in tree: ExpressionTree, index: usize
): boolean {
  const node = view tree.nodes[index];
  // A closure awaits in a frame of its own.
  if (node.kind == ExpressionKind.closureExpression) return false;
  if (node.kind == ExpressionKind.awaitExpression && node.children.length == 1) {
    const kind = asyncChannelOperationKind(moduleIndex, program, graph, tree, node.children[0]);
    if (kind.byteLength > 0) return true;
  }
  for (const child of node.children) {
    if (treeAwaitsChannelOperation(moduleIndex, program, graph, tree, child)) return true;
  }
  return false;
}

// A channel operation runs as a leaf task its frame starts: a receive must be
// awaited directly, and a send awaited or started as a task directly, by a
// named function or a block-bodied closure.
function validateNativeChannelExpression(
  in path: String, moduleIndex: usize, in program: Program,
  in graph: ModuleGraph, in syntax: ExpressionSyntax
): void throws ModuleResolveError {
  match (in syntax.tree) {
    some(tree) => {
      let parents = Array<usize>();
      for (const _ of tree.nodes) { parents.push(tree.nodes.length); }
      let parent: usize = 0;
      while (parent < tree.nodes.length) {
        for (const child of tree.nodes[parent].children) { parents[child] = parent; }
        parent = parent + 1;
      }
      let index: usize = 0;
      while (index < tree.nodes.length) {
        const call = view tree.nodes[index];
        const kind = asyncChannelOperationKind(moduleIndex, program, graph, tree, index);
        index = index + 1;
        if (kind.byteLength == 0) continue;
        const awaiting = parents[index - 1];
        const direct = awaiting < tree.nodes.length && (tree.nodes[awaiting].kind == ExpressionKind.awaitExpression
          || (kind == "Sender" && tree.nodes[awaiting].kind == ExpressionKind.spawnExpression));
        if (!direct && kind == "Sender") {
          throw loweringBoundary(path, "Z0700",
            "native Sender.send must be awaited or started as a task directly: write `await sender.send(value)` or `task sender.send(value)`",
            call.line, call.column, 1);
        }
        if (!direct) {
          throw loweringBoundary(path, "Z0700",
            "native Receiver.receive must be awaited directly: write `await receiver.receive()`",
            call.line, call.column, 1);
        }
        const operation = kind == "Sender" ? "sender.send(value)" : "receiver.receive()";
        const verb = tree.nodes[awaiting].kind == ExpressionKind.spawnExpression ? "task" : "await";
        let ancestor = parents[awaiting];
        while (ancestor < tree.nodes.length) {
          if (tree.nodes[ancestor].kind == ExpressionKind.closureExpression) {
            throw loweringBoundary(path, "Z0700",
              `native \`${verb} ${operation}\` cannot run in an expression-bodied closure yet; run it in a named async function or a block-bodied closure`,
              call.line, call.column, 1);
          }
          ancestor = parents[ancestor];
        }
      }
    }
    none => {}
  }
}

// While a match arm waits, its frame keeps what the arm binds. Three kinds of
// value can't move there yet: a part of a C union, a C++ value, and a struct or
// enum with an Objective-C object in it.
function validateWaitingArms(
  in path: String, moduleIndex: usize, in graph: ModuleGraph, in body: StatementArena
): void throws ModuleResolveError {
  for (const statement of body.nodes) {
    try validateWaitingArmsIn(path, moduleIndex, graph, body, statement.expression);
    try validateWaitingArmsIn(path, moduleIndex, graph, body, statement.secondExpression);
  }
}

function validateWaitingArmsIn(
  in path: String, moduleIndex: usize, in graph: ModuleGraph, in body: StatementArena,
  in syntax: Option<ExpressionSyntax>
): void throws ModuleResolveError {
  const tree = match (in syntax) {
    some(expression) => copy expression.tree;
    none => return;
  };
  match (in tree) {
    some(nodes) => {
      for (const node of nodes.nodes) {
        if (node.kind != ExpressionKind.matchExpression) continue;
        let arm: usize = 1;
        while (arm < node.children.length) {
          try validateWaitingArm(path, moduleIndex, graph, body, nodes, node.offset, node.children[arm]);
          arm = arm + 1;
        }
      }
    }
    none => {}
  }
}

function validateWaitingArm(
  in path: String, moduleIndex: usize, in graph: ModuleGraph, in body: StatementArena,
  in tree: ExpressionTree, matchOffset: usize, arm: usize
): void throws ModuleResolveError {
  let waits = false;
  for (const held of tree.nodes[arm].statements) {
    if (statementContainsSuspension(body, held) || statementContainsYield(body, held)) waits = true;
  }
  if (!waits || tree.nodes[arm].children.length != 1) return;
  const pattern = view tree.nodes[tree.nodes[arm].children[0]];
  const evidence = view graph.modules[moduleIndex].semanticEvidence;
  let kept = "";
  for (const union of evidence.foreignUnionMatches) {
    if (union.offset == matchOffset) kept = "a part of a C union";
  }
  for (const binding of evidence.bindingResolutions) {
    if (binding.offset != pattern.offset || stringStartsWith(binding.typeName, "view ")) continue;
    const visiting = Array<String>();
    if (nativeTypeNameHoldsCxx(graph, moduleIndex, binding.typeName, 0)) kept = "a C++ value";
    else if (!typeIsNativeObjCReference(graph.modules, moduleIndex, binding.typeName)
      && typeHoldsObjCReference(graph, moduleIndex, binding.typeName, visiting)) {
      kept = "a value with an Objective-C object in it";
    }
  }
  if (kept.byteLength == 0) return;
  throw loweringBoundary(path, "Z1000",
    `a match arm that waits cannot keep "${pattern.value}", ${kept}, in the native compiler yet; take what you need from it and wait after the match`,
    pattern.line, pattern.column, pattern.value.byteLength);
}

// A generic template's types that name its type parameters have no storage
// until an instance gives them one, so the template check leaves them out.
function validateYieldFrameStorage(
  in path: String,
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in declaration: FunctionDeclaration,
  in typeParameters: Array<String>
): void throws ModuleResolveError {
  match (in declaration.errorType) {
    some(error) => {
      if (typeMentionsAnyParameter(error.name, typeParameters)) {} else {
      const visiting = Array<String>();
      if (!nativeYieldFrameStorageSupported(modules, graph, moduleIndex, error.name, visiting)) {
        throw loweringBoundary(path, "Z0700", "native yield-frame error requires supported owned frame storage",
          declaration.line, declaration.column, 5);
      }
      }
    }
    none => {}
  }
  for (const parameter of declaration.parameters) {
    // A borrowed parameter is a pointer in the frame; its value stays put.
    // A Slice parameter views caller storage the suspended caller keeps alive.
    if (parameter.mode != ParameterMode.value) continue;
    match (genericTypeShape(parameter.type.name)) {
      some(shape) => if (shape.base == "Slice") continue;
      none => {}
    }
    if (typeMentionsAnyParameter(parameter.type.name, typeParameters)) continue;
    const visiting = Array<String>();
    if (!nativeYieldFrameStorageSupported(modules, graph, moduleIndex, parameter.type.name, visiting)) {
      throw loweringBoundary(path, "Z0700",
        `native yield-frame parameter "${parameter.name}" requires supported owned frame storage; borrowed views and other native storage remain outside this tier`,
        parameter.line, parameter.column, parameter.name.byteLength);
    }
  }
  for (const statement of declaration.body.nodes) {
    // The compiler-created owner must be supported too, even when none of
    // its unsupported fields are selected into user-visible bindings.
    if (statement.kind == StatementKind.destructureStatement) {
      match (in statement.expression) {
        some(syntax) => match (in syntax.tree) {
          some(tree) => {
            const root = tree.root;
            const sourceType = resolvedExpressionType(graph, moduleIndex, tree, root);
            const visiting = Array<String>();
            if (!typeMentionsAnyParameter(sourceType, typeParameters)
              && !nativeYieldFrameStorageSupported(modules, graph, moduleIndex, sourceType, visiting)) {
              throw loweringBoundary(path, "Z0700",
                "native yield-frame destructuring source requires supported owned frame storage; borrowed views and other native storage remain outside this tier",
                statement.line, statement.column, 5);
            }
          }
          none => {}
        }
        none => {}
      }
    }
    for (const binding of graph.modules[moduleIndex].semanticEvidence.bindingResolutions) {
      let matches = statement.kind == StatementKind.variableStatement
        && binding.offset == statement.nameOffset;
      for (const field of statement.objectBindings) {
        if (binding.offset == field.bindingOffset) matches = true;
      }
      if (!matches) continue;
      if (typeMentionsAnyParameter(binding.typeName, typeParameters)) continue;
      const visiting = Array<String>();
      if (statement.kind == StatementKind.variableStatement
        && initializesBorrowingClosure(graph, moduleIndex, statement)) {
        throw storedBorrowingClosureBoundary(path, statement);
      }
      if (!nativeYieldFrameStorageSupported(modules, graph, moduleIndex, binding.typeName, visiting)) {
        throw loweringBoundary(path, "Z0700",
          `native yield-frame local "${binding.name}" requires supported owned frame storage; borrowed views and other native storage remain outside this tier`,
          binding.line, binding.column, binding.name.byteLength);
      }
    }
  }
}

// A closure without `move` reads the locals around it where they are. While its
// function waits, a frame keeps the locals but not the addresses the closure
// has. One passed straight to a call is done before the next wait.
function storedBorrowingClosureBoundary(in path: String, in statement: Statement): ModuleResolveError {
  return loweringBoundary(path, "Z0700",
    `closure "${statement.name}" borrows what is around it, which an async function or a generator cannot keep while it waits; write it with \`move\`, or where it is passed`,
    statement.nameLine, statement.nameColumn, statement.name.byteLength);
}

function refuseStoredBorrowingClosures(
  in path: String, moduleIndex: usize, in graph: ModuleGraph, in body: StatementArena, in statements: Array<usize>
): void throws ModuleResolveError {
  for (const index of statements) {
    const statement = view body.nodes[index];
    if (statement.kind == StatementKind.variableStatement
      && initializesBorrowingClosure(graph, moduleIndex, statement)) {
      throw storedBorrowingClosureBoundary(path, statement);
    }
    try refuseStoredBorrowingClosures(path, moduleIndex, graph, body, statement.children);
    try refuseStoredBorrowingClosuresIn(path, moduleIndex, graph, body, statement.expression);
    try refuseStoredBorrowingClosuresIn(path, moduleIndex, graph, body, statement.secondExpression);
  }
}

// The blocks inside a value, such as a match's arms. A closure's are its own.
function refuseStoredBorrowingClosuresIn(
  in path: String, moduleIndex: usize, in graph: ModuleGraph, in body: StatementArena,
  in syntax: Option<ExpressionSyntax>
): void throws ModuleResolveError {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        for (const node of tree.nodes) {
          if (node.kind == ExpressionKind.closureExpression) continue;
          try refuseStoredBorrowingClosures(path, moduleIndex, graph, body, node.statements);
        }
      }
      none => {}
    }
    none => {}
  }
}

function initializesBorrowingClosure(in graph: ModuleGraph, moduleIndex: usize, in statement: Statement): boolean {
  match (in statement.expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        if (tree.root >= tree.nodes.length) return false;
        return tree.nodes[tree.root].kind == ExpressionKind.closureExpression
          && tree.nodes[tree.root].value != "move"
          && !closureCapturesNothing(graph, moduleIndex, tree.nodes[tree.root].offset);
      }
      none => {}
    }
    none => {}
  }
  return false;
}

// An await the frame hoists ahead of its statement holds its result in a
// frame temporary until its statement takes or releases it, so the result
// needs storage a frame can hold, as a local does.
function validateHoistedAwaitResults(
  in path: String,
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in statement: Statement,
  in tree: ExpressionTree,
  statementRoot: boolean,
  placedSelect: boolean
): void throws ModuleResolveError {
  let handled = tree.nodes.length;
  // A whole assigned or selected value moves straight into its destination.
  if ((statementRoot && statement.kind == StatementKind.selectStatement)
    || (!statementRoot && statement.kind == StatementKind.assignmentStatement)) {
    handled = tree.root;
  }
  // A placed block's `select` returns from the block's own function.
  const returns = statement.kind == StatementKind.returnStatement
    || (placedSelect && statement.kind == StatementKind.selectStatement);
  // A destructured value moves into the frame's hidden owner the same way,
  // and a matched value into the match, which owns what its arms leave.
  if (statementRoot && (statement.kind == StatementKind.variableStatement
    || statement.kind == StatementKind.destructureStatement
    || statement.kind == StatementKind.expressionStatement
    || statement.kind == StatementKind.matchStatement
    || returns)) {
    handled = tree.root;
    if (statement.kind == StatementKind.matchStatement) {
      // The subject is the match's first child; `match (in ...)` only borrows it.
      const consumes = tree.nodes[handled].kind == ExpressionKind.matchExpression
        && tree.nodes[handled].value != "in" && tree.nodes[handled].children.length > 0;
      handled = consumes ? tree.nodes[handled].children[0] : tree.nodes.length;
    }
    if (handled < tree.nodes.length
      && (tree.nodes[handled].kind == ExpressionKind.tryExpression
      || tree.nodes[handled].kind == ExpressionKind.attemptExpression)
      && tree.nodes[handled].children.length == 1) handled = tree.nodes[handled].children[0];
  }
  let index: usize = 0;
  while (index < tree.nodes.length) {
    const node = view tree.nodes[index];
    if (node.kind == ExpressionKind.awaitExpression && index != handled) {
      // `attempt await f()` hoists the materialized Result; `try await f()`
      // holds the success value.
      let valueNode = index;
      let parent: usize = 0;
      while (parent < tree.nodes.length) {
        if ((tree.nodes[parent].kind == ExpressionKind.attemptExpression
          || tree.nodes[parent].kind == ExpressionKind.tryExpression)
          && tree.nodes[parent].children.length == 1 && tree.nodes[parent].children[0] == index) valueNode = parent;
        parent = parent + 1;
      }
      const typeName = resolvedExpressionType(graph, moduleIndex, tree, valueNode);
      if (typeName.byteLength == 0) {
        throw loweringBoundary(path, "Z0700", "a nested await result in this position is not executable yet",
          node.line, node.column, 5);
      }
      // A cleanup-free result is a plain temporary.
      const cleanupVisiting = Array<String>();
      const visiting = Array<String>();
      const objCVisiting = Array<String>();
      if (typeHasCleanup(graph.modules, moduleIndex, typeName, cleanupVisiting)
        && (!nativeYieldFrameStorageSupported(modules, graph, moduleIndex, typeName, visiting)
        || typeHoldsObjCReference(graph, moduleIndex, typeName, objCVisiting))) {
        throw loweringBoundary(path, "Z0700",
          "a nested await result requires supported owned frame storage; Objective-C references, borrowed views, and other native storage remain outside this tier",
          node.line, node.column, 5);
      }
    }
    index = index + 1;
  }
}

// A `try await` inside a larger expression runs ahead of its statement, as a
// prelude, in source order with the statement's awaits but after its
// value-producing scopes. Suspensions are awaited in source order, so one
// written before such a scope is refused.
function validateNestedTryAwaitOrder(in path: String, in tree: ExpressionTree): void throws ModuleResolveError {
  let tries = Array<usize>();
  let scopes = Array<usize>();
  collectTryAwaitsAndScopes(tree, tree.root, inout tries, inout scopes);
  for (const attempted of tries) {
    for (const valueScope of scopes) {
      if (tree.nodes[valueScope].offset > tree.nodes[attempted].offset) {
        throw loweringBoundary(path, "Z0700",
          "a `try await` before a value-producing async scope in the same expression is not executable in the native compiler yet; bind one of them to a const first",
          tree.nodes[attempted].line, tree.nodes[attempted].column, 3);
      }
    }
  }
}

// The `try await`s and value-producing scopes of an expression, outside its
// closures.
function collectTryAwaitsAndScopes(
  in tree: ExpressionTree, index: usize, inout tries: Array<usize>, inout scopes: Array<usize>
): void {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.closureExpression) return;
  if (node.kind == ExpressionKind.tryExpression && node.children.length == 1
    && tree.nodes[node.children[0]].kind == ExpressionKind.awaitExpression) {
    tries.push(index);
    return;
  }
  if (node.kind == ExpressionKind.asyncScopeExpression) {
    scopes.push(index);
    return;
  }
  for (const child of node.children) {
    collectTryAwaitsAndScopes(tree, child, inout tries, inout scopes);
  }
}

// Whether a value of this type holds an Objective-C reference in its own
// storage, which a frame temporary does not hold yet.
function typeHoldsObjCReference(in graph: ModuleGraph, moduleIndex: usize, in name: String, in visiting: Array<String>): boolean {
  const actual = transparentTypeName(graph.modules, moduleIndex, name);
  if (typeIsNativeObjCReference(graph.modules, moduleIndex, actual)) return true;
  const nullable = nullableTargetType(actual);
  if (nullable.byteLength > 0) return typeHoldsObjCReference(graph, moduleIndex, nullable, visiting);
  match (fixedArrayShape(actual)) {
    some(shape) => return typeHoldsObjCReference(graph, moduleIndex, shape.elementType, visiting);
    none => {}
  }
  match (genericTypeShape(actual)) {
    some(generic) => {
      if (generic.base != "Option" && generic.base != "Result") return false;
      for (const argument of generic.arguments) {
        if (typeHoldsObjCReference(graph, moduleIndex, argument, visiting)) return true;
      }
      return false;
    }
    none => {}
  }
  const location = match (typeSymbolLocation(graph.modules, moduleIndex, actual)) {
    some(found) => found;
    none => return false;
  };
  const symbol = view graph.modules[location.moduleIndex].symbols[location.symbolIndex];
  if (symbol.kind != ModuleSymbolKind.structSymbol && symbol.kind != ModuleSymbolKind.enumSymbol) return false;
  const identity = `${location.moduleIndex}:${location.symbolIndex}`;
  for (const seen of visiting) {
    if (seen == identity) return false;
  }
  let next = copy visiting;
  next.push(identity);
  return match (in symbol.typeSignature) {
    some(signature) => {
      for (const field of signature.fields) {
        if (typeHoldsObjCReference(graph, location.moduleIndex, field.typeName, next)) return true;
      }
      for (const variant of signature.variants) {
        if (variant.payloadType.byteLength > 0
          && typeHoldsObjCReference(graph, location.moduleIndex, variant.payloadType, next)) return true;
      }
      select false;
    }
    none => false;
  };
}

// Statements of `on thread.main` blocks (and their nested statements):
// lowering runs each block as its own function, whose `select` returns.
function placedBlockStatements(in arena: StatementArena): Array<boolean> {
  let pending = Array<usize>();
  for (const statement of arena.nodes) {
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => for (const node of tree.nodes) {
          if (node.kind != ExpressionKind.executorPlacementExpression) continue;
          for (const owned of node.statements) {
            pending.push(owned);
          }
        }
        none => {}
      }
      none => {}
    }
  }
  let placed = Array<boolean>();
  while (placed.length < arena.nodes.length) {
    placed.push(false);
  }
  let cursor: usize = 0;
  while (cursor < pending.length) {
    const statement = pending[cursor];
    cursor = cursor + 1;
    if (statement >= placed.length || placed[statement]) continue;
    placed[statement] = true;
    for (const child of arena.nodes[statement].children) {
      pending.push(child);
    }
  }
  return placed;
}

function validateGeneralFrameStorage(
  in path: String,
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in declaration: FunctionDeclaration,
  in typeParameters: Array<String>
): void throws ModuleResolveError {
  try validateYieldFrameStorage(path, moduleIndex, modules, graph, declaration, typeParameters);
  const placed = placedBlockStatements(declaration.body);
  let statementIndex: usize = 0;
  for (const statement of declaration.body.nodes) {
    const placedSelect = placed[statementIndex];
    statementIndex = statementIndex + 1;
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => try validateHoistedAwaitResults(path, moduleIndex, modules, graph, statement, tree, true,
          placedSelect);
        none => {}
      }
      none => {}
    }
    match (in statement.secondExpression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => try validateHoistedAwaitResults(path, moduleIndex, modules, graph, statement, tree, false,
          placedSelect);
        none => {}
      }
      none => {}
    }
  }
  const visiting = Array<String>();
  // An async generator's frame holds its steps, not the handle it returns.
  let resultTypes = Array<String>();
  if (nativeAsyncGeneratorBody(declaration)) {
    match (genericTypeShape(declaration.returnType.name)) {
      some(generic) => {
        for (const argument of generic.arguments) {
          resultTypes.push(copy argument);
        }
      }
      none => {}
    }
  } else resultTypes.push(copy declaration.returnType.name);
  for (const resultType of resultTypes) {
    if (resultType != "void" && !typeMentionsAnyParameter(resultType, typeParameters)
      && !nativeYieldFrameStorageSupported(modules, graph, moduleIndex, resultType, visiting)) {
      throw loweringBoundary(path, "Z0700", "native async frame result requires supported owned frame storage",
        declaration.line, declaration.column, 5);
    }
  }
}

// An async block closure runs as a frame of its own, and a frame stores one
// binding per name (lowering lifts only a block that fits). A worker block
// keeps its own tier. Lowering lifts no block written in generic code yet.
function refuseRepeatedAsyncBlockNames(in path: String, in body: StatementArena, generic: boolean): void throws ModuleResolveError {
  for (const statement of body.nodes) {
    try refuseRepeatedAsyncBlockNamesIn(path, body, statement.expression, generic);
    try refuseRepeatedAsyncBlockNamesIn(path, body, statement.secondExpression, generic);
  }
}

function refuseRepeatedAsyncBlockNamesIn(
  in path: String,
  in body: StatementArena,
  in syntax: Option<ExpressionSyntax>,
  generic: boolean
): void throws ModuleResolveError {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        let workers = Array<usize>();
        let index: usize = 0;
        while (index < tree.nodes.length) {
          const worker = threadSpawnBlockClosure(tree, index);
          if (worker < tree.nodes.length) workers.push(worker);
          index = index + 1;
        }
        let closure: usize = 0;
        while (closure < tree.nodes.length) {
          const node = view tree.nodes[closure];
          closure = closure + 1;
          if (node.kind != ExpressionKind.closureExpression || node.labels.length < 4
            || node.labels[2] != "block" || node.labels[3] != "async" || node.statements.length == 0) continue;
          let worker = false;
          for (const candidate of workers) { if (candidate == closure - 1) worker = true; }
          if (worker) continue;
          if (generic) throw loweringBoundary(path, "Z0700",
            "an async block closure in generic code is not executable in the native compiler yet",
            node.line, node.column, 5);
          let names = Array<String>();
          for (const child of node.children) {
            if (tree.nodes[child].kind == ExpressionKind.closureParameterExpression) names.push(copy tree.nodes[child].value);
          }
          const repeated = repeatedBlockLocalName(body, node.statements, inout names);
          if (repeated.byteLength > 0) throw loweringBoundary(path, "Z0700",
            `an async block closure is not executable in the native compiler yet; a frame stores one binding per name, and "${repeated}" is declared twice`,
            node.line, node.column, 5);
        }
      }
      none => {}
    }
    none => {}
  }
}

// An async closure that runs as a frame of its own is lifted only when the
// general frame holds its body, and never in generic code, so one it cannot
// hold is refused as a suspending function's body is. A worker block keeps
// its own tier.
function refuseUnframedAsyncClosures(
  in path: String, moduleIndex: usize, in graph: ModuleGraph, in program: Program, in body: StatementArena,
  generic: boolean
): void throws ModuleResolveError {
  for (const statement of body.nodes) {
    try refuseUnframedAsyncClosuresIn(path, moduleIndex, graph, program, body, statement.expression, generic);
    try refuseUnframedAsyncClosuresIn(path, moduleIndex, graph, program, body, statement.secondExpression, generic);
  }
}

function refuseUnframedAsyncClosuresIn(
  in path: String,
  moduleIndex: usize,
  in graph: ModuleGraph,
  in program: Program,
  in body: StatementArena,
  in syntax: Option<ExpressionSyntax>,
  generic: boolean
): void throws ModuleResolveError {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        let workers = Array<usize>();
        let index: usize = 0;
        while (index < tree.nodes.length) {
          const worker = threadSpawnBlockClosure(tree, index);
          if (worker < tree.nodes.length) workers.push(worker);
          index = index + 1;
        }
        let closure: usize = 0;
        while (closure < tree.nodes.length) {
          const node = view tree.nodes[closure];
          closure = closure + 1;
          if (node.kind != ExpressionKind.closureExpression) continue;
          for (const held of node.statements) {
            if (statementContainsYield(body, held)) throw loweringBoundary(path, "Z0700",
              "a closure that yields is not executable in the native compiler yet; write a generator function",
              node.line, node.column, 1);
          }
          if (!asyncClosureBodyRunsAsFrame(tree, closure - 1)) continue;
          try refuseStoredBorrowingClosures(path, moduleIndex, graph, body, node.statements);
          let worker = false;
          for (const candidate of workers) { if (candidate == closure - 1) worker = true; }
          if (worker) continue;
          if (generic) throw loweringBoundary(path, "Z0700",
            "a suspending async closure in generic code is not executable in the native compiler yet",
            node.line, node.column, 5);
          if (asyncClosureFrameHoldsBody(program, body, tree, closure - 1)) continue;
          throw loweringBoundary(path, "Z0700",
            "suspending async closure is not executable in the native compiler yet",
            node.line, node.column, 5);
        }
      }
      none => {}
    }
    none => {}
  }
}

// The first local the statements declare twice; a nested closure's
// statements are its own.
function repeatedBlockLocalName(
  in body: StatementArena,
  in statements: Array<usize>,
  inout names: Array<String>
): String {
  for (const index of statements) {
    const statement = view body.nodes[index];
    if (statement.kind == StatementKind.variableStatement) {
      for (const name of names) {
        if (name == statement.name) return copy name;
      }
      names.push(copy statement.name);
    }
    const inExpression = repeatedSyntaxLocalName(body, statement.expression, inout names);
    if (inExpression.byteLength > 0) return inExpression;
    const inSecond = repeatedSyntaxLocalName(body, statement.secondExpression, inout names);
    if (inSecond.byteLength > 0) return inSecond;
    const inChildren = repeatedBlockLocalName(body, statement.children, inout names);
    if (inChildren.byteLength > 0) return inChildren;
  }
  return "";
}

function repeatedSyntaxLocalName(
  in body: StatementArena,
  in syntax: Option<ExpressionSyntax>,
  inout names: Array<String>
): String {
  return match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => repeatedTreeLocalName(body, tree, tree.root, inout names);
      none => "";
    }
    none => "";
  };
}

function repeatedTreeLocalName(
  in body: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  inout names: Array<String>
): String {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.closureExpression) return "";
  const owned = repeatedBlockLocalName(body, node.statements, inout names);
  if (owned.byteLength > 0) return owned;
  for (const child of node.children) {
    const nested = repeatedTreeLocalName(body, tree, child, inout names);
    if (nested.byteLength > 0) return nested;
  }
  return "";
}

// Whether a main-affine function may take a first shape tier: lowering's
// candidates for one, without their storage conditions.
function mainAffineFirstTierShape(
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in declaration: FunctionDeclaration,
  in owner: String
): boolean {
  return functionUsesFirstTierTailAwait(declaration)
    || functionUsesFirstTierPrefixedTailAwait(declaration)
    || functionUsesFirstTierMatchedTailAwait(declaration)
    || (owner.byteLength == 0 && functionUsesFirstTierBranchedTailAwait(declaration))
    || functionUsesFirstTierLinearAwait(moduleIndex, modules, graph, declaration)
    || functionUsesFirstTierDoubleAwait(declaration);
}

// Whether a function suspends somewhere the main delay tier does not: it
// suspends only at `await delay(...)` and at a root `await x.close()` or
// `await x.cancel()`.
function suspendsOutsideMainDelays(in program: Program, in declaration: FunctionDeclaration): boolean {
  let delayNames = Array<String>();
  for (const imported of program.imports) {
    if (imported.header != "std/time") continue;
    for (const binding of imported.bindings) {
      if (binding.importedName == "delay") delayNames.push(copy binding.localName);
    }
  }
  const closureOwned = closureOwnedStatements(declaration.body);
  let index: usize = 0;
  while (index < declaration.body.nodes.length) {
    const statement = view declaration.body.nodes[index];
    index = index + 1;
    if (closureOwned[index - 1]) continue;
    const kind = statement.kind;
    if (kind == StatementKind.yieldStatement || kind == StatementKind.forAwaitStatement
      || kind == StatementKind.forTryAwaitStatement || kind == StatementKind.asyncScopeStatement) return true;
    let root = false;
    for (const candidate of declaration.body.roots) { if (candidate == index - 1) root = true; }
    const joins = root && kind == StatementKind.expressionStatement;
    if (syntaxSuspendsOutsideMainDelays(statement.expression, delayNames, joins)
      || syntaxSuspendsOutsideMainDelays(statement.secondExpression, delayNames, false)) return true;
  }
  return false;
}

function syntaxSuspendsOutsideMainDelays(
  in syntax: Option<ExpressionSyntax>,
  in delayNames: Array<String>,
  joins: boolean
): boolean {
  return match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => expressionSuspendsOutsideMainDelays(tree, tree.root, delayNames, joins);
      none => false;
    }
    none => false;
  };
}

function expressionSuspendsOutsideMainDelays(
  in tree: ExpressionTree,
  index: usize,
  in delayNames: Array<String>,
  joins: boolean
): boolean {
  const node = view tree.nodes[index];
  // A nested closure suspends in a frame of its own.
  if (node.kind == ExpressionKind.closureExpression) return false;
  if (node.kind == ExpressionKind.spawnExpression) return true;
  if (node.kind == ExpressionKind.awaitExpression) {
    if (node.children.length != 1) return true;
    const call = node.children[0];
    if (tree.nodes[call].kind != ExpressionKind.callExpression || tree.nodes[call].children.length == 0) return true;
    const callee = tree.nodes[call].children[0];
    if (tree.nodes[callee].kind == ExpressionKind.identifierExpression && tree.nodes[call].children.length == 2) {
      for (const name of delayNames) {
        if (name == tree.nodes[callee].value) return false;
      }
    }
    if (joins && tree.nodes[call].children.length == 1 && tree.nodes[callee].kind == ExpressionKind.memberExpression
      && (tree.nodes[callee].value == "close" || tree.nodes[callee].value == "cancel")) return false;
    return true;
  }
  for (const child of node.children) {
    if (expressionSuspendsOutsideMainDelays(tree, child, delayNames, false)) return true;
  }
  return false;
}

function generatorMethodBoundary(in path: String, in declaration: FunctionDeclaration): ModuleResolveError {
  return loweringBoundary(path, "Z0700",
    `generator method "${declaration.name}" is not executable in the native compiler yet; write a generator function that takes the value as a parameter`,
    declaration.line, declaration.column, 1);
}

function validateNativeFunction(
  in path: String,
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in declaration: FunctionDeclaration,
  in owner: String,
  in ownerTypeParameters: Array<String>
): void throws ModuleResolveError {
  if (owner.byteLength > 0 && !declaration.staticMethod && nativeAsyncGeneratorBody(declaration)) {
    throw generatorMethodBoundary(path, declaration);
  }
  // A method awaited through a trait value runs in its general frame, which
  // the vtable starts.
  let traitDispatched = false;
  if (owner.byteLength > 0 && declaration.asynchronous && moduleIndex < graph.modules.length) {
    const ownedName = `${owner}.${declaredMethodName(graph.modules[moduleIndex], owner, declaration)}`;
    for (const dispatched of graph.modules[moduleIndex].semanticEvidence.traitDispatchedMethods) {
      if (dispatched == ownedName) traitDispatched = true;
    }
  }
  const parsedModule = parsedModuleIndexForGraphModule(modules, graph, moduleIndex);
  // A channel operation is a leaf task only the general frame awaits.
  const awaitsChannel = parsedModule < modules.length
    && functionAwaitsChannelOperation(moduleIndex, modules[parsedModule].program, graph, declaration);
  // C++ frame storage and async generator streams exist only in the general
  // frame (mirrors lowering's routing).
  const cxxFrame = nativeAsyncSignatureHoldsCxx(graph, moduleIndex, declaration)
    || nativeAsyncGeneratorBody(declaration) || functionAwaitsStreamStep(declaration)
    || functionRunsMatchPrelude(declaration) || traitDispatched || functionSpawnsTask(declaration)
    || awaitsChannel;
  const firstTierSchedulerYield = !cxxFrame && functionHasFirstTierSchedulerYieldStorage(
    moduleIndex,
    modules,
    graph,
    declaration,
    owner
  );
  if (parsedModule < modules.length) {
    let usesChannels = false;
    for (const imported of modules[parsedModule].program.imports) {
      if (imported.header == "std/channel") usesChannels = true;
    }
    if (usesChannels) {
      for (const statement of declaration.body.nodes) {
        match (in statement.expression) {
          some(syntax) => try validateNativeChannelExpression(path, moduleIndex, modules[parsedModule].program, graph, syntax);
          none => {}
        }
        match (in statement.secondExpression) {
          some(syntax) => try validateNativeChannelExpression(path, moduleIndex, modules[parsedModule].program, graph, syntax);
          none => {}
        }
      }
    }
  }
  const yieldFrame = owner.byteLength == 0 && parsedModule < modules.length
    && !(declaration.name != "main" && firstTierSchedulerYield)
    && functionUsesYieldFrame(modules[parsedModule].program, declaration);
  // main with a direct timer await runs as a general frame on a root executor.
  const generalMain = !yieldFrame && owner.byteLength == 0 && declaration.name == "main"
    && parsedModule < modules.length
    && (functionContainsFrameDelay(modules[parsedModule].program, declaration)
      || functionContainsFrameSpawn(declaration) || functionAwaitsStreamStep(declaration)
      || functionContainsNamedScope(declaration) || awaitsChannel)
    && functionUsesGeneralFrame(modules[parsedModule].program, declaration);
  const frameTypeParameters = declaredTypeParameterNames(ownerTypeParameters, declaration.typeParameters);
  if (generalMain) try validateGeneralFrameStorage(path, moduleIndex, modules, graph, declaration, frameTypeParameters);
  if (owner.byteLength == 0 && declaration.name == "main" && parsedModule < modules.length
    && !generalMain && !yieldFrame) {
    // main has a synchronous host entry in the current native driver. Do not
    // misclassify an unsupported timer await as a join of an unnamed Task.
    for (const root of declaration.body.roots) {
      try validateMainTimerStatement(modules[parsedModule].program, declaration.body, root, path);
    }
  }
  if (yieldFrame) try validateYieldFrameStorage(path, moduleIndex, modules, graph, declaration, frameTypeParameters);
  const firstTierTailAwait = !cxxFrame && functionHasFirstTierTailAwaitStorage(
    moduleIndex,
    modules,
    graph,
    declaration,
    owner
  );
  // Every shape tier rejected this function: the general frame takes it.
  // A method's frame stores its receiver: a retained class, or a moved struct
  // (the resolver requires `move this` on async struct methods).
  const ownerAffinity = nativeOwnerExecutorAffinity(moduleIndex, modules, owner);
  if (traitDispatched && parsedModule < modules.length) {
    let rejection = "";
    if (ownerAffinity.byteLength > 0 || declaration.executorAffinity.byteLength > 0) {
      rejection = "it runs on a bound executor";
    } else rejection = generalFrameRejection(modules[parsedModule].program, declaration);
    if (rejection.byteLength > 0) {
      // The commonest avoidable cause gets named: two bindings with one name.
      const repeated = repeatedFrameLocalName(declaration.body, declaration.parameters);
      if (repeated.byteLength > 0) rejection = `it stores one binding per name, and "${repeated}" is declared twice`;
      throw loweringBoundary(path, "Z1000",
        `async method ${owner}.${declaration.name} is awaited through a trait value, so it must run in the native general async frame, which cannot take it yet: ${rejection}`,
        declaration.line, declaration.column, 1);
    }
  }
  // A method of a `@thread(main)` type takes it as a main-affine function does.
  const generalFrame = !yieldFrame && !firstTierSchedulerYield && !firstTierTailAwait
    && declaration.name != "main" && parsedModule < modules.length
    && (ownerAffinity.byteLength == 0
      ? traitDispatched || functionUsesGeneralFrame(modules[parsedModule].program, declaration)
      : ownerAffinity == "thread.main" && mainAffineUsesGeneralFrame(modules[parsedModule].program, declaration));
  if (generalFrame) try validateGeneralFrameStorage(path, moduleIndex, modules, graph, declaration, frameTypeParameters);
  if (awaitsChannel && !yieldFrame && !generalFrame && !generalMain) {
    let rejection = generalFrameRejection(modules[parsedModule].program, declaration);
    if (declaration.executorAffinity.byteLength > 0 && declaration.executorAffinity != "thread.main") {
      rejection = "it runs on a bound executor other than thread.main";
    }
    const repeated = repeatedFrameLocalName(declaration.body, declaration.parameters);
    if (repeated.byteLength > 0) rejection = `it stores one binding per name, and "${repeated}" is declared twice`;
    if (rejection.byteLength == 0) rejection = "its shape is not one the general frame takes yet";
    throw loweringBoundary(path, "Z0700",
      `${declaration.name} awaits a channel operation, so it must run in the native general async frame, which cannot take it yet: ${rejection}`,
      declaration.line, declaration.column, 1);
  }
  if (declaration.asynchronous && declaration.name != "main"
    && functionUsesFirstTierLinearAwait(moduleIndex, modules, graph, declaration)
    && parsedModule < modules.length) {
    // Root-local scope constructors have implicit unwind states. Nested or
    // embedded constructors still need lexical ownership tracking.
    for (const statement of declaration.body.nodes) {
      match (in statement.expression) {
        some(syntax) => match (in syntax.tree) {
          some(tree) => for (const node of tree.nodes) {
            if (node.kind != ExpressionKind.newExpression) continue;
            for (const imported of modules[parsedModule].program.imports) {
              if (imported.header != "std/async") continue;
              for (const binding of imported.bindings) {
                if (binding.importedName == "TaskScope" && binding.localName == node.value) {
                  let rootLocal = false;
                  for (const root of declaration.body.roots) {
                    if (declaration.body.nodes[root].kind == StatementKind.variableStatement
                      && declaration.body.nodes[root].nameOffset == statement.nameOffset
                      && node.offset == tree.nodes[tree.root].offset) rootLocal = true;
                  }
                  if (rootLocal) continue;
                  throw loweringBoundary(path, "Z0700",
                    "a nested TaskScope constructor requires lexical scope-unwind states; this native continuation tier supports direct root-local TaskScope constructors",
                    node.line, node.column, 3);
                }
              }
            }
          }
          none => {}
        }
        none => {}
      }
    }
  }
  if (declaration.asynchronous && declaration.name != "main"
    && !yieldFrame && !generalFrame && !firstTierSchedulerYield && !firstTierTailAwait) {
    let earlierTerminalAwait = false;
    for (const root of declaration.body.roots) {
      if (earlierTerminalAwait && statementIsFirstTierAwaitLocal(declaration.body, root)) {
        const statement = view declaration.body.nodes[root];
        throw loweringBoundary(path, "Z0700",
          "native async frame composition supports early terminal awaits followed by one awaited local; this combination requires a broader continuation frame",
          statement.line, statement.column, 5);
      }
      const kind = declaration.body.nodes[root].kind;
      if ((kind == StatementKind.ifStatement || kind == StatementKind.returnStatement)
        && statementFirstTierTailAwaitCount(declaration.body, root) > 0) {
        earlierTerminalAwait = true;
      }
    }
  }
  if (!yieldFrame && !generalFrame && !generalMain && !firstTierSchedulerYield && !firstTierTailAwait
    && parsedModule < modules.length) {
    let index: usize = 0;
    while (index < declaration.body.nodes.length) {
      if (isFrameSchedulerYield(modules[parsedModule].program, declaration.body, index)) {
        const statement = view declaration.body.nodes[index];
        throw loweringBoundary(path, "Z0700",
          "scheduler.yield() in this function requires unsupported native frame composition; use root owned locals and standalone direct child awaits in the current tier",
          statement.line, statement.column, 5);
      }
      index = index + 1;
    }
  }
  if (
    functionUsesFirstTierPlacedAsyncFunctionTailAwaitSyntax(declaration)
    && !functionUsesFirstTierPlacedAsyncFunctionTailAwait(
      moduleIndex,
      modules,
      graph,
      declaration
    )
  ) {
    throw loweringBoundary(
      path,
      "Z0700",
      "a placed async function tail requires a directly taskifiable callee in the current native compiler tier",
      declaration.line,
      declaration.column,
      5
    );
  }
  if (
    functionUsesFirstTierPlacedAsyncLinearAwaitSyntax(declaration)
    && !functionUsesFirstTierPlacedAsyncLinearAwait(
      moduleIndex,
      modules,
      graph,
      declaration
    )
  ) {
    throw loweringBoundary(
      path,
      "Z0700",
      "a placed async function local requires a directly taskifiable callee in the current native compiler tier",
      declaration.line,
      declaration.column,
      5
    );
  }
  if (
    functionUsesFirstTierDoubleAwait(declaration)
    && !functionUsesFirstTierDoubleAwaitWithTaskifiablePlacements(
      moduleIndex,
      modules,
      graph,
      declaration
    )
  ) {
    throw loweringBoundary(
      path,
      "Z0700",
      "a placed async function local in a two-await function requires a directly taskifiable callee in the current native compiler tier",
      declaration.line,
      declaration.column,
      5
    );
  }
  // A loop value keeps an async function out of every frame shape. Name the
  // loop, not the function, before the boundary below would.
  if (declaration.asynchronous) {
    let loopSite: usize = 0;
    while (loopSite < declaration.body.nodes.length) {
      try validateLoopValuePosition(path, declaration.body, loopSite, false, true, false);
      try validateLoopValuePosition(path, declaration.body, loopSite, true, true, false);
      if (declaration.body.nodes[loopSite].kind == StatementKind.forStatement) {
        const stepsIterator = try validateIteratorLoop(path, graph, moduleIndex, declaration.body, loopSite, true);
      }
      loopSite = loopSite + 1;
    }
  }
  if (
    declaration.asynchronous
    && declaration.name != "main"
    && declaration.executorAffinity != "thread.main"
    && nativeOwnerExecutorAffinity(moduleIndex, modules, owner)
      != "thread.main"
    && functionContainsSuspension(declaration)
    && !firstTierSchedulerYield
    && !firstTierTailAwait
    && !yieldFrame
    && !generalFrame
  ) {
    // The commonest avoidable cause gets named: two bindings with one name.
    const repeated = repeatedFrameLocalName(declaration.body, declaration.parameters);
    const reason = repeated.byteLength > 0
      ? `; a frame stores one binding per name, and "${repeated}" is declared twice`
      : "";
    throw loweringBoundary(
      path,
      "Z0700",
      `suspending async function "${declaration.name}" is not executable in the native compiler yet${reason}`,
      declaration.line,
      declaration.column,
      5
    );
  }
  // A main-affine function no frame or first tier takes runs on the main
  // delay tier (mirrors lowering's routing, generously). Generic code lowers
  // only when used, so it is left to lowering.
  if (
    declaration.asynchronous
    && declaration.name != "main"
    && ownerTypeParameters.length == 0
    && declaration.typeParameters.length == 0
    && parsedModule < modules.length
    && (declaration.executorAffinity == "thread.main" || ownerAffinity == "thread.main")
    && functionContainsSuspension(declaration)
    && !mainAffineUsesGeneralFrame(modules[parsedModule].program, declaration)
    && !mainAffineFirstTierShape(moduleIndex, modules, graph, declaration, owner)
    && suspendsOutsideMainDelays(modules[parsedModule].program, declaration)
  ) {
    const repeated = repeatedFrameLocalName(declaration.body, declaration.parameters);
    const reason = repeated.byteLength > 0
      ? `; a frame stores one binding per name, and "${repeated}" is declared twice`
      : "";
    throw loweringBoundary(
      path,
      "Z0700",
      `suspending async function "${declaration.name}" is not executable in the native compiler yet${reason}`,
      declaration.line,
      declaration.column,
      5
    );
  }
  const asynchronous = declaration.asynchronous;
  if (asynchronous && functionContainsSuspension(declaration)) {
    try refuseStoredBorrowingClosures(path, moduleIndex, graph, declaration.body, declaration.body.roots);
  }
  const allowNonTailPlacedAsyncCall =
    functionUsesFirstTierPlacedAsyncLinearAwait(
      moduleIndex,
      modules,
      graph,
      declaration
    ) || functionUsesFirstTierDoubleAwaitWithTaskifiablePlacements(
      moduleIndex,
      modules,
      graph,
      declaration
    );
  const typeParameters = declaredTypeParameterNames(ownerTypeParameters, declaration.typeParameters);
  // Generic code lowers only when used, so these refuse in plain code only.
  try refuseRepeatedAsyncBlockNames(path, declaration.body, typeParameters.length > 0);
  if (parsedModule < modules.length) {
    try refuseUnframedAsyncClosures(path, moduleIndex, graph, modules[parsedModule].program, declaration.body, typeParameters.length > 0);
  }
  if (!asynchronous) {
    let yields = false;
    for (const root of declaration.body.roots) {
      if (statementContainsYield(declaration.body, root)) yields = true;
    }
    if (yields) {
      if (owner.byteLength > 0) throw generatorMethodBoundary(path, declaration);
      try validateGeneratorFrameShape(path, declaration);
      try refuseStoredBorrowingClosures(path, moduleIndex, graph, declaration.body, declaration.body.roots);
      try validateWaitingArms(path, moduleIndex, graph, declaration.body);
      try validateFrameIfValueSelects(path, declaration.body);
    }
  }
  if (yieldFrame || generalFrame || generalMain) {
    try validateFrameIfValueSelects(path, declaration.body);
    try validateWaitingArms(path, moduleIndex, graph, declaration.body);
  } else if (!(owner.byteLength == 0 && declaration.name == "main")) {
    try validateLentSliceCalls(path, graph, moduleIndex, declaration.body);
  }
  try validateNativeBody(
    path,
    moduleIndex,
    modules,
    graph,
    declaration.body,
    asynchronous,
    allowNonTailPlacedAsyncCall,
    typeParameters,
    declaration.offset,
    declaration.parameters,
    yieldFrame || generalFrame || generalMain
  );
}

function validateNativeAggregate(
  in path: String,
  moduleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in aggregate: AggregateDeclaration
): void throws ModuleResolveError {
  const typeParameters = declaredTypeParameterNames(Array<String>(), aggregate.typeParameters);
  const nativeSubclass = match (in aggregate.nativeBase) { some(_) => true; none => false; };
  for (const initializer of aggregate.constructors) {
    if (aggregate.kind != DeclarationKind.classDeclaration) {
      throw loweringBoundary(
        path,
        "Z1000",
        `constructor for struct "${aggregate.name}" is not executable in the native compiler yet`,
        initializer.line,
        initializer.column,
        11
      );
    }
    // A native subclass is built by its Objective-C initializer, which
    // has no failure path yet.
    match (in initializer.errorType) {
      some(_) => {
        if (nativeSubclass) {
          throw loweringBoundary(
            path,
            "Z1000",
            `throwing constructor for class "${aggregate.name}" is not executable in the native compiler yet`,
            initializer.line,
            initializer.column,
            11
          );
        }
      }
      none => {}
    }
    // A closure's `return` leaves the closure, not the constructor.
    const closureOwned = closureOwnedStatements(initializer.body);
    let statementIndex: usize = 0;
    for (const statement of initializer.body.nodes) {
      // Native subclass validation walks lexical scopes and rejects returns
      // from the initializer itself, while allowing nested closure returns.
      if (nativeSubclass) break;
      const owned = closureOwned[statementIndex];
      statementIndex = statementIndex + 1;
      if (owned || statement.kind != StatementKind.returnStatement) continue;
      throw loweringBoundary(
        path,
        "Z1000",
        `explicit return from constructor for class "${aggregate.name}" is not executable in the first native constructor tier`,
        statement.line,
        statement.column,
        6
      );
    }
    try validateNativeBody(
      path,
      moduleIndex,
      modules,
      graph,
      initializer.body,
      false,
      false,
      typeParameters,
      initializer.offset,
      initializer.parameters,
      false
    );
  }
  for (const field of aggregate.fields) {
    try validateNativeBody(
      path,
      moduleIndex,
      modules,
      graph,
      field.defaultStatements,
      false,
      false,
      typeParameters,
      0,
      Array<Parameter>(),
      false
    );
  }
  const parsedModule = parsedModuleIndexForGraphModule(modules, graph, moduleIndex);
  // Workers of a generic type's constructors and deinit are not lifted either.
  if (parsedModule < modules.length && typeParameters.length > 0) {
    const threadNames = mainPlacementThreadNames(modules[parsedModule].program);
    for (const initializer of aggregate.constructors) {
      try requireWorkerHopsLowered(path, graph, moduleIndex, initializer.body, threadNames, true, false);
    }
    match (in aggregate.deinitializer) {
      some(deinitializer) => try requireWorkerHopsLowered(path, graph, moduleIndex, deinitializer.body, threadNames,
        true, false);
      none => {}
    }
  }
  for (const method of aggregate.methods) {
    if (parsedModule < modules.length) {
      // A method runs on thread.main by its own `@thread(main)`, or by its
      // type's unless `@thread(any)` opts it out.
      const mainAffine = method.executorAffinity == "thread.main"
        || (aggregate.executorAffinity == "thread.main" && method.threadContract != "thread.any");
      try validateNormalizedNativeFunction(path, moduleIndex, modules, graph, modules[parsedModule].program, method,
        aggregate.name, typeParameters, mainAffine);
      continue;
    }
    try validateNativeFunction(
      path,
      moduleIndex,
      modules,
      graph,
      method,
      aggregate.name,
      typeParameters
    );
  }
  match (in aggregate.deinitializer) {
    some(deinitializer) => try validateNativeBody(
      path,
      moduleIndex,
      modules,
      graph,
      deinitializer.body,
      false,
      false,
      typeParameters,
      deinitializer.offset,
      Array<Parameter>(),
      false
    );
    none => {}
  }
}

export function validateNativeLowerability(
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph
): void throws ModuleResolveError {
  let graphModuleIndex: usize = 0;
  while (graphModuleIndex < graph.modules.length) {
    const parsedModuleIndex = parsedModuleIndexForGraphModule(
      modules,
      graph,
      graphModuleIndex
    );
    if (parsedModuleIndex >= modules.length) {
      graphModuleIndex = graphModuleIndex + 1;
      continue;
    }
    const module = view modules[parsedModuleIndex];
    const cxxValues = moduleUsesCxxValues(graph, graphModuleIndex);
    for (const binding of graph.modules[graphModuleIndex]
      .semanticEvidence.bindingResolutions) {
      const bindingLength = binding.name.byteLength;
      const bindingLine = binding.line;
      const bindingColumn = binding.column;
      if (cxxValues) try validateNativeCxxValueTypeName(
        module.path, graph, graphModuleIndex, binding.typeName,
        bindingLine, bindingColumn, bindingLength
      );
    }
    for (const expression of graph.modules[graphModuleIndex]
      .semanticEvidence.expressionResolutions) {
      const expressionLine = expression.line;
      const expressionColumn = expression.column;
      if (cxxValues) try validateNativeCxxValueTypeName(
        module.path, graph, graphModuleIndex, expression.typeName,
        expressionLine, expressionColumn, 1
      );
    }
    for (const aggregate of module.program.aggregates) {
      try validateNativeAggregate(
        module.path,
        graphModuleIndex,
        modules,
        graph,
        aggregate
      );
    }
    for (const declaration of module.program.constants) {
      try validateNativeExpression(
        module.path,
        graphModuleIndex,
        modules,
        graph,
        declaration.initializer,
        false,
        false,
        Array<String>()
      );
    }
    for (const declaration of module.program.functions) {
      try validateNormalizedNativeFunction(module.path, graphModuleIndex, modules, graph, module.program,
        declaration, "", Array<String>(), declaration.name == "main" || declaration.executorAffinity == "thread.main");
    }
    graphModuleIndex = graphModuleIndex + 1;
  }
}

// A function or method as lowering normalizes it. On the main executor
// (`main`, or a function or method on thread.main) its `on thread.main`
// placements are the placed operations themselves. Elsewhere an async one's
// placed work hops to the main executor. Either way so does the placed work
// of each worker it lifts.
function validateNormalizedNativeFunction(
  in path: String,
  graphModuleIndex: usize,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in program: Program,
  in declaration: FunctionDeclaration,
  in owner: String,
  in ownerTypeParameters: Array<String>,
  mainAffine: boolean
): void throws ModuleResolveError {
  if (checkInterrupted()) throw loweringBoundary(path, "", "interrupted", 1, 1, 1);
  const threadNames = mainPlacementThreadNames(program);
  const nestedTask = nestedClosureMainTask(declaration.body, threadNames);
  if (nestedTask < declaration.body.nodes.length) {
    throw loweringBoundary(path, "Z0700",
      "`task` on a `@thread(main)` call inside a closure nested in a worker is not executable in the native compiler yet; write it directly in the thread.spawn closure",
      declaration.body.nodes[nestedTask].line, declaration.body.nodes[nestedTask].column, 4);
  }
  const generic = ownerTypeParameters.length > 0 || declaration.typeParameters.length > 0;
  try requireWorkerHopsLowered(path, graph, graphModuleIndex, declaration.body, threadNames, generic, mainAffine);
  // A generic type's methods and generic methods hop, but lowering does not
  // lift their workers.
  const lifts = owner.byteLength == 0 || !generic;
  if (mainAffine && lifts && graphModuleIndex < graph.modules.length) {
    let asyncCallOffsets = Array<usize>();
    for (const resolution of graph.modules[graphModuleIndex].semanticEvidence.callResolutions) {
      if (resolution.asynchronous) asyncCallOffsets.push(resolution.offset);
    }
    let normalized = copy declaration;
    normalizeMainPlacements(inout normalized.body, threadNames, asyncCallOffsets);
    const keptWorkers = scopeCapturingClosures(graph, graphModuleIndex, declaration);
    normalizeWorkerHops(inout normalized.body, threadNames, keptWorkers);
    normalizeMainHops(inout normalized.body, threadNames);
    if (!structHopCapturesReceiver(graph, graphModuleIndex, program, owner, normalized.body)) {
      try validateNativeFunction(path, graphModuleIndex, modules, graph, normalized, owner, ownerTypeParameters);
      return;
    }
  } else if (declaration.asynchronous && declaration.executorAffinity.byteLength == 0) {
    let hopped = copy declaration;
    const keptWorkers = scopeCapturingClosures(graph, graphModuleIndex, declaration);
    const workersHop = lifts && normalizeWorkerHops(inout hopped.body, threadNames, keptWorkers);
    const mainHops = normalizeMainHops(inout hopped.body, threadNames);
    if ((mainHops || workersHop) && !structHopCapturesReceiver(graph, graphModuleIndex, program, owner, hopped.body)) {
      try validateNativeFunction(path, graphModuleIndex, modules, graph, hopped, owner, ownerTypeParameters);
      return;
    }
  }
  try validateNativeFunction(path, graphModuleIndex, modules, graph, declaration, owner, ownerTypeParameters);
}

// A worker of generic code, or one that captures `this`, is not lifted into a
// frame. Its hops run through the task that started it, which can make them
// only on thread.main, and only for a call it awaits of a function.
function requireWorkerHopsLowered(
  in path: String,
  in graph: ModuleGraph,
  graphModuleIndex: usize,
  in body: StatementArena,
  in threadNames: Array<String>,
  generic: boolean,
  mainAffine: boolean
): void throws ModuleResolveError {
  if (graphModuleIndex >= graph.modules.length) return;
  const evidence = view graph.modules[graphModuleIndex].semanticEvidence;
  const hops = workerHops(body, threadNames);
  for (const hop of hops) {
    let capturesReceiver = false;
    for (const entry of evidence.closureCaptures) {
      if (entry.offset != hop.closureOffset) continue;
      for (const name of entry.names) {
        if (name == "this") capturesReceiver = true;
      }
    }
    if (!generic && !capturesReceiver) continue;
    const found = evidence.callResolutionIndices.get(hop.callOffset);
    // A field read has no resolution.
    const resolution: usize = match (in found) {
      some(index) => index;
      none => evidence.callResolutions.length;
    };
    const callsFunction = resolution < evidence.callResolutions.length
      && evidence.callResolutions[resolution].kind != "method"
      && !(generic && evidence.callResolutions[resolution].kind == "staticMethod");
    if (mainAffine && !hop.spawned && callsFunction) continue;
    const line = hop.line;
    const column = hop.column;
    const keywordLength: usize = hop.spawned ? 4 : 5;
    const message = generic
      ? "a thread.spawn closure in a generic function or type cannot reach thread.main in the native compiler yet; spawn the worker from a function that is not generic"
      : "a thread.spawn closure that captures `this` cannot reach thread.main in the native compiler yet; spawn the worker from a function that takes the value as a parameter";
    throw loweringBoundary(path, "Z0700", message, line, column, keywordLength);
  }
}

// Whether a hop of a struct's method captures `this`, which lowering cannot
// hand to thread.main yet. A class shares its receiver with the hop.
function structHopCapturesReceiver(
  in graph: ModuleGraph,
  graphModuleIndex: usize,
  in program: Program,
  in owner: String,
  in body: StatementArena
): boolean {
  if (graphModuleIndex >= graph.modules.length) return false;
  for (const aggregate of program.aggregates) {
    if (aggregate.name == owner && aggregate.kind == DeclarationKind.classDeclaration) return false;
  }
  return hopCapturesReceiver(body, graph.modules[graphModuleIndex].semanticEvidence.closureCaptures);
}
