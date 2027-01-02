// Shared admission rule for the first general, executor-local yield frame.
// This is an implementation boundary, not a second set of ownership rules.
import {
  DeinitDeclaration, ExpressionKind, ExpressionNode, ExpressionTree, FunctionDeclaration, ObjectBinding,
  ParameterMode, Program,
  ExpressionSyntax, Statement, StatementArena, StatementKind, TypeReference,
} from "./parser.zs";
import { ParsedModule } from "./module-symbols.zs";
import { ModuleClosureCaptures } from "./semantic-model.zs";

// Statements of closure bodies and hopped placement blocks: they run in their
// own invocation (a worker thread, a callback, the main executor), not in the
// enclosing function's frame.
export function closureOwnedStatements(in arena: StatementArena): Array<boolean> {
  let pending = Array<usize>();
  for (const statement of arena.nodes) {
    collectInvokedStatements(statement.expression, inout pending);
    collectInvokedStatements(statement.secondExpression, inout pending);
  }
  let owned = Array<boolean>();
  while (owned.length < arena.nodes.length) {
    owned.push(false);
  }
  let cursor: usize = 0;
  while (cursor < pending.length) {
    const statement = pending[cursor];
    cursor = cursor + 1;
    if (statement >= owned.length || owned[statement]) continue;
    owned[statement] = true;
    for (const child of arena.nodes[statement].children) {
      pending.push(child);
    }
    collectOptionalHeldStatements(arena.nodes[statement].expression, inout pending);
    collectOptionalHeldStatements(arena.nodes[statement].secondExpression, inout pending);
  }
  return owned;
}

function collectInvokedStatements(in value: Option<ExpressionSyntax>, inout pending: Array<usize>): void {
  match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => for (const node of tree.nodes) {
        if (node.kind != ExpressionKind.closureExpression && !isMainHopNode(node)) continue;
        for (const owned of node.statements) {
          pending.push(owned);
        }
      }
      none => {}
    }
    none => {}
  }
}

// Statements of the `thread.spawn` worker bodies an arena starts, and of
// everything nested in them: they run on the worker's own thread.
export function spawnedWorkerStatements(in arena: StatementArena, in threadNames: Array<String>): Array<boolean> {
  let pending = Array<usize>();
  for (const statement of arena.nodes) {
    collectSpawnedStatements(statement.expression, threadNames, inout pending);
    collectSpawnedStatements(statement.secondExpression, threadNames, inout pending);
  }
  let owned = Array<boolean>();
  while (owned.length < arena.nodes.length) {
    owned.push(false);
  }
  let cursor: usize = 0;
  while (cursor < pending.length) {
    const statement = pending[cursor];
    cursor = cursor + 1;
    if (statement >= owned.length || owned[statement]) continue;
    owned[statement] = true;
    for (const child of arena.nodes[statement].children) {
      pending.push(child);
    }
    collectOptionalHeldStatements(arena.nodes[statement].expression, inout pending);
    collectOptionalHeldStatements(arena.nodes[statement].secondExpression, inout pending);
  }
  return owned;
}

// Where the closures given to `thread.spawn` in an arena are written.
export function spawnedClosureOffsets(in arena: StatementArena, in threadNames: Array<String>): Array<usize> {
  let offsets = Array<usize>();
  for (const statement of arena.nodes) {
    collectSpawnedClosures(statement.expression, threadNames, inout offsets);
    collectSpawnedClosures(statement.secondExpression, threadNames, inout offsets);
  }
  return offsets;
}

function collectSpawnedClosures(
  in value: Option<ExpressionSyntax>, in threadNames: Array<String>, inout offsets: Array<usize>
): void {
  match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        let index: usize = 0;
        while (index < tree.nodes.length) {
          if (isThreadSpawnCall(tree, index, threadNames) && tree.nodes[index].children.length == 2) {
            offsets.push(tree.nodes[tree.nodes[index].children[1]].offset);
          }
          index = index + 1;
        }
      }
      none => {}
    }
    none => {}
  }
}

function collectSpawnedStatements(
  in value: Option<ExpressionSyntax>, in threadNames: Array<String>, inout pending: Array<usize>
): void {
  match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        let index: usize = 0;
        while (index < tree.nodes.length) {
          if (isThreadSpawnCall(tree, index, threadNames) && tree.nodes[index].children.length == 2) {
            for (const owned of tree.nodes[tree.nodes[index].children[1]].statements) {
              pending.push(owned);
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

// A closure's body and a block placed on an executor have frames of their own.
export function runsElsewhere(kind: ExpressionKind): boolean {
  return kind == ExpressionKind.closureExpression || kind == ExpressionKind.executorPlacementExpression
    || kind == ExpressionKind.executorOnExpression;
}

// Which statements a frame runs: the function's own when `framed`, and those of
// an async closure when that closure has a frame. The closures at `unlifted`
// have none.
export function framedStatements(
  in program: Program, in arena: StatementArena, framed: boolean, in unlifted: Array<usize>
): Array<boolean> {
  let runs = Array<boolean>();
  while (runs.length < arena.nodes.length) { runs.push(framed); }
  for (const statement of arena.nodes) {
    markClosureStatements(program, arena, statement.expression, unlifted, inout runs);
    markClosureStatements(program, arena, statement.secondExpression, unlifted, inout runs);
  }
  return runs;
}

function markClosureStatements(
  in program: Program, in arena: StatementArena, in value: Option<ExpressionSyntax>, in unlifted: Array<usize>,
  inout runs: Array<boolean>
): void {
  match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        let index: usize = 0;
        while (index < tree.nodes.length) {
          const closure = index;
          index = index + 1;
          if (tree.nodes[closure].kind != ExpressionKind.closureExpression) continue;
          let framed = asyncClosureBodyRunsAsFrame(tree, closure)
            && asyncClosureFrameHoldsBody(program, arena, tree, closure);
          for (const offset of unlifted) { if (offset == tree.nodes[closure].offset) framed = false; }
          let pending = copy tree.nodes[closure].statements;
          let cursor: usize = 0;
          while (cursor < pending.length) {
            const statement = pending[cursor];
            cursor = cursor + 1;
            runs[statement] = framed;
            for (const child of arena.nodes[statement].children) { pending.push(child); }
            collectOptionalHeldStatements(arena.nodes[statement].expression, inout pending);
            collectOptionalHeldStatements(arena.nodes[statement].secondExpression, inout pending);
          }
        }
      }
      none => {}
    }
    none => {}
  }
}

// `attempt async scope { ... }`: the scope an `attempt` node wraps, which
// runs as the scope does and leaves a Result. Otherwise the node count.
export function attemptedScope(in tree: ExpressionTree, index: usize): usize {
  if (tree.nodes[index].kind == ExpressionKind.attemptExpression && tree.nodes[index].children.length == 1
    && tree.nodes[tree.nodes[index].children[0]].kind == ExpressionKind.asyncScopeExpression) {
    return tree.nodes[index].children[0];
  }
  return tree.nodes.length;
}

// `const x = async scope [name] { ... select value; }`: whether this
// statement's whole initializer is a value-producing scope.
export function statementInitializesFromScope(in arena: StatementArena, index: usize): boolean {
  if (arena.nodes[index].kind != StatementKind.variableStatement) return false;
  return match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => tree.nodes[tree.root].kind == ExpressionKind.asyncScopeExpression
        || attemptedScope(tree, tree.root) < tree.nodes.length;
      none => false;
    }
    none => false;
  };
}

// Collects the value-producing scopes under `index` that their statement
// runs ahead of itself, in evaluation order. A scope in a lazy or selected
// branch, under a `try` or `attempt` that doesn't await, or a placement, or as
// a closure's expression body cannot be run ahead: the result is then false
// and that scope is the last one collected.
function collectHoistedScopes(in tree: ExpressionTree, index: usize, hoistable: boolean, inout found: Array<usize>): boolean {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.asyncScopeExpression) {
    found.push(index);
    return hoistable;
  }
  // An attempted scope is its scope, whose temporary holds the Result.
  const attempted = attemptedScope(tree, index);
  if (attempted < tree.nodes.length) {
    found.push(attempted);
    return hoistable;
  }
  // Only one branch of a conditional runs, so a scope in a branch cannot run
  // ahead by itself. The conditional does, as one unit: its condition, then
  // the taken branch with that branch's scopes. It is collected as itself.
  if (hoistable && node.kind == ExpressionKind.conditionalExpression && node.children.length == 3) {
    if (!collectHoistedScopes(tree, node.children[0], true, inout found)) return false;
    let branchUnits = Array<usize>();
    const branchesRun = collectHoistedScopes(tree, node.children[1], true, inout branchUnits)
      && collectHoistedScopes(tree, node.children[2], true, inout branchUnits);
    if (!branchesRun) {
      found.push(branchUnits[branchUnits.length - 1]);
      return false;
    }
    if (branchUnits.length > 0) found.push(index);
    return true;
  }
  // `&&` and `||` run their right operand only sometimes: the same unit,
  // with the left operand as its condition.
  if (hoistable && node.kind == ExpressionKind.binaryExpression && (node.value == "&&" || node.value == "||")
    && node.children.length == 2) {
    if (!collectHoistedScopes(tree, node.children[0], true, inout found)) return false;
    let rightUnits = Array<usize>();
    if (!collectHoistedScopes(tree, node.children[1], true, inout rightUnits)) {
      found.push(rightUnits[rightUnits.length - 1]);
      return false;
    }
    if (rightUnits.length > 0) found.push(index);
    return true;
  }
  // What a `match` looks at runs before any of its arms.
  if (node.kind == ExpressionKind.matchExpression && node.children.length > 0
    && !collectHoistedScopes(tree, node.children[0], hoistable, inout found)) return false;
  const blocks = node.kind == ExpressionKind.closureExpression
    || node.kind == ExpressionKind.ifExpression || node.kind == ExpressionKind.matchExpression
    || node.kind == ExpressionKind.conditionalExpression
    || node.kind == ExpressionKind.unsafeExpression || node.kind == ExpressionKind.valueBlockExpression
    || node.kind == ExpressionKind.whileExpression || node.kind == ExpressionKind.forExpression
    || (node.kind == ExpressionKind.binaryExpression && (node.value == "&&" || node.value == "||"))
    || ((node.kind == ExpressionKind.tryExpression || node.kind == ExpressionKind.attemptExpression)
      && (node.children.length != 1 || tree.nodes[node.children[0]].kind != ExpressionKind.awaitExpression))
    || node.kind == ExpressionKind.executorPlacementExpression
    || node.kind == ExpressionKind.executorOnExpression;
  let position: usize = 0;
  for (const child of node.children) {
    position = position + 1;
    if (position == 1 && node.kind == ExpressionKind.matchExpression) continue;
    if (!collectHoistedScopes(tree, child, hoistable && !blocks, inout found)) return false;
  }
  return true;
}

// The same, for one expression that its statement may run ahead of itself:
// a conditional's branch.
export function expressionHoistedScopes(in tree: ExpressionTree, index: usize, inout found: Array<usize>): boolean {
  return collectHoistedScopes(tree, index, true, inout found);
}

// Every scope under a collected unit: the scope itself, or the scopes in a
// conditional's branches.
function appendUnitScopeStatements(in tree: ExpressionTree, index: usize, inout owned: Array<usize>): void {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.closureExpression) return;
  if (node.kind == ExpressionKind.asyncScopeExpression) {
    for (const statement of node.statements) {
      owned.push(statement);
    }
    return;
  }
  for (const child of node.children) {
    appendUnitScopeStatements(tree, child, inout owned);
  }
}

// What a statement runs ahead of itself, from one of its expressions, as
// tree nodes in evaluation order: value-producing scopes, and conditionals
// with scopes in their branches. False when a scope sits where this
// statement cannot run it first (it is then the last one collected): a loop
// condition re-runs, and a positional pattern has no place for it yet.
export function statementHoistedScopes(
  in arena: StatementArena, index: usize, second: boolean, inout found: Array<usize>
): boolean {
  const kind = arena.nodes[index].kind;
  const plain = arena.nodes[index].objectBindings.length == 0 && arena.nodes[index].arrayBindings.length == 0;
  // An object pattern takes the scope's value through its hidden owner.
  const objectPattern = kind == StatementKind.destructureStatement && arena.nodes[index].arrayBindings.length == 0;
  const hoistable = (kind == StatementKind.variableStatement && plain) || objectPattern
    || kind == StatementKind.returnStatement
    || kind == StatementKind.selectStatement || kind == StatementKind.throwStatement
    || kind == StatementKind.expressionStatement || kind == StatementKind.assignmentStatement
    || kind == StatementKind.ifStatement || kind == StatementKind.matchStatement;
  if (second) {
    return match (in arena.nodes[index].secondExpression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => collectHoistedScopes(tree, tree.root, hoistable, inout found);
        none => true;
      }
      none => true;
    };
  }
  return match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => collectHoistedScopes(tree, tree.root, hoistable, inout found);
      none => true;
    }
    none => true;
  };
}

// The statements of a statement's value-producing scopes, which run in the
// enclosing function's frame.
export function valueScopeStatements(in arena: StatementArena, index: usize): Array<usize> {
  let owned = Array<usize>();
  let first = Array<usize>();
  if (statementHoistedScopes(arena, index, false, inout first)) {
    match (in arena.nodes[index].expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => for (const site of first) {
          appendUnitScopeStatements(tree, site, inout owned);
        }
        none => {}
      }
      none => {}
    }
  }
  let second = Array<usize>();
  if (statementHoistedScopes(arena, index, true, inout second)) {
    match (in arena.nodes[index].secondExpression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => for (const site of second) {
          appendUnitScopeStatements(tree, site, inout owned);
        }
        none => {}
      }
      none => {}
    }
  }
  return owned;
}

// Whether the statement runs a value-producing scope, as its whole
// initializer or ahead of itself.
export function statementRunsValueScope(in arena: StatementArena, index: usize): boolean {
  let first = Array<usize>();
  let second = Array<usize>();
  const firstOk = statementHoistedScopes(arena, index, false, inout first);
  const secondOk = statementHoistedScopes(arena, index, true, inout second);
  return firstOk && secondOk && first.length + second.length > 0;
}

// Local names of `thread` imported from std/thread.
export function mainPlacementThreadNames(in program: Program): Array<String> {
  let names = Array<String>();
  for (const imported of program.imports) {
    if (imported.header != "std/thread") continue;
    for (const binding of imported.bindings) {
      if (binding.importedName == "thread") names.push(copy binding.localName);
    }
  }
  return names;
}

// The call of `await|task on thread.main call(...)`, or the tree length.
function mainPlacementCall(in tree: ExpressionTree, index: usize, in threadNames: Array<String>): usize {
  const node = view tree.nodes[index];
  if (node.kind != ExpressionKind.executorPlacementExpression || node.labels.length < 3
    || node.labels[2] != "call" || node.children.length != 3) return tree.nodes.length;
  const executor = node.children[1];
  if (tree.nodes[executor].kind != ExpressionKind.memberExpression || tree.nodes[executor].value != "main"
    || tree.nodes[executor].children.length != 1) return tree.nodes.length;
  const namespace = tree.nodes[executor].children[0];
  if (tree.nodes[namespace].kind != ExpressionKind.identifierExpression) return tree.nodes.length;
  let threadBinding = false;
  for (const name of threadNames) {
    if (name == tree.nodes[namespace].value) threadBinding = true;
  }
  if (!threadBinding) return tree.nodes.length;
  const call = node.children[2];
  if (tree.nodes[call].kind != ExpressionKind.callExpression && !isPlacedFieldRead(tree, call)) return tree.nodes.length;
  return call;
}

// The field read an awaited hop such as `await copy window.title` places on
// thread.main where a placed call has its call.
export function isPlacedFieldRead(in tree: ExpressionTree, index: usize): boolean {
  const kind = tree.nodes[index].kind;
  return kind == ExpressionKind.memberExpression
    || (kind == ExpressionKind.unaryExpression && tree.nodes[index].value == "copy");
}

// `await on thread.main using (...) { ... }`: a synchronous placed block.
function mainPlacementBlock(in tree: ExpressionTree, index: usize, in threadNames: Array<String>): boolean {
  return mainPlacementBlockOf(tree, index, threadNames, "await");
}

// `await|task on thread.main { ... }` with the given mode.
function mainPlacementBlockOf(
  in tree: ExpressionTree, index: usize, in threadNames: Array<String>, in mode: String
): boolean {
  const node = view tree.nodes[index];
  if (node.kind != ExpressionKind.executorPlacementExpression || node.value != mode
    || node.labels.length < 3 || node.labels[2] != "" || node.children.length < 2) return false;
  const executor = node.children[1];
  if (tree.nodes[executor].kind != ExpressionKind.memberExpression || tree.nodes[executor].value != "main"
    || tree.nodes[executor].children.length != 1) return false;
  const namespace = tree.nodes[executor].children[0];
  if (tree.nodes[namespace].kind != ExpressionKind.identifierExpression) return false;
  for (const name of threadNames) {
    if (name == tree.nodes[namespace].value) return true;
  }
  return false;
}

// A tree with its main placements replaced by the placed operations; none
// when it has none. Nodes inside closures keep their placements. A placed
// block becomes `inline` (it runs where it is); its statements are reported.
function normalizedPlacementTree(
  in tree: ExpressionTree, in threadNames: Array<String>, in asyncCallOffsets: Array<usize>,
  inout inlineStatements: Array<usize>
): Option<ExpressionTree> {
  let reachable = Array<usize>();
  reachable.push(tree.root);
  let cursor: usize = 0;
  while (cursor < reachable.length) {
    const index = reachable[cursor];
    cursor = cursor + 1;
    if (tree.nodes[index].kind == ExpressionKind.closureExpression) continue;
    for (const child of tree.nodes[index].children) {
      reachable.push(child);
    }
  }
  let updated = copy tree;
  let changed = false;
  for (const index of reachable) {
    if (mainPlacementBlock(tree, index, threadNames)) {
      updated.nodes[index].value = "inline";
      for (const statement of tree.nodes[index].statements) {
        inlineStatements.push(statement);
      }
      changed = true;
      continue;
    }
    const call = mainPlacementCall(tree, index, threadNames);
    if (call >= tree.nodes.length) continue;
    let asyncCall = false;
    for (const offset of asyncCallOffsets) {
      if (offset == tree.nodes[call].offset) asyncCall = true;
    }
    if (asyncCall) {
      // `await f()` / `task f()`, keeping the placement's position and type.
      updated.nodes[index].kind = tree.nodes[index].value == "spawn"
        ? ExpressionKind.spawnExpression
        : ExpressionKind.awaitExpression;
      updated.nodes[index].value = "";
      updated.nodes[index].children = Array<usize>(call);
      updated.nodes[index].labels = Array<String>();
      updated.nodes[index].statements = Array<usize>();
      updated.nodes[index].typeReferences = Array<TypeReference>();
      changed = true;
    } else if (tree.nodes[index].value == "await") {
      // A synchronous function placed where it already runs is a plain call.
      updated.nodes[index] = copy tree.nodes[call];
      changed = true;
    }
  }
  if (!changed) return Option<ExpressionTree>.none;
  return Option.some(updated);
}

function collectForeignStatements(in tree: ExpressionTree, inout pending: Array<usize>): void {
  for (const node of tree.nodes) {
    // Closure bodies may run on another thread; a placed block is 3b's tier.
    if (node.kind == ExpressionKind.closureExpression || node.kind == ExpressionKind.executorPlacementExpression) {
      for (const statement of node.statements) {
        pending.push(statement);
      }
    }
  }
}

// `await on thread.main { ... }` or `await on thread.main f(...)` outside
// `main`: the operand of an `await` that runs the block or call on the main
// executor (a lifted function hopped there).
export function isMainHopNode(in node: ExpressionNode): boolean {
  return node.kind == ExpressionKind.executorPlacementExpression && node.value == "hop";
}

// Whether a hop among the function's own statements captures `this`.
export function hopCapturesReceiver(in body: StatementArena, in captures: Array<ModuleClosureCaptures>): boolean {
  let receivers = Array<usize>();
  for (const entry of captures) {
    for (const name of entry.names) {
      if (name == "this") receivers.push(entry.offset);
    }
  }
  if (receivers.length == 0) return false;
  const owned = closureOwnedStatements(body);
  let index: usize = 0;
  while (index < body.nodes.length) {
    if (!owned[index] && (syntaxHopIsAt(body.nodes[index].expression, receivers)
      || syntaxHopIsAt(body.nodes[index].secondExpression, receivers))) return true;
    index = index + 1;
  }
  return false;
}

function syntaxHopIsAt(in value: Option<ExpressionSyntax>, in offsets: Array<usize>): boolean {
  return match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        let found = false;
        for (const node of tree.nodes) {
          if (!isMainHopNode(node)) continue;
          for (const offset of offsets) {
            if (offset == node.offset) found = true;
          }
        }
        select found;
      }
      none => false;
    }
    none => false;
  };
}

// Rewrites each placed block `await on thread.main { ... }` and placed call
// `await on thread.main f(...)` into `await <hop>`, and the `task` forms into
// `task <hop>`: the hop node keeps the placement's offset, labels, children,
// and statements, so its checked type, captures, and body (or call) stay
// attached. Code
// outside `main` may run on any executor; the hop is correct on each (on the
// main executor it awaits the block's frame directly). Closure bodies keep
// their placements: they are lowered as their own functions.
export function normalizeMainHops(inout body: StatementArena, in threadNames: Array<String>): boolean {
  if (threadNames.length == 0) return false;
  const owned = closureOwnedStatements(body);
  let changed = false;
  let index: usize = 0;
  while (index < body.nodes.length) {
    if (owned[index]) {
      index = index + 1;
      continue;
    }
    if (hopStatementPlacements(inout body, index, threadNames)) changed = true;
    index = index + 1;
  }
  return changed;
}

// Hops the placements of a statement's expression and of its assigned value.
function hopStatementPlacements(inout body: StatementArena, index: usize, in threadNames: Array<String>): boolean {
  const expression = hoppedPlacementSyntax(body.nodes[index].expression, threadNames);
  const second = hoppedPlacementSyntax(body.nodes[index].secondExpression, threadNames);
  let changed = false;
  match (expression) {
    some(replaced) => {
      body.nodes[index].expression = Option.some(replaced);
      changed = true;
    }
    none => {}
  }
  match (second) {
    some(replaced) => {
      body.nodes[index].secondExpression = Option.some(replaced);
      changed = true;
    }
    none => {}
  }
  return changed;
}

function hoppedPlacementSyntax(in value: Option<ExpressionSyntax>, in threadNames: Array<String>): Option<ExpressionSyntax> {
  return match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => match (hoppedPlacementTree(tree, threadNames)) {
        some(updated) => {
          let replaced = copy syntax;
          replaced.tree = Option.some(updated);
          select Option.some(replaced);
        }
        none => Option<ExpressionSyntax>.none;
      }
      none => Option<ExpressionSyntax>.none;
    }
    none => Option<ExpressionSyntax>.none;
  };
}

function hoppedPlacementTree(in tree: ExpressionTree, in threadNames: Array<String>): Option<ExpressionTree> {
  let reachable = Array<usize>();
  reachable.push(tree.root);
  let cursor: usize = 0;
  while (cursor < reachable.length) {
    const index = reachable[cursor];
    cursor = cursor + 1;
    if (tree.nodes[index].kind == ExpressionKind.closureExpression) continue;
    for (const child of tree.nodes[index].children) {
      reachable.push(child);
    }
  }
  let updated = copy tree;
  let changed = false;
  for (const index of reachable) {
    const spawned = tree.nodes[index].value == "spawn";
    if (!spawned && tree.nodes[index].value != "await") continue;
    const placedCall = mainPlacementCall(tree, index, threadNames) < tree.nodes.length;
    if (!mainPlacementBlockOf(tree, index, threadNames, tree.nodes[index].value) && !placedCall) continue;
    let hop = copy tree.nodes[index];
    hop.value = "hop";
    const hopIndex = updated.nodes.length;
    updated.nodes.push(move hop);
    // `task on thread.main ...` spawns the hopped work as a child.
    updated.nodes[index].kind = spawned ? ExpressionKind.spawnExpression : ExpressionKind.awaitExpression;
    updated.nodes[index].value = "";
    updated.nodes[index].children = Array<usize>(hopIndex);
    updated.nodes[index].labels = Array<String>();
    updated.nodes[index].statements = Array<usize>();
    updated.nodes[index].typeReferences = Array<TypeReference>();
    changed = true;
  }
  if (!changed) return Option<ExpressionTree>.none;
  return Option.some(updated);
}

// An async `thread.spawn` worker body runs as a lifted general frame unless it
// is one terminal `return await f()` whose operands do not suspend first and
// include no struct written there, which needs a frame to lie in.
export function threadWorkerNeedsFrame(in arena: StatementArena, in statements: Array<usize>): boolean {
  if (statements.length != 1) return true;
  const only = view arena.nodes[statements[0]];
  if (only.kind != StatementKind.returnStatement) return true;
  return match (in only.expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const root = view tree.nodes[tree.root];
        if (root.kind != ExpressionKind.awaitExpression) return true;
        for (const child of root.children) {
          if (operandSuspends(tree, child) || callPassesStruct(tree, child)) return true;
        }
        return false;
      }
      none => true;
    }
    none => true;
  };
}

// A statement suspends somewhere in it: its expressions, the statements its
// expressions own (value blocks, match arms), or its child statements.
export function statementTreeSuspends(in arena: StatementArena, index: usize): boolean {
  const kind = arena.nodes[index].kind;
  if (kind == StatementKind.yieldStatement || kind == StatementKind.forAwaitStatement
    || kind == StatementKind.forTryAwaitStatement || kind == StatementKind.asyncScopeStatement) return true;
  if (syntaxTreeSuspends(arena, arena.nodes[index].expression)
    || syntaxTreeSuspends(arena, arena.nodes[index].secondExpression)) return true;
  for (const child of arena.nodes[index].children) {
    if (statementTreeSuspends(arena, child)) return true;
  }
  return false;
}

function syntaxTreeSuspends(in arena: StatementArena, in value: Option<ExpressionSyntax>): boolean {
  match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        if (frameExpressionSuspends(tree, tree.root)) return true;
        for (const node of tree.nodes) {
          if (node.kind == ExpressionKind.closureExpression) continue;
          for (const owned of node.statements) {
            if (statementTreeSuspends(arena, owned)) return true;
          }
        }
      }
      none => {}
    }
    none => {}
  }
  return false;
}

// Whether the linear delay-segment tier runs a main-affine function: every
// wait is a top-level scope or task join, or a top-level
// `await delay(<integer literal>)` with only plain statements ahead of it. Both
// main callers and the worker-to-main bridge run that tier.
export function waitsInStraightLine(in program: Program, in declaration: FunctionDeclaration): boolean {
  return straightLineWaits(program, declaration, true);
}

function straightLineWaits(
  in program: Program, in declaration: FunctionDeclaration, joinsPastControlFlow: boolean
): boolean {
  let structured = false;
  for (const root of declaration.body.roots) {
    if (statementTreeSuspends(declaration.body, root)) {
      const joins = isFrameJoinAwait(declaration.body, root);
      if (!joins && !isLiteralFrameDelay(program, declaration.body, root)) return false;
      if (structured && !(joins && joinsPastControlFlow)) return false;
    }
    const kind = declaration.body.nodes[root].kind;
    if (kind != StatementKind.expressionStatement && kind != StatementKind.variableStatement
      && kind != StatementKind.assignmentStatement) structured = true;
  }
  return true;
}

// Whether a function's own statements run a scope, which waits at its end.
function functionRunsScope(in declaration: FunctionDeclaration): boolean {
  const closureOwned = closureOwnedStatements(declaration.body);
  let index: usize = 0;
  while (index < declaration.body.nodes.length) {
    if (!closureOwned[index] && (declaration.body.nodes[index].kind == StatementKind.asyncScopeStatement
      || statementRunsValueScope(declaration.body, index))) return true;
    index = index + 1;
  }
  return false;
}

// Whether a main-affine async function runs as a general frame: every one
// that suspends, when it fits, except one whose delays and joins all come
// ahead of any control flow, and which starts no worker, runs no scope and
// keeps no view.
// The caller decides the function is main-affine: by its own `@thread(main)`,
// or as a method, by its type's.
export function mainAffineUsesGeneralFrame(in program: Program, in declaration: FunctionDeclaration): boolean {
  if (!declaration.asynchronous) return false;
  if (!declaration.holdsWorker && !declaration.holdsView && !functionRunsScope(declaration)
    && functionContainsFrameDelay(program, declaration) && straightLineWaits(program, declaration, false)) return false;
  return functionUsesGeneralFrame(program, declaration);
}

// A synchronous worker body that spawns work onto main (`task on thread.main
// ...` directly in the closure, as Stage 0 allows) runs as a lifted frame
// too: the frame joins that child before the worker completes.
export function workerBodySpawnsOnMain(
  in arena: StatementArena, in statements: Array<usize>, in threadNames: Array<String>
): boolean {
  for (const statement of statements) {
    const spawns = match (in arena.nodes[statement].expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => tree.nodes[tree.root].kind == ExpressionKind.executorPlacementExpression
          && tree.nodes[tree.root].value == "spawn"
          && (mainPlacementBlockOf(tree, tree.root, threadNames, "spawn")
            || mainPlacementCall(tree, tree.root, threadNames) < tree.nodes.length);
        none => false;
      }
      none => false;
    };
    if (spawns) return true;
  }
  return false;
}

// A `task on thread.main ...` statement owned by a closure that is not itself
// a `thread.spawn` worker body (a closure nested in one): the statement's
// index, or the arena's length. Such a closure runs as a plain function,
// which has no frame to own the child.
export function nestedClosureMainTask(in arena: StatementArena, in threadNames: Array<String>): usize {
  for (const statement of arena.nodes) {
    const found = match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          let workers = Array<usize>();
          let index: usize = 0;
          while (index < tree.nodes.length) {
            if (isThreadSpawnCall(tree, index, threadNames) && tree.nodes[index].children.length == 2) {
              workers.push(tree.nodes[index].children[1]);
            }
            index = index + 1;
          }
          let offender = arena.nodes.length;
          index = 0;
          while (index < tree.nodes.length) {
            let worker = false;
            for (const candidate of workers) {
              if (candidate == index) worker = true;
            }
            if (tree.nodes[index].kind == ExpressionKind.closureExpression && !worker) {
              let pending = copy tree.nodes[index].statements;
              let cursor: usize = 0;
              while (cursor < pending.length) {
                const owned = pending[cursor];
                cursor = cursor + 1;
                const spawns = match (in arena.nodes[owned].expression) {
                  some(ownedSyntax) => match (in ownedSyntax.tree) {
                    some(ownedTree) => ownedTree.nodes[ownedTree.root].kind == ExpressionKind.executorPlacementExpression
                      && ownedTree.nodes[ownedTree.root].value == "spawn";
                    none => false;
                  }
                  none => false;
                };
                if (spawns) offender = owned;
                for (const child of arena.nodes[owned].children) {
                  pending.push(child);
                }
              }
            }
            index = index + 1;
          }
          select offender;
        }
        none => arena.nodes.length;
      }
      none => arena.nodes.length;
    };
    if (found < arena.nodes.length) return found;
  }
  return arena.nodes.length;
}

// A `@thread(main)` call or read that a `thread.spawn` closure awaits or
// starts, outside any closure in it.
export struct WorkerHop {
  callOffset: usize;
  spawned: boolean;
  line: usize;
  column: usize;
}

export function workerHops(in body: StatementArena, in threadNames: Array<String>): Array<WorkerHop> {
  let hops = Array<WorkerHop>();
  for (const statement of body.nodes) {
    collectWorkerHops(body, statement.expression, threadNames, inout hops);
    collectWorkerHops(body, statement.secondExpression, threadNames, inout hops);
  }
  return hops;
}

function collectWorkerHops(
  in body: StatementArena, in value: Option<ExpressionSyntax>, in threadNames: Array<String>, inout hops: Array<WorkerHop>
): void {
  match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        let index: usize = 0;
        while (index < tree.nodes.length) {
          if (isThreadSpawnCall(tree, index, threadNames) && tree.nodes[index].children.length == 2
            && tree.nodes[tree.nodes[index].children[1]].kind == ExpressionKind.closureExpression) {
            const closure = view tree.nodes[tree.nodes[index].children[1]];
            for (const child of closure.children) {
              collectHopsUnder(tree, child, threadNames, inout hops);
            }
            let pending = copy closure.statements;
            let cursor: usize = 0;
            while (cursor < pending.length) {
              const owned = view body.nodes[pending[cursor]];
              cursor = cursor + 1;
              collectStatementHops(owned.expression, threadNames, inout hops);
              collectStatementHops(owned.secondExpression, threadNames, inout hops);
              for (const child of owned.children) {
                pending.push(child);
              }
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

function collectStatementHops(
  in value: Option<ExpressionSyntax>, in threadNames: Array<String>, inout hops: Array<WorkerHop>
): void {
  match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => collectHopsUnder(tree, tree.root, threadNames, inout hops);
      none => {}
    }
    none => {}
  }
}

function collectHopsUnder(
  in tree: ExpressionTree, index: usize, in threadNames: Array<String>, inout hops: Array<WorkerHop>
): void {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.closureExpression) return;
  const call = mainPlacementCall(tree, index, threadNames);
  if (call < tree.nodes.length) {
    hops.push(WorkerHop({ callOffset: tree.nodes[call].offset, spawned: node.value == "spawn",
      line: node.line, column: node.column }));
  }
  for (const child of node.children) {
    collectHopsUnder(tree, child, threadNames, inout hops);
  }
}

// A module that both spawns threads and places work on an executor: on
// Darwin such a program may drive the main run loop, and Stage 0 links
// CoreFoundation for it.
export function programPlacesWorkFromThreads(in program: Program): boolean {
  const threadNames = mainPlacementThreadNames(program);
  if (threadNames.length == 0) return false;
  let places = false;
  let spawns = false;
  for (const declaration of program.functions) {
    for (const statement of declaration.body.nodes) {
      match (in statement.expression) {
        some(syntax) => match (in syntax.tree) {
          some(tree) => {
            let index: usize = 0;
            while (index < tree.nodes.length) {
              if (tree.nodes[index].kind == ExpressionKind.executorPlacementExpression) places = true;
              if (isThreadSpawnCall(tree, index, threadNames)) spawns = true;
              index = index + 1;
            }
          }
          none => {}
        }
        none => {}
      }
    }
  }
  return places && spawns;
}

// An await, a task, a scope, or a hop (a placement) outside closure bodies.
function operandSuspends(in tree: ExpressionTree, index: usize): boolean {
  if (tree.nodes[index].kind == ExpressionKind.executorPlacementExpression
    || tree.nodes[index].kind == ExpressionKind.asyncScopeExpression) return true;
  if (frameExpressionSuspends(tree, index)) return true;
  if (tree.nodes[index].kind == ExpressionKind.closureExpression) return false;
  for (const child of tree.nodes[index].children) {
    if (operandSuspends(tree, child)) return true;
  }
  return false;
}

// Whether a `thread.spawn` block closure's body runs as a lifted frame.
export function workerClosureLifts(
  in arena: StatementArena, in tree: ExpressionTree, closure: usize, in threadNames: Array<String>
): boolean {
  if (tree.nodes[closure].kind != ExpressionKind.closureExpression
    || tree.nodes[closure].labels.length < 3 || tree.nodes[closure].labels[2] != "block") return false;
  const asynchronous = tree.nodes[closure].labels.length >= 4 && tree.nodes[closure].labels[3] == "async";
  if (asynchronous) return threadWorkerNeedsFrame(arena, tree.nodes[closure].statements);
  return workerBodySpawnsOnMain(arena, tree.nodes[closure].statements, threadNames);
}

// The statements of async worker bodies that run as lifted frames, where
// lowering hops their placements: rewrites those placements as
// normalizeMainHops does for a whole function.
// `keptClosures` are closure offsets lowering does not lift (a worker that
// captures a `TaskScope` keeps its own tier).
export function normalizeWorkerHops(
  inout body: StatementArena, in threadNames: Array<String>, in keptClosures: Array<usize>
): boolean {
  if (threadNames.length == 0) return false;
  let pending = Array<usize>();
  for (const statement of body.nodes) {
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          let index: usize = 0;
          while (index < tree.nodes.length) {
            if (isThreadSpawnCall(tree, index, threadNames) && tree.nodes[index].children.length == 2) {
              const closure = tree.nodes[index].children[1];
              let kept = false;
              for (const offset of keptClosures) {
                if (offset == tree.nodes[closure].offset) kept = true;
              }
              if (!kept && workerClosureLifts(body, tree, closure, threadNames)) {
                for (const owned of tree.nodes[closure].statements) {
                  pending.push(owned);
                }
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
  let changed = false;
  let seen = Array<boolean>();
  while (seen.length < body.nodes.length) {
    seen.push(false);
  }
  let cursor: usize = 0;
  while (cursor < pending.length) {
    const statement = pending[cursor];
    cursor = cursor + 1;
    if (statement >= seen.length || seen[statement]) continue;
    seen[statement] = true;
    for (const child of body.nodes[statement].children) {
      pending.push(child);
    }
    if (hopStatementPlacements(inout body, statement, threadNames)) changed = true;
  }
  return changed;
}

// An async `thread.spawn` worker written as an expression that places work on
// thread.main runs as the block `{ return value; }`: it lifts as a frame whose
// placements hop, as a block worker's do, instead of making blocking direct
// calls, which reach only named functions. So does a synchronous worker whose
// expression holds a `try`, which only a statement can propagate, and a worker,
// a closure lent a value, or an async closure whose expression holds a closure
// or a `match`: theirs run as statements, which are built after the expression
// around them, too late for it to capture what they read. Runs once after
// checking, before lowerability and lowering, over functions, methods,
// constructors, and `deinit`.
export function blockPlacingWorkers(inout modules: Array<ParsedModule>): void {
  let moduleIndex: usize = 0;
  while (moduleIndex < modules.length) {
    const threadNames = mainPlacementThreadNames(modules[moduleIndex].program);
    let index: usize = 0;
    while (index < modules[moduleIndex].program.functions.length) {
      if (arenaHasPlacingWorker(modules[moduleIndex].program.functions[index].body, threadNames)) {
        let body = copy modules[moduleIndex].program.functions[index].body;
        blockPlacingWorkerExpressions(inout body, threadNames);
        modules[moduleIndex].program.functions[index].body = body;
      }
      index = index + 1;
    }
    index = 0;
    while (index < modules[moduleIndex].program.aggregates.length) {
      let methodIndex: usize = 0;
      while (methodIndex < modules[moduleIndex].program.aggregates[index].methods.length) {
        if (arenaHasPlacingWorker(modules[moduleIndex].program.aggregates[index].methods[methodIndex].body, threadNames)) {
          let body = copy modules[moduleIndex].program.aggregates[index].methods[methodIndex].body;
          blockPlacingWorkerExpressions(inout body, threadNames);
          modules[moduleIndex].program.aggregates[index].methods[methodIndex].body = body;
        }
        methodIndex = methodIndex + 1;
      }
      let constructorIndex: usize = 0;
      while (constructorIndex < modules[moduleIndex].program.aggregates[index].constructors.length) {
        if (arenaHasPlacingWorker(modules[moduleIndex].program.aggregates[index].constructors[constructorIndex].body, threadNames)) {
          let body = copy modules[moduleIndex].program.aggregates[index].constructors[constructorIndex].body;
          blockPlacingWorkerExpressions(inout body, threadNames);
          modules[moduleIndex].program.aggregates[index].constructors[constructorIndex].body = body;
        }
        constructorIndex = constructorIndex + 1;
      }
      let finalizer = Option<DeinitDeclaration>.none;
      match (in modules[moduleIndex].program.aggregates[index].deinitializer) {
        some(source) => if (arenaHasPlacingWorker(source.body, threadNames)) finalizer = Option.some(copy source);
        none => {}
      }
      match (finalizer) {
        some(source) => {
          let changed = source;
          let body = copy changed.body;
          blockPlacingWorkerExpressions(inout body, threadNames);
          changed.body = body;
          modules[moduleIndex].program.aggregates[index].deinitializer = Option.some(changed);
        }
        none => {}
      }
      index = index + 1;
    }
    moduleIndex = moduleIndex + 1;
  }
}

function arenaHasPlacingWorker(in arena: StatementArena, in threadNames: Array<String>): boolean {
  for (const statement of arena.nodes) {
    const workers = placingWorkerExpressions(statement.expression, threadNames);
    const assignedWorkers = placingWorkerExpressions(statement.secondExpression, threadNames);
    if (workers.length > 0 || assignedWorkers.length > 0) return true;
  }
  return false;
}

// The loop reaches the return statements it adds too, so a worker inside a
// converted worker's value is converted in turn.
function blockPlacingWorkerExpressions(inout body: StatementArena, in threadNames: Array<String>): void {
  let index: usize = 0;
  while (index < body.nodes.length) {
    let added = Array<Statement>();
    const expression = blockedWorkerSyntax(body.nodes[index].expression, threadNames, body.nodes.length,
      inout added);
    const second = blockedWorkerSyntax(body.nodes[index].secondExpression, threadNames, body.nodes.length,
      inout added);
    match (expression) {
      some(syntax) => body.nodes[index].expression = Option.some(syntax);
      none => {}
    }
    match (second) {
      some(syntax) => body.nodes[index].secondExpression = Option.some(syntax);
      none => {}
    }
    for (const statement of added) {
      body.nodes.push(copy statement);
    }
    index = index + 1;
  }
}

// The outermost closures written as an expression in a value that need a
// block: a worker, a closure lent a value, or an async one that holds a closure
// or a `match`, one of the first two that holds a `try`, an async worker that
// places work on thread.main or only awaits a call that is passed a struct
// written there, and any async closure with an await that may not run, whose
// scope (waiting-blocks.zs) only a statement can run ahead of.
function placingWorkerExpressions(in value: Option<ExpressionSyntax>, in threadNames: Array<String>): Array<usize> {
  let workers = Array<usize>();
  match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        let pending = Array<usize>(tree.root);
        let cursor: usize = 0;
        while (cursor < pending.length) {
          const index = pending[cursor];
          cursor = cursor + 1;
          if (closureSkipsAwaits(tree, index) || (expressionClosureIsAsync(tree, index)
            && treeHoldsClosureOrMatch(tree, closureExpressionBody(tree, index)))) {
            workers.push(index);
            continue;
          }
          const lent = lentValueClosure(tree, index);
          if (lent < tree.nodes.length && lentValueNeedsStatements(tree, closureExpressionBody(tree, lent))) {
            workers.push(lent);
            // The call's other operands may hold closures of their own.
            for (const child of tree.nodes[index].children) {
              if (child != lent) pending.push(child);
            }
            continue;
          }
          if (isThreadSpawnCall(tree, index, threadNames) && tree.nodes[index].children.length == 2) {
            const closure = tree.nodes[index].children[1];
            const node = view tree.nodes[closure];
            if (node.kind == ExpressionKind.closureExpression && node.labels.length >= 4
              && node.labels[2] == "expression"
              && (treeHoldsTry(tree, node.children[node.children.length - 1])
                || treeHoldsClosureOrMatch(tree, node.children[node.children.length - 1])
                || (node.labels[3] == "async" && (treePlacesWork(tree, node.children[node.children.length - 1])
                  || awaitPassesStruct(tree, node.children[node.children.length - 1]))))) {
              workers.push(closure);
              continue;
            }
          }
          for (const child of tree.nodes[index].children) {
            pending.push(child);
          }
        }
      }
      none => {}
    }
    none => {}
  }
  return workers;
}

// A placement under `index`, outside the closures there.
function treePlacesWork(in tree: ExpressionTree, index: usize): boolean {
  if (tree.nodes[index].kind == ExpressionKind.executorPlacementExpression) return true;
  if (tree.nodes[index].kind == ExpressionKind.closureExpression) return false;
  for (const child of tree.nodes[index].children) {
    if (treePlacesWork(tree, child)) return true;
  }
  return false;
}

function expressionClosureIsAsync(in tree: ExpressionTree, index: usize): boolean {
  const node = view tree.nodes[index];
  return node.kind == ExpressionKind.closureExpression && node.labels.length >= 4
    && node.labels[2] == "expression" && node.labels[3] == "async";
}

function closureSkipsAwaits(in tree: ExpressionTree, index: usize): boolean {
  return expressionClosureIsAsync(tree, index)
    && treeSkipsAwaits(tree, closureExpressionBody(tree, index));
}

// The closure written as an expression that `value.withLock(…)` or
// `map.update(…)` at `index` lends a value, or the node count when there is
// none. A method of the program's own with such a name may match too: its
// closure runs the same as a block.
function lentValueClosure(in tree: ExpressionTree, index: usize): usize {
  const node = view tree.nodes[index];
  if (node.kind != ExpressionKind.callExpression || node.children.length == 0) return tree.nodes.length;
  const callee = view tree.nodes[node.children[0]];
  if (callee.kind != ExpressionKind.memberExpression
    || !((callee.value == "withLock" && node.children.length == 2)
      || (callee.value == "update" && node.children.length == 4))) return tree.nodes.length;
  const last = node.children[node.children.length - 1];
  return tree.nodes[last].kind == ExpressionKind.closureExpression && tree.nodes[last].labels.length >= 3
    && tree.nodes[last].labels[2] == "expression" ? last : tree.nodes.length;
}

// A `try` that is the whole value forwards its result without a statement.
function lentValueNeedsStatements(in tree: ExpressionTree, body: usize): boolean {
  if (treeHoldsClosureOrMatch(tree, body)) return true;
  if (tree.nodes[body].kind == ExpressionKind.tryExpression) return treeHoldsTry(tree, tree.nodes[body].children[0]);
  return treeHoldsTry(tree, body);
}

function treeHoldsClosureOrMatch(in tree: ExpressionTree, index: usize): boolean {
  if (tree.nodes[index].kind == ExpressionKind.closureExpression
    || tree.nodes[index].kind == ExpressionKind.matchExpression) return true;
  for (const child of tree.nodes[index].children) {
    if (treeHoldsClosureOrMatch(tree, child)) return true;
  }
  return false;
}

// Whether an operator under `index` holds an await and may skip an operand.
function treeSkipsAwaits(in tree: ExpressionTree, index: usize): boolean {
  if (tree.nodes[index].kind == ExpressionKind.closureExpression) return false;
  if (isLazyOperator(tree.nodes[index]) && frameTreeContainsAwait(tree, index)) return true;
  for (const child of tree.nodes[index].children) {
    if (treeSkipsAwaits(tree, child)) return true;
  }
  return false;
}

// `&&`, `||`, or `? :`, which run some of their operands only sometimes.
export function isLazyOperator(in node: ExpressionNode): boolean {
  return node.kind == ExpressionKind.conditionalExpression
    || (node.kind == ExpressionKind.binaryExpression && (node.value == "&&" || node.value == "||"));
}

function treeHoldsTry(in tree: ExpressionTree, index: usize): boolean {
  if (tree.nodes[index].kind == ExpressionKind.tryExpression) return true;
  if (tree.nodes[index].kind == ExpressionKind.closureExpression) return false;
  for (const child of tree.nodes[index].children) {
    if (treeHoldsTry(tree, child)) return true;
  }
  return false;
}

// The value with each placing expression worker made a block, or none when it
// has none. Each worker's return statement goes into `added`; the arena gets
// them from `firstStatement` on.
function blockedWorkerSyntax(
  in value: Option<ExpressionSyntax>, in threadNames: Array<String>, firstStatement: usize,
  inout added: Array<Statement>
): Option<ExpressionSyntax> {
  const workers = placingWorkerExpressions(value, threadNames);
  if (workers.length == 0) return Option<ExpressionSyntax>.none;
  let syntax = match (in value) {
    some(found) => copy found;
    none => return Option<ExpressionSyntax>.none;
  };
  let tree = match (in syntax.tree) {
    some(found) => copy found;
    none => return Option<ExpressionSyntax>.none;
  };
  for (const closure of workers) {
    let parameters = copy tree.nodes[closure].children;
    const body = parameters[parameters.length - 1];
    parameters.pop();
    const offset = tree.nodes[body].offset;
    const line = tree.nodes[body].line;
    const column = tree.nodes[body].column;
    // A `try` or a match that gives nothing is the whole statement.
    let kind = StatementKind.returnStatement;
    if (tree.nodes[closure].labels[3] != "async" && tree.nodes[closure].labels[0] == "void") {
      kind = tree.nodes[body].kind == ExpressionKind.matchExpression
        ? StatementKind.matchStatement : StatementKind.expressionStatement;
    }
    added.push(Statement({
      kind,
      mutableBinding: false,
      name: "",
      nameOffset: 0,
      nameLine: 0,
      nameColumn: 0,
      typeAnnotation: Option<TypeReference>.none,
      expression: Option.some(ExpressionSyntax({ tokens: "", assignment: false,
        tree: Option.some(subtreeOf(tree, body)), offset, line, column })),
      secondExpression: Option<ExpressionSyntax>.none,
      objectBindings: Array<ObjectBinding>(),
      children: Array<usize>(),
      offset,
      line,
      column,
    }));
    tree.nodes[closure].children = parameters;
    tree.nodes[closure].statements = Array<usize>(firstStatement + added.length - 1);
    tree.nodes[closure].labels[2] = "block";
  }
  syntax.tree = Option.some(subtreeOf(tree, tree.root));
  return Option.some(syntax);
}

// The nodes under `top` as a tree of their own, in their order in `tree`.
export function subtreeOf(in tree: ExpressionTree, top: usize): ExpressionTree {
  let under = Array<boolean>();
  while (under.length < tree.nodes.length) {
    under.push(false);
  }
  let pending = Array<usize>(top);
  let cursor: usize = 0;
  while (cursor < pending.length) {
    const index = pending[cursor];
    cursor = cursor + 1;
    if (under[index]) continue;
    under[index] = true;
    for (const child of tree.nodes[index].children) {
      pending.push(child);
    }
  }
  let mapped = Array<usize>();
  let nodes = Array<ExpressionNode>();
  let index: usize = 0;
  while (index < tree.nodes.length) {
    mapped.push(nodes.length);
    if (under[index]) nodes.push(copy tree.nodes[index]);
    index = index + 1;
  }
  let position: usize = 0;
  while (position < nodes.length) {
    let children = Array<usize>();
    for (const child of nodes[position].children) {
      children.push(mapped[child]);
    }
    nodes[position].children = children;
    position = position + 1;
  }
  return ExpressionTree({ nodes, root: mapped[top] });
}

// Placement onto `thread.main` from code already on the main executor is the
// placed operation itself, as in Stage 0: `await on thread.main f()` awaits
// `f` (or calls it when `f` is synchronous) and `task on thread.main f()`
// spawns it. Statements in closure bodies keep their placements: a closure
// may run on a worker thread. True when the body had a placement.
export function normalizeMainPlacements(
  inout body: StatementArena, in threadNames: Array<String>, in asyncCallOffsets: Array<usize>
): boolean {
  if (threadNames.length == 0) return false;
  let pending = Array<usize>();
  for (const statement of body.nodes) {
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => collectForeignStatements(tree, inout pending);
        none => {}
      }
      none => {}
    }
    match (in statement.secondExpression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => collectForeignStatements(tree, inout pending);
        none => {}
      }
      none => {}
    }
  }
  let foreign = Array<boolean>();
  while (foreign.length < body.nodes.length) {
    foreign.push(false);
  }
  let cursor: usize = 0;
  while (cursor < pending.length) {
    const statement = pending[cursor];
    cursor = cursor + 1;
    if (statement >= foreign.length || foreign[statement]) continue;
    foreign[statement] = true;
    for (const child of body.nodes[statement].children) {
      pending.push(child);
    }
  }
  let inlineStatements = Array<usize>();
  let changed = false;
  let index: usize = 0;
  while (index < body.nodes.length) {
    if (!foreign[index]) {
      let expression = Option<ExpressionSyntax>.none;
      match (in body.nodes[index].expression) {
        some(syntax) => match (in syntax.tree) {
          some(tree) => match (normalizedPlacementTree(tree, threadNames, asyncCallOffsets, inout inlineStatements)) {
            some(updated) => {
              let replaced = copy syntax;
              replaced.tree = Option.some(updated);
              expression = Option.some(replaced);
            }
            none => {}
          }
          none => {}
        }
        none => {}
      }
      match (expression) {
        some(replaced) => {
          body.nodes[index].expression = Option.some(replaced);
          changed = true;
        }
        none => {}
      }
      let second = Option<ExpressionSyntax>.none;
      match (in body.nodes[index].secondExpression) {
        some(syntax) => match (in syntax.tree) {
          some(tree) => match (normalizedPlacementTree(tree, threadNames, asyncCallOffsets, inout inlineStatements)) {
            some(updated) => {
              let replaced = copy syntax;
              replaced.tree = Option.some(updated);
              second = Option.some(replaced);
            }
            none => {}
          }
          none => {}
        }
        none => {}
      }
      match (second) {
        some(replaced) => {
          body.nodes[index].secondExpression = Option.some(replaced);
          changed = true;
        }
        none => {}
      }
    }
    index = index + 1;
  }
  // An inline block's helper returns the value its own `select` produces
  // (selects inside its match arms still select arm values).
  let blockCursor: usize = 0;
  while (blockCursor < inlineStatements.length) {
    const statement = inlineStatements[blockCursor];
    blockCursor = blockCursor + 1;
    if (body.nodes[statement].kind == StatementKind.selectStatement) {
      body.nodes[statement].kind = StatementKind.returnStatement;
    }
    for (const child of body.nodes[statement].children) {
      inlineStatements.push(child);
    }
  }
  return changed;
}

// Whether `localName` is the import of a standard module's `importedName`.
export function isImportedStandardBinding(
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

// `await scheduler.yield()` from std/async.
export function expressionTreeIsSchedulerYieldAwait(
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
    && isImportedStandardBinding(
      program,
      "std/async",
      "scheduler",
      tree.nodes[namespace].value
  );
}

export function isFrameSchedulerYield(
  in program: Program, in arena: StatementArena, index: usize
): boolean {
  if (arena.nodes[index].kind != StatementKind.expressionStatement) return false;
  return match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const root = tree.root;
        select expressionTreeIsSchedulerYieldAwait(program, tree, root);
      }
      none => false;
    }
    none => false;
  };
}

// `await delay(ms)` from std/time as a whole statement: one timer suspension.
export function isFrameDelay(
  in program: Program, in arena: StatementArena, index: usize
): boolean {
  if (arena.nodes[index].kind != StatementKind.expressionStatement) return false;
  return match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const root = tree.root;
        if (tree.nodes[root].kind != ExpressionKind.awaitExpression
          || tree.nodes[root].children.length != 1) return false;
        const call = tree.nodes[root].children[0];
        if (tree.nodes[call].kind != ExpressionKind.callExpression
          || tree.nodes[call].children.length != 2) return false;
        const callee = tree.nodes[call].children[0];
        if (tree.nodes[callee].kind != ExpressionKind.identifierExpression) return false;
        for (const imported of program.imports) {
          if (imported.header != "std/time") continue;
          for (const binding of imported.bindings) {
            if (binding.importedName == "delay"
              && binding.localName == tree.nodes[callee].value) return true;
          }
        }
        select false;
      }
      none => false;
    }
    none => false;
  };
}

function frameDelayArgumentRunsAhead(in arena: StatementArena, index: usize): boolean {
  return match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const call = tree.nodes[tree.root].children[0];
        select frameArgumentRunsAhead(tree, tree.nodes[call].children[1]);
      }
      none => false;
    }
    none => false;
  };
}

// `await delay(<integer literal>)` as a whole statement.
function isLiteralFrameDelay(in program: Program, in arena: StatementArena, index: usize): boolean {
  if (!isFrameDelay(program, arena, index)) return false;
  return match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const call = tree.nodes[tree.root].children[0];
        select tree.nodes[tree.nodes[call].children[1]].kind == ExpressionKind.numberExpression;
      }
      none => false;
    }
    none => false;
  };
}

// `await x.close()` or `await x.cancel()` as a whole statement: the joins the
// delay tier runs between its delays.
function isFrameJoinAwait(in arena: StatementArena, index: usize): boolean {
  if (arena.nodes[index].kind != StatementKind.expressionStatement) return false;
  return match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const root = view tree.nodes[tree.root];
        if (root.kind != ExpressionKind.awaitExpression || root.children.length != 1) return false;
        const call = view tree.nodes[root.children[0]];
        if (call.kind != ExpressionKind.callExpression || call.children.length != 1) return false;
        const callee = view tree.nodes[call.children[0]];
        select callee.kind == ExpressionKind.memberExpression && (callee.value == "close" || callee.value == "cancel");
      }
      none => false;
    }
    none => false;
  };
}

// Whether the node itself, apart from its operands, runs to completion.
function frameNodeIsSynchronous(in tree: ExpressionTree, index: usize): boolean {
  const kind = tree.nodes[index].kind;
  return !(kind == ExpressionKind.awaitExpression
    || kind == ExpressionKind.tryExpression
    || kind == ExpressionKind.spawnExpression
    || kind == ExpressionKind.executorPlacementExpression
    || kind == ExpressionKind.executorOnExpression
    || kind == ExpressionKind.matchExpression
    || kind == ExpressionKind.ifExpression
    || kind == ExpressionKind.unsafeExpression
    || kind == ExpressionKind.valueBlockExpression
    || kind == ExpressionKind.whileExpression
    || kind == ExpressionKind.forExpression
    || kind == ExpressionKind.asyncScopeExpression);
}

function frameExpressionIsSynchronous(in tree: ExpressionTree, index: usize): boolean {
  const kind = tree.nodes[index].kind;
  // A placed block `main` runs where it is: a synchronous helper call.
  if (kind == ExpressionKind.executorPlacementExpression && tree.nodes[index].value == "inline") return true;
  if (!frameNodeIsSynchronous(tree, index)) return false;
  // Nested callable bodies have their own lifetime and suspension analysis.
  if (kind == ExpressionKind.closureExpression) return true;
  for (const child of tree.nodes[index].children) {
    if (!frameExpressionIsSynchronous(tree, child)) return false;
  }
  return true;
}

// The same, with each match value or synchronous `try` inside the
// expression taken as the temporary its prelude fills (lowering's
// appendNestedMatchPreludes and appendNestedTryPreludeTree). The statement's
// check admits the arms (frameMatchValueArmsAreSupported).
function frameExpressionIsSynchronousAroundMatches(in tree: ExpressionTree, index: usize): boolean {
  const kind = tree.nodes[index].kind;
  if (kind == ExpressionKind.matchExpression && index != tree.root) {
    return tree.nodes[index].children.length > 0
      && frameExpressionIsSynchronousAroundMatches(tree, tree.nodes[index].children[0]);
  }
  if (kind == ExpressionKind.tryExpression && index != tree.root) {
    return tree.nodes[index].children.length == 1
      && frameExpressionIsSynchronousAroundMatches(tree, tree.nodes[index].children[0]);
  }
  if (kind == ExpressionKind.executorPlacementExpression && tree.nodes[index].value == "inline") return true;
  if (!frameNodeIsSynchronous(tree, index)) return false;
  if (kind == ExpressionKind.closureExpression) return true;
  for (const child of tree.nodes[index].children) {
    if (!frameExpressionIsSynchronousAroundMatches(tree, child)) return false;
  }
  return true;
}

// The arms of the match values inside a statement's expressions: they run in
// the frame ahead of the statement, and may not suspend there yet. A closure
// is its own function.
function frameMatchValueArmsAreSupported(
  in program: Program, in arena: StatementArena, in tree: ExpressionTree, index: usize
): boolean {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.closureExpression) return true;
  if (node.kind == ExpressionKind.matchExpression && index != tree.root) {
    let armIndex: usize = 1;
    while (armIndex < node.children.length) {
      const arm = node.children[armIndex];
      if (tree.nodes[arm].kind != ExpressionKind.matchArmExpression || tree.nodes[arm].labels.length != 1) return false;
      if (tree.nodes[arm].labels[0] != "none" && tree.nodes[arm].labels[0] != "binding") return false;
      for (const child of tree.nodes[arm].statements) {
        if (!frameStatementIsSupported(program, arena, child, true, true)) return false;
      }
      armIndex = armIndex + 1;
    }
    return node.children.length == 0 || frameMatchValueArmsAreSupported(program, arena, tree, node.children[0]);
  }
  for (const child of node.children) {
    if (tree.nodes[child].kind == ExpressionKind.matchArmExpression) continue;
    if (!frameMatchValueArmsAreSupported(program, arena, tree, child)) return false;
  }
  return true;
}

// The same, with each value-producing scope taken as the value it leaves in
// the frame: what remains of a conditional's branch once its scopes have run.
function frameExpressionIsSynchronousAroundScopes(in tree: ExpressionTree, index: usize): boolean {
  const kind = tree.nodes[index].kind;
  if (kind == ExpressionKind.asyncScopeExpression || kind == ExpressionKind.closureExpression) return true;
  if (attemptedScope(tree, index) < tree.nodes.length) return true;
  if (kind == ExpressionKind.executorPlacementExpression && tree.nodes[index].value == "inline") return true;
  if (!frameNodeIsSynchronous(tree, index)) return false;
  for (const child of tree.nodes[index].children) {
    if (!frameExpressionIsSynchronousAroundScopes(tree, child)) return false;
  }
  return true;
}

// A child's callee: a named function, or a method on a synchronous receiver.
function frameCalleeIsSupported(in tree: ExpressionTree, callee: usize): boolean {
  if (tree.nodes[callee].kind == ExpressionKind.identifierExpression) return true;
  return tree.nodes[callee].kind == ExpressionKind.memberExpression
    && tree.nodes[callee].children.length == 1
    && frameExpressionIsSynchronous(tree, tree.nodes[callee].children[0]);
}

// Whether what an awaited call is given runs before the call starts: without
// waiting, or with awaits of its own, which run first.
function frameArgumentRunsAhead(in tree: ExpressionTree, index: usize): boolean {
  return frameExpressionIsSynchronousAroundMatches(tree, index) || frameExpressionHoistsAwaits(tree, index);
}

// An await that a frame can run before its statement: a named call, or a
// task-local join.
function frameAwaitOperandIsSupported(in tree: ExpressionTree, index: usize): boolean {
  if (tree.nodes[index].children.length != 1) return false;
  const operand = tree.nodes[index].children[0];
  if (tree.nodes[operand].kind == ExpressionKind.identifierExpression) return true;
  if (isMainHopNode(tree.nodes[operand])) return true;
  if (frameTaskCancelReceiver(tree, operand) < tree.nodes.length) return false;
  if (tree.nodes[operand].kind != ExpressionKind.callExpression
    || tree.nodes[operand].children.length == 0) return false;
  if (!frameCalleeIsSupported(tree, tree.nodes[operand].children[0])) return false;
  for (const child of tree.nodes[operand].children) {
    if (!frameArgumentRunsAhead(tree, child)) return false;
  }
  return true;
}

export function frameTreeContainsAwait(in tree: ExpressionTree, index: usize): boolean {
  if (tree.nodes[index].kind == ExpressionKind.closureExpression) return false;
  if (tree.nodes[index].kind == ExpressionKind.awaitExpression
    || tree.nodes[index].kind == ExpressionKind.spawnExpression) return true;
  for (const child of tree.nodes[index].children) {
    if (frameTreeContainsAwait(tree, child)) return true;
  }
  return false;
}

// Awaits nested in an expression run first, in evaluation order, into frame
// temporaries (Stage 0's nested await operations). Lazy and selected
// branches (`&&`, `||`, `?:`, value `if`, match arms) cannot hoist an await.
export function frameExpressionHoistsAwaits(in tree: ExpressionTree, index: usize): boolean {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.closureExpression) return true;
  // A value-producing scope runs ahead of its statement as an await does; its
  // statements are admitted with the statement (statementHoistedScopes).
  if (node.kind == ExpressionKind.asyncScopeExpression) return true;
  if (attemptedScope(tree, index) < tree.nodes.length) return true;
  // A match value inside the expression runs ahead as a prelude, its subject
  // just before it.
  if (node.kind == ExpressionKind.matchExpression && index != tree.root && node.children.length > 0) {
    return frameExpressionHoistsAwaits(tree, node.children[0]);
  }
  if (node.kind == ExpressionKind.awaitExpression) return frameAwaitOperandIsSupported(tree, index);
  // `try await f()` runs ahead as a nested try's prelude, which awaits and
  // propagates as a root `try await` statement does.
  if ((node.kind == ExpressionKind.attemptExpression || node.kind == ExpressionKind.tryExpression)
    && node.children.length == 1
    && tree.nodes[node.children[0]].kind == ExpressionKind.awaitExpression) {
    return frameAwaitOperandIsSupported(tree, node.children[0]);
  }
  // A synchronous `try` runs ahead as a prelude too, after the statement's
  // awaits, and propagates as a statement's `try` does.
  if (node.kind == ExpressionKind.tryExpression && node.children.length == 1) {
    return frameExpressionHoistsAwaits(tree, node.children[0]);
  }
  if (node.kind == ExpressionKind.spawnExpression || node.kind == ExpressionKind.tryExpression
    || node.kind == ExpressionKind.attemptExpression
    || node.kind == ExpressionKind.executorPlacementExpression
    || node.kind == ExpressionKind.executorOnExpression) {
    return !frameTreeContainsAwait(tree, index) && frameExpressionIsSynchronous(tree, index);
  }
  // A conditional with scopes runs them ahead: those of its condition by
  // themselves, those of its branches with the conditional as one unit.
  // Apart from its scopes, a branch must still run to completion.
  if (node.kind == ExpressionKind.conditionalExpression && node.children.length == 3) {
    let units = Array<usize>();
    if (collectHoistedScopes(tree, index, true, inout units) && units.length > 0) {
      return frameExpressionHoistsAwaits(tree, node.children[0])
        && frameExpressionIsSynchronousAroundScopes(tree, node.children[1])
        && frameExpressionIsSynchronousAroundScopes(tree, node.children[2]);
    }
  }
  if (node.kind == ExpressionKind.binaryExpression && (node.value == "&&" || node.value == "||")
    && node.children.length == 2) {
    let units = Array<usize>();
    if (collectHoistedScopes(tree, index, true, inout units) && units.length > 0) {
      return frameExpressionHoistsAwaits(tree, node.children[0])
        && frameExpressionIsSynchronousAroundScopes(tree, node.children[1]);
    }
  }
  const lazy = node.kind == ExpressionKind.ifExpression || node.kind == ExpressionKind.matchExpression
    || node.kind == ExpressionKind.conditionalExpression
    || node.kind == ExpressionKind.unsafeExpression || node.kind == ExpressionKind.valueBlockExpression
    || node.kind == ExpressionKind.whileExpression || node.kind == ExpressionKind.forExpression
    || (node.kind == ExpressionKind.binaryExpression && (node.value == "&&" || node.value == "||"));
  // A lazy operator with a match value in a branch runs ahead as one unit.
  const lazyOperator = node.kind == ExpressionKind.conditionalExpression
    || (node.kind == ExpressionKind.binaryExpression && (node.value == "&&" || node.value == "||"));
  if (lazyOperator) {
    return !frameTreeContainsAwait(tree, index) && frameExpressionIsSynchronousAroundMatches(tree, index);
  }
  if (lazy) return !frameTreeContainsAwait(tree, index) && frameExpressionIsSynchronous(tree, index);
  for (const child of node.children) {
    if (!frameExpressionHoistsAwaits(tree, child)) return false;
  }
  return true;
}

// `task f(args)`: a named callee, whose arguments run before it starts.
function frameSpawnIsSupported(in tree: ExpressionTree, index: usize): boolean {
  if (tree.nodes[index].children.length != 1) return false;
  const call = tree.nodes[index].children[0];
  if (isMainHopNode(tree.nodes[call])) return true;
  if (tree.nodes[call].kind != ExpressionKind.callExpression
    || tree.nodes[call].children.length == 0) return false;
  const callee = tree.nodes[call].children[0];
  if (!frameCalleeIsSupported(tree, callee)) return false;
  for (const child of tree.nodes[call].children) {
    if (!frameArgumentRunsAhead(tree, child)) return false;
  }
  return true;
}

// The receiver node of `t.cancel()`, or the tree length.
function frameTaskCancelReceiver(in tree: ExpressionTree, call: usize): usize {
  if (tree.nodes[call].kind != ExpressionKind.callExpression
    || tree.nodes[call].children.length != 1) return tree.nodes.length;
  const member = tree.nodes[call].children[0];
  if (tree.nodes[member].kind != ExpressionKind.memberExpression
    || tree.nodes[member].value != "cancel"
    || tree.nodes[member].children.length != 1) return tree.nodes.length;
  const receiver = tree.nodes[member].children[0];
  if (tree.nodes[receiver].kind != ExpressionKind.identifierExpression) return tree.nodes.length;
  return receiver;
}

function statementRootIsSpawn(in arena: StatementArena, index: usize): boolean {
  return match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => tree.nodes[tree.root].kind == ExpressionKind.spawnExpression;
      none => false;
    }
    none => false;
  };
}

function frameExpressionIsSupported(in tree: ExpressionTree, index: usize): boolean {
  let root = index;
  if ((tree.nodes[root].kind == ExpressionKind.tryExpression
    || tree.nodes[root].kind == ExpressionKind.attemptExpression)
    && tree.nodes[root].children.length == 1) root = tree.nodes[root].children[0];
  if (tree.nodes[root].kind == ExpressionKind.spawnExpression) {
    return frameSpawnIsSupported(tree, root);
  }
  if (tree.nodes[root].kind != ExpressionKind.awaitExpression) {
    return frameExpressionIsSynchronous(tree, root);
  }
  if (tree.nodes[root].children.length != 1) return false;
  const call = tree.nodes[root].children[0];
  // Joins of task locals: `await t` and `await t.cancel()`. The function's
  // task-local rule checks that `t` names a root spawn local.
  if (tree.nodes[call].kind == ExpressionKind.identifierExpression) return true;
  if (isMainHopNode(tree.nodes[call])) return true;
  if (frameTaskCancelReceiver(tree, call) < tree.nodes.length) return true;
  if (tree.nodes[call].kind != ExpressionKind.callExpression
    || tree.nodes[call].children.length == 0) return false;
  const callee = tree.nodes[call].children[0];
  // A named function or a method, with already checked arguments.
  if (!frameCalleeIsSupported(tree, callee)) return false;
  for (const child of tree.nodes[call].children) {
    if (!frameArgumentRunsAhead(tree, child)) return false;
  }
  return true;
}

// An `if` that gives a value: each condition's awaits run before its test,
// as an `if` statement's do, and each branch's statements are frame
// statements. An `else if` is the next `if` in the chain.
function frameIfValueIsSupported(
  in program: Program, in arena: StatementArena, in tree: ExpressionTree, index: usize, synchronousOnly: boolean
): boolean {
  if (tree.nodes[index].kind != ExpressionKind.ifExpression || tree.nodes[index].children.length != 3) return false;
  const condition = tree.nodes[index].children[0];
  if (synchronousOnly) {
    if (!frameExpressionIsSynchronous(tree, condition)) return false;
  } else if (!frameExpressionHoistsAwaits(tree, condition)) return false;
  for (const child of tree.nodes[tree.nodes[index].children[1]].statements) {
    if (!frameStatementIsSupported(program, arena, child, true, synchronousOnly)) return false;
  }
  const otherwise = tree.nodes[index].children[2];
  if (tree.nodes[otherwise].kind == ExpressionKind.ifExpression) {
    return frameIfValueIsSupported(program, arena, tree, otherwise, synchronousOnly);
  }
  for (const child of tree.nodes[otherwise].statements) {
    if (!frameStatementIsSupported(program, arena, child, true, synchronousOnly)) return false;
  }
  return true;
}

function frameStatementIsSupported(
  in program: Program, in arena: StatementArena, index: usize,
  nested: boolean, synchronousOnly: boolean
): boolean {
  if (isFrameSchedulerYield(program, arena, index)) return !synchronousOnly;
  if (isFrameDelay(program, arena, index)) return !synchronousOnly && frameDelayArgumentRunsAhead(arena, index);
  const kind = arena.nodes[index].kind;
  // An async generator's `yield` completes the current advancement and
  // suspends the frame until the next `next()`.
  // `for await` suspends on each step; its iterable is evaluated once, before.
  if (kind == StatementKind.forAwaitStatement || kind == StatementKind.forTryAwaitStatement) {
    if (synchronousOnly || arena.nodes[index].objectBindings.length > 0) return false;
    const iterableIsSynchronous = match (in arena.nodes[index].expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => frameExpressionIsSynchronous(tree, tree.root);
        none => false;
      }
      none => false;
    };
    if (!iterableIsSynchronous) return false;
    for (const child of arena.nodes[index].children) {
      if (!frameStatementIsSupported(program, arena, child, true, false)) return false;
    }
    return true;
  }
  if (kind == StatementKind.yieldStatement) {
    if (synchronousOnly) return false;
    return match (in arena.nodes[index].expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => frameExpressionIsSynchronous(tree, tree.root);
        none => false;
      }
      none => false;
    };
  }
  // Match-initialized root owners use the same non-suspending arm lowering as
  // statement matches. The selected value becomes live only after the match;
  // an arm that returns/throws never initializes the destination frame slot.
  let matchInitializer = false;
  // `return match (...) { ... }` selects into the frame result the same way.
  if ((kind == StatementKind.variableStatement && !nested) || kind == StatementKind.returnStatement) {
    match (in arena.nodes[index].expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => matchInitializer = tree.nodes[tree.root].kind == ExpressionKind.matchExpression;
        none => {}
      }
      none => {}
    }
  }
  // `const x = if (c) { ... select a; } else { ... select b; };` and
  // `return if ...;` are the `if` statement their lowering makes of them.
  if (kind == StatementKind.variableStatement || kind == StatementKind.returnStatement) {
    const ifValue = match (in arena.nodes[index].expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => tree.nodes[tree.root].kind == ExpressionKind.ifExpression
          ? (frameIfValueIsSupported(program, arena, tree, tree.root, synchronousOnly) ? 1 : 2) : 0;
        none => 0;
      }
      none => 0;
    };
    if (ifValue != 0) return ifValue == 1;
  }
  if (kind == StatementKind.matchStatement || matchInitializer) {
    return match (in arena.nodes[index].expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          const root = tree.root;
          if (tree.nodes[root].kind != ExpressionKind.matchExpression
            || tree.nodes[root].children.length < 2) return false;
          const subject = tree.nodes[root].children[0];
          // A subject's awaits run just before the match, wherever it is.
          if (synchronousOnly) {
            if (!frameExpressionIsSynchronous(tree, subject)) return false;
          } else if (!frameExpressionHoistsAwaits(tree, subject)) return false;
          let armIndex: usize = 1;
          while (armIndex < tree.nodes[root].children.length) {
            const arm = tree.nodes[root].children[armIndex];
            if (tree.nodes[arm].kind != ExpressionKind.matchArmExpression
              || tree.nodes[arm].labels.length != 1) return false;
            // Destructured payload patterns need their own frame tier.
            if (tree.nodes[arm].labels[0] != "none"
              && tree.nodes[arm].labels[0] != "binding") return false;
            // Arms may suspend: a suspending arm's payload lives in the frame.
            for (const child of tree.nodes[arm].statements) {
              if (!frameStatementIsSupported(program, arena, child, true, synchronousOnly)) return false;
            }
            armIndex = armIndex + 1;
          }
          select true;
        }
        none => false;
      }
      none => false;
    };
  }
  const firstArmsRun = match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => frameMatchValueArmsAreSupported(program, arena, tree, tree.root);
      none => true;
    }
    none => true;
  };
  const secondArmsRun = match (in arena.nodes[index].secondExpression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => frameMatchValueArmsAreSupported(program, arena, tree, tree.root);
      none => true;
    }
    none => true;
  };
  if (!firstArmsRun || !secondArmsRun) return false;
  // Spawn sites own one frame slot each: root statements, or `task f();`
  // directly in an unnamed `async scope`, which joins its slots on exit. A
  // loop therefore never restarts a slot whose child is still running.
  if (nested && statementRootIsSpawn(arena, index)) return false;
  // A local a value-producing scope initializes: the scope's statements are
  // frame-level, as a statement scope's are.
  if (statementRunsValueScope(arena, index)) {
    if (synchronousOnly) return false;
    const scopeStatements = valueScopeStatements(arena, index);
    for (const child of scopeStatements) {
      const local = arena.nodes[child].kind == StatementKind.variableStatement;
      if (statementRootIsSpawn(arena, child) || local) {
        if (!frameStatementIsSupported(program, arena, child, false, false)) return false;
      } else if (!frameStatementIsSupported(program, arena, child, true, false)) return false;
    }
    // A whole initializer is the scope itself; any other statement goes on
    // to be checked around the values its scopes leave in the frame.
    if (statementInitializesFromScope(arena, index)) return true;
  }
  if (kind == StatementKind.asyncScopeStatement) {
    if (synchronousOnly || arena.nodes[index].children.length != 1) return false;
    const block = arena.nodes[index].children[0];
    if (arena.nodes[block].kind != StatementKind.blockStatement) return false;
    // A scope's own statements are frame-level: its locals (including task
    // locals) live in the frame and are released when the scope exits, after
    // its children are joined. A named scope's handle lives there too.
    for (const child of arena.nodes[block].children) {
      const local = arena.nodes[child].kind == StatementKind.variableStatement;
      if (statementRootIsSpawn(arena, child) || local) {
        if (!frameStatementIsSupported(program, arena, child, false, false)) return false;
      } else if (!frameStatementIsSupported(program, arena, child, true, false)) return false;
    }
    return true;
  }
  if (kind == StatementKind.variableStatement
    || kind == StatementKind.destructureStatement) {
    // A nested local takes a frame slot like a root one; its live flag and
    // lexical cleanup carry it across suspensions inside its block.
    if (arena.nodes[index].arrayBindings.length != 0) return false;
    // `let x: T;` is zeroed frame storage whose live flag starts false.
    match (in arena.nodes[index].expression) {
      some(_) => {}
      none => return kind == StatementKind.variableStatement;
    }
  } else if (kind != StatementKind.returnStatement
    && kind != StatementKind.selectStatement
    && kind != StatementKind.throwStatement
    && kind != StatementKind.expressionStatement
    && kind != StatementKind.assignmentStatement
    && kind != StatementKind.ifStatement
    && kind != StatementKind.whileStatement
    && kind != StatementKind.forStatement
    && kind != StatementKind.blockStatement
    && kind != StatementKind.breakStatement
    && kind != StatementKind.continueStatement) return false;
  // A collection loop's pattern reads the element's fields; a positional
  // pattern and `inout` elements have no frame lowering.
  if (kind == StatementKind.forStatement
    && (arena.nodes[index].arrayBindings.length != 0 || arena.nodes[index].mutableBinding)) return false;
  match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const root = tree.root;
        if (synchronousOnly) {
          let expression = root;
          if ((tree.nodes[root].kind == ExpressionKind.tryExpression
            || tree.nodes[root].kind == ExpressionKind.attemptExpression)
            && tree.nodes[root].children.length == 1) expression = tree.nodes[root].children[0];
          if (!frameExpressionIsSynchronous(tree, expression)) return false;
        } else if (kind == StatementKind.whileStatement || kind == StatementKind.forStatement) {
          // A loop condition re-runs each iteration: it cannot hoist an await.
          // A collection loop reads its collection each pass too.
          if (!frameExpressionIsSynchronous(tree, root)) return false;
        } else if (kind == StatementKind.ifStatement || kind == StatementKind.throwStatement) {
          if (!frameExpressionHoistsAwaits(tree, root)) return false;
        } else if (!frameExpressionIsSupported(tree, root)
          && !frameExpressionHoistsAwaits(tree, root)) return false;
      }
      none => return false;
    }
    none => {}
  }
  match (in arena.nodes[index].secondExpression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const root = tree.root;
        // A whole assigned value's synchronous `try`/`attempt` propagates as
        // an initializer's does.
        let value = root;
        if (kind == StatementKind.assignmentStatement
          && (tree.nodes[root].kind == ExpressionKind.tryExpression
            || tree.nodes[root].kind == ExpressionKind.attemptExpression)
          && tree.nodes[root].children.length == 1
          && frameExpressionIsSynchronous(tree, tree.nodes[root].children[0])) {
          value = tree.nodes[root].children[0];
        }
        if (synchronousOnly) {
          if (!frameExpressionIsSynchronous(tree, value)) return false;
        } else if (!frameExpressionHoistsAwaits(tree, value)) return false;
      }
      none => return false;
    }
    none => {}
  }
  for (const child of arena.nodes[index].children) {
    if (!frameStatementIsSupported(program, arena, child, true, synchronousOnly)) return false;
  }
  return true;
}

export function functionUsesYieldFrame(
  in program: Program, in declaration: FunctionDeclaration
): boolean {
  if (!declaration.asynchronous || declaration.executorAffinity.byteLength != 0) return false;
  for (const parameter of declaration.parameters) {
    // Owned inputs enter the cold frame. Borrowed inputs need parent loan
    // storage and join proof, and are a separate executable tier.
    if (parameter.mode != ParameterMode.value) return false;
  }
  if (declaration.returnType.name != "void"
    && declaration.returnType.name != "i32") return false;
  let yields = false;
  let index: usize = 0;
  while (index < declaration.body.nodes.length) {
    if (isFrameSchedulerYield(program, declaration.body, index)) yields = true;
    index = index + 1;
  }
  if (!yields) return false;
  for (const root of declaration.body.roots) {
    if (!frameStatementIsSupported(program, declaration.body, root, false, false)) return false;
  }
  const threadNames = mainPlacementThreadNames(program);
  const refusal = taskLocalRefusal(declaration, threadNames);
  return refusal.what.byteLength == 0;
}

function syntaxSuspends(in value: Option<ExpressionSyntax>): boolean {
  return match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => frameExpressionSuspends(tree, tree.root);
      none => false;
    }
    none => false;
  };
}

function frameExpressionSuspends(in tree: ExpressionTree, index: usize): boolean {
  if (tree.nodes[index].kind == ExpressionKind.awaitExpression
    || tree.nodes[index].kind == ExpressionKind.spawnExpression) return true;
  if (tree.nodes[index].kind == ExpressionKind.closureExpression) return false;
  for (const child of tree.nodes[index].children) {
    if (frameExpressionSuspends(tree, child)) return true;
  }
  return false;
}

// The general native async frame: the yield frame's storage and resume model
// for a suspending function every shape tier rejects. It needs no
// scheduler.yield() and takes any result type; the lowerability pass checks
// that the result, parameters, and locals have supported frame storage.
export function functionUsesGeneralFrame(
  in program: Program, in declaration: FunctionDeclaration
): boolean {
  // Borrowed parameters are pointers into the caller's storage, which stays
  // in place while the caller is suspended on this frame.
  // A main-affine function's frame runs on the main executor: its callers are
  // there, or hop there.
  if (!declaration.asynchronous || (declaration.executorAffinity.byteLength != 0
    && declaration.executorAffinity != "thread.main")) return false;
  const closureOwned = closureOwnedStatements(declaration.body);
  let suspends = declaration.holdsWorker;
  let suspendIndex: usize = 0;
  for (const statement of declaration.body.nodes) {
    suspendIndex = suspendIndex + 1;
    if (closureOwned[suspendIndex - 1]) continue;
    if (statement.kind == StatementKind.yieldStatement || statement.kind == StatementKind.forAwaitStatement
      || statement.kind == StatementKind.forTryAwaitStatement) suspends = true;
    // A scope joins what it started when it exits.
    if (statement.kind == StatementKind.asyncScopeStatement) suspends = true;
    // A value-producing scope joins before it hands its value over.
    if (statementRunsValueScope(declaration.body, suspendIndex - 1)) suspends = true;
    if (syntaxSuspends(statement.expression) || syntaxSuspends(statement.secondExpression)) suspends = true;
  }
  // A spawned child must not run its body at `task f()`: Stage 0 starts it
  // when the parent suspends. A non-suspending spawned function takes the
  // frame too, so starting it only creates the frame.
  // A lifted body (a worker, a hopped block) is started on one thread and
  // run on another: starting it must only create the frame.
  if (!suspends && !programSpawnsFunction(program, declaration.name)
    && declaration.liftedFromOffset == 0) return false;
  const rejection = generalFrameRejection(program, declaration);
  return rejection.what.byteLength == 0;
}

// Whether an async closure runs as a general frame of its own: a block
// body, or an expression body that holds a `try` or an await other than a
// whole `await f()` or `try await f()`, which runs as `{ return <body>; }`.
// So does one that passes a field or an element: only a frame can keep the
// object it lies in. Lowering, which knows the types, adds those that lend a
// value made for the call (closureRunsAsFrame).
export function asyncClosureBodyRunsAsFrame(in tree: ExpressionTree, closure: usize): boolean {
  const node = view tree.nodes[closure];
  if (node.labels.length < 4 || node.labels[3] != "async") return false;
  if (node.labels[2] == "block") return true;
  if (node.labels[2] != "expression") return false;
  const body = closureExpressionBody(tree, closure);
  if (body >= tree.nodes.length) return false;
  let awaited = body;
  if (tree.nodes[body].kind == ExpressionKind.tryExpression && tree.nodes[body].children.length == 1) {
    awaited = tree.nodes[body].children[0];
  }
  if (tree.nodes[awaited].kind == ExpressionKind.awaitExpression && tree.nodes[awaited].children.length == 1) {
    const call = tree.nodes[awaited].children[0];
    let argument: usize = 1;
    while (argument < tree.nodes[call].children.length) {
      let passed = tree.nodes[call].children[argument];
      if (tree.nodes[passed].kind == ExpressionKind.argumentReferenceExpression
        && tree.nodes[passed].children.length == 1) passed = tree.nodes[passed].children[0];
      if (tree.nodes[passed].kind == ExpressionKind.memberExpression
        || tree.nodes[passed].kind == ExpressionKind.indexExpression) return true;
      argument = argument + 1;
    }
    return treeSuspendsOrTries(tree, call);
  }
  return treeSuspendsOrTries(tree, body);
}

// `Name({ … })`, a struct written where it is used.
export function callWritesStruct(in tree: ExpressionTree, index: usize): boolean {
  const node = view tree.nodes[index];
  return node.kind == ExpressionKind.callExpression && node.children.length == 2
    && tree.nodes[node.children[1]].kind == ExpressionKind.objectExpression;
}

function awaitPassesStruct(in tree: ExpressionTree, index: usize): boolean {
  return tree.nodes[index].kind == ExpressionKind.awaitExpression && tree.nodes[index].children.length == 1
    && callPassesStruct(tree, tree.nodes[index].children[0]);
}

function callPassesStruct(in tree: ExpressionTree, call: usize): boolean {
  if (tree.nodes[call].kind != ExpressionKind.callExpression) return false;
  let argument: usize = 1;
  while (argument < tree.nodes[call].children.length) {
    if (callWritesStruct(tree, tree.nodes[call].children[argument])) return true;
    argument = argument + 1;
  }
  return false;
}

// An expression-bodied closure's body: its child after the parameters.
export function closureExpressionBody(in tree: ExpressionTree, closure: usize): usize {
  let body = tree.nodes.length;
  for (const child of tree.nodes[closure].children) {
    if (tree.nodes[child].kind != ExpressionKind.closureParameterExpression) body = child;
  }
  return body;
}

// Whether an expression awaits or tries, outside the closures inside it.
function treeSuspendsOrTries(in tree: ExpressionTree, index: usize): boolean {
  const kind = tree.nodes[index].kind;
  if (kind == ExpressionKind.closureExpression) return false;
  if (kind == ExpressionKind.awaitExpression || kind == ExpressionKind.tryExpression) return true;
  for (const child of tree.nodes[index].children) {
    if (treeSuspendsOrTries(tree, child)) return true;
  }
  return false;
}

// Whether the general frame holds the body of an async closure that runs as
// one (asyncClosureBodyRunsAsFrame), as generalFrameRejection checks a
// function's: a block's statements, or `return <body>;`.
export function asyncClosureFrameHoldsBody(
  in program: Program, in arena: StatementArena, in tree: ExpressionTree, closure: usize
): boolean {
  if (tree.nodes[closure].labels[2] == "block") {
    for (const statement of tree.nodes[closure].statements) {
      if (!frameStatementIsSupported(program, arena, statement, false, false)) return false;
    }
    return true;
  }
  const body = closureExpressionBody(tree, closure);
  return frameExpressionIsSupported(tree, body) || frameExpressionHoistsAwaits(tree, body);
}

// What keeps the general frame from holding a body, and where it is written.
// `what` is "" when the frame holds the body; `instead` may be "".
export struct FrameRefusal {
  what: String;
  instead: String;
  line: usize;
  column: usize;
  length: usize;
}

function noFrameRefusal(): FrameRefusal {
  return FrameRefusal({ what: "", instead: "", line: 0, column: 0, length: 0 });
}

function frameRefusalAt(in what: String, in instead: String, in node: ExpressionNode, length: usize): FrameRefusal {
  return FrameRefusal({ what: copy what, instead: copy instead, line: node.line, column: node.column, length });
}

// The innermost part of an expression whose awaits cannot run ahead of its
// statement, or the tree's length when they all can.
function unhoistedPart(in tree: ExpressionTree, index: usize): usize {
  if (frameExpressionHoistsAwaits(tree, index)) return tree.nodes.length;
  for (const child of tree.nodes[index].children) {
    const inner = unhoistedPart(tree, child);
    if (inner < tree.nodes.length) return inner;
  }
  return index;
}

// The first await or `task` at or under a node, or the tree's length. The
// operands that may not run come before the one that always does.
function firstSuspension(in tree: ExpressionTree, index: usize): usize {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.closureExpression) return tree.nodes.length;
  if (node.kind == ExpressionKind.awaitExpression || node.kind == ExpressionKind.spawnExpression) return index;
  let step: usize = 0;
  while (step < node.children.length) {
    step = step + 1;
    const inner = firstSuspension(tree, node.children[step % node.children.length]);
    if (inner < tree.nodes.length) return inner;
  }
  return tree.nodes.length;
}

function expressionRefusal(in tree: ExpressionTree, index: usize): FrameRefusal {
  const part = unhoistedPart(tree, index);
  if (part == tree.nodes.length) return noFrameRefusal();
  const node = view tree.nodes[part];
  const awaits = node.kind == ExpressionKind.awaitExpression;
  if (awaits || node.kind == ExpressionKind.spawnExpression) {
    const nested = node.children.length == 1 ? firstSuspension(tree, node.children[0]) : tree.nodes.length;
    if (nested < tree.nodes.length) {
      return frameRefusalAt("an `await` for the function to call", "bind its value to a const first",
        tree.nodes[nested], 5);
    }
    return awaits ? frameRefusalAt("this `await`", "", node, 5) : frameRefusalAt("this `task`", "", node, 4);
  }
  const at = firstSuspension(tree, part);
  if (at == tree.nodes.length) return noFrameRefusal();
  const starts = tree.nodes[at].kind == ExpressionKind.spawnExpression;
  const word = starts ? "a `task`" : "an `await`";
  const length: usize = starts ? 4 : 5;
  if (node.kind == ExpressionKind.conditionalExpression) {
    const what = `${word} inside \`? :\``;
    return frameRefusalAt(what, "use an `if`", tree.nodes[at], length);
  }
  if (node.kind == ExpressionKind.binaryExpression) {
    const what = `${word} beside \`${node.value}\``;
    return frameRefusalAt(what, "use an `if`", tree.nodes[at], length);
  }
  const what = `${word} inside this expression`;
  return frameRefusalAt(what, "give it a statement of its own", tree.nodes[at], length);
}

function optionalExpressionRefusal(in value: Option<ExpressionSyntax>, whole: boolean): FrameRefusal {
  return match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        if (whole && frameExpressionIsSupported(tree, tree.root)) return noFrameRefusal();
        select expressionRefusal(tree, tree.root);
      }
      none => noFrameRefusal();
    }
    none => noFrameRefusal();
  };
}

// The statements an expression holds that run in the frame around it: match
// arms, value branches and scopes.
function collectHeldStatements(in tree: ExpressionTree, index: usize, inout statements: Array<usize>): void {
  if (runsElsewhere(tree.nodes[index].kind)) return;
  for (const statement of tree.nodes[index].statements) { statements.push(statement); }
  for (const child of tree.nodes[index].children) { collectHeldStatements(tree, child, inout statements); }
}

export function collectOptionalHeldStatements(in value: Option<ExpressionSyntax>, inout statements: Array<usize>): void {
  match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => collectHeldStatements(tree, tree.root, inout statements);
      none => {}
    }
    none => {}
  }
}

// The innermost refused statement at or under `index`, and what in it is
// refused. `nested` is as frameStatementIsSupported takes it.
function statementRefusal(
  in program: Program, in arena: StatementArena, index: usize, nested: boolean
): FrameRefusal {
  if (frameStatementIsSupported(program, arena, index, nested, false)) return noFrameRefusal();
  const statement = view arena.nodes[index];
  let held = Array<usize>();
  let scoped = valueScopeStatements(arena, index);
  if (statement.kind == StatementKind.asyncScopeStatement && statement.children.length == 1) {
    for (const child of arena.nodes[statement.children[0]].children) {
      held.push(child);
      scoped.push(child);
    }
  } else {
    for (const child of statement.children) { held.push(child); }
  }
  collectOptionalHeldStatements(statement.expression, inout held);
  collectOptionalHeldStatements(statement.secondExpression, inout held);
  for (const child of held) {
    let direct = false;
    for (const own of scoped) { if (own == child) direct = true; }
    const local = arena.nodes[child].kind == StatementKind.variableStatement || statementRootIsSpawn(arena, child);
    const inner = statementRefusal(program, arena, child, !(direct && local));
    if (inner.what.byteLength > 0) return inner;
  }
  const loops = statement.kind == StatementKind.whileStatement || statement.kind == StatementKind.forStatement
    || statement.kind == StatementKind.forAwaitStatement || statement.kind == StatementKind.forTryAwaitStatement;
  const starts = nested && statementRootIsSpawn(arena, index);
  match (in statement.expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        if (starts) {
          const handed = handedOnRefusal(arena, statement.name);
          if (handed.what.byteLength > 0) return handed;
          return frameRefusalAt("a `task` inside a block", "move the block to a function of its own",
            tree.nodes[tree.root], 4);
        }
        const at = firstSuspension(tree, tree.root);
        if (loops && at < tree.nodes.length) {
          const instead = statement.kind == StatementKind.whileStatement
            ? "await in the body of a `while (true)` and `break`" : "bind its value to a const before the loop";
          return frameRefusalAt("an `await` in the head of a loop", instead, tree.nodes[at], 5);
        }
      }
      none => {}
    }
    none => {}
  }
  const whole = statement.kind != StatementKind.ifStatement && statement.kind != StatementKind.throwStatement;
  const first = optionalExpressionRefusal(statement.expression, whole);
  if (first.what.byteLength > 0) return first;
  const second = optionalExpressionRefusal(statement.secondExpression, false);
  if (second.what.byteLength > 0) return second;
  return FrameRefusal({
    what: "this statement in an async function that waits",
    instead: "",
    line: statement.line,
    column: statement.column,
    length: 1,
  });
}

// What keeps a frame of its own from holding an async closure's body.
export function asyncClosureRefusal(
  in program: Program, in arena: StatementArena, in tree: ExpressionTree, closure: usize
): FrameRefusal {
  if (tree.nodes[closure].labels[2] == "block") {
    for (const statement of tree.nodes[closure].statements) {
      const refusal = statementRefusal(program, arena, statement, false);
      if (refusal.what.byteLength > 0) return refusal;
    }
    return noFrameRefusal();
  }
  return expressionRefusal(tree, closureExpressionBody(tree, closure));
}

// What keeps the general frame from holding this body.
export function generalFrameRejection(
  in program: Program, in declaration: FunctionDeclaration
): FrameRefusal {
  for (const root of declaration.body.roots) {
    const refusal = statementRefusal(program, declaration.body, root, false);
    if (refusal.what.byteLength > 0) return refusal;
  }
  const threadNames = mainPlacementThreadNames(program);
  return taskLocalRefusal(declaration, threadNames);
}

function bodySpawnsFunction(in body: StatementArena, in name: String): boolean {
  for (const statement of body.nodes) {
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          for (const node of tree.nodes) {
            // `task on thread.main f()` spawns `f` too.
            let call = tree.nodes.length;
            if (node.kind == ExpressionKind.spawnExpression && node.children.length == 1) call = node.children[0];
            if (node.kind == ExpressionKind.executorPlacementExpression && node.value == "spawn"
              && node.children.length == 3) call = node.children[2];
            if (call >= tree.nodes.length) continue;
            if (tree.nodes[call].kind != ExpressionKind.callExpression
              || tree.nodes[call].children.length == 0) continue;
            const callee = tree.nodes[call].children[0];
            if (tree.nodes[callee].kind == ExpressionKind.identifierExpression
              && tree.nodes[callee].value == name) return true;
          }
        }
        none => {}
      }
      none => {}
    }
  }
  return false;
}

// `task name(...)` anywhere in this module.
function programSpawnsFunction(in program: Program, in name: String): boolean {
  for (const candidate of program.functions) {
    if (bodySpawnsFunction(candidate.body, name)) return true;
  }
  for (const aggregate of program.aggregates) {
    for (const method of aggregate.methods) {
      if (bodySpawnsFunction(method.body, name)) return true;
    }
  }
  return false;
}

function nameIsLocalBinding(in declaration: FunctionDeclaration, in name: String): boolean {
  for (const parameter of declaration.parameters) {
    if (parameter.name == name) return true;
  }
  for (const statement of declaration.body.nodes) {
    if (statement.kind == StatementKind.variableStatement && statement.name == name) return true;
  }
  return false;
}

// The first use of a task other than to join it, or the tree's length.
export function strayTaskUse(in tree: ExpressionTree, in name: String): usize {
  let index: usize = 0;
  while (index < tree.nodes.length) {
    const use = index;
    index = index + 1;
    if (tree.nodes[use].kind != ExpressionKind.identifierExpression || tree.nodes[use].value != name) continue;
    let joins = false;
    for (const node of tree.nodes) {
      if (node.kind != ExpressionKind.awaitExpression || node.children.length != 1) continue;
      const operand = node.children[0];
      if (operand == use || frameTaskCancelReceiver(tree, operand) == use) joins = true;
    }
    if (!joins) return use;
  }
  return tree.nodes.length;
}

// A spawn's callee is a named function (not a local callable, which other
// tiers own), and a task local is used only by `await t` / `await t.cancel()`:
// its storage is the frame's invocation slot, not a thread-task handle.
// `const t = thread.spawn(...)`: a worker the frame joins like a child.
export function isThreadSpawnCall(in tree: ExpressionTree, index: usize, in threadNames: Array<String>): boolean {
  if (tree.nodes[index].kind != ExpressionKind.callExpression || tree.nodes[index].children.length == 0) return false;
  const callee = tree.nodes[index].children[0];
  if (tree.nodes[callee].kind != ExpressionKind.memberExpression || tree.nodes[callee].value != "spawn"
    || tree.nodes[callee].children.length != 1) return false;
  const namespace = tree.nodes[callee].children[0];
  if (tree.nodes[namespace].kind != ExpressionKind.identifierExpression) return false;
  for (const name of threadNames) {
    if (name == tree.nodes[namespace].value) return true;
  }
  return false;
}

function secondTaskRefusal(in statement: Statement): FrameRefusal {
  return FrameRefusal({
    what: "a second task under one name",
    instead: "give each task its own name",
    line: statement.nameLine,
    column: statement.nameColumn,
    length: statement.name.byteLength,
  });
}

function taskUseRefusal(in use: ExpressionNode): FrameRefusal {
  return frameRefusalAt("using a task other than by awaiting or cancelling it", "", use, use.value.byteLength);
}

// What does more with the task or worker kept in `name` than wait for it.
function handedOnRefusal(in arena: StatementArena, in name: String): FrameRefusal {
  if (name.byteLength == 0) return noFrameRefusal();
  for (const statement of arena.nodes) {
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          const stray = strayTaskUse(tree, name);
          if (stray < tree.nodes.length) return taskUseRefusal(tree.nodes[stray]);
        }
        none => {}
      }
      none => {}
    }
  }
  return noFrameRefusal();
}

// An await of a task the frame did not start: the `thread.spawn` in a block
// that did, or else the await.
function joinRefusal(
  in declaration: FunctionDeclaration, in threadNames: Array<String>, in joined: String,
  in join: ExpressionNode, cancels: boolean
): FrameRefusal {
  for (const statement of declaration.body.nodes) {
    if (statement.kind != StatementKind.variableStatement || statement.name != joined) continue;
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          if (isThreadSpawnCall(tree, tree.root, threadNames)) {
            const handed = handedOnRefusal(declaration.body, joined);
            if (handed.what.byteLength > 0) return handed;
            const callee = tree.nodes[tree.root].children[0];
            const namespace = tree.nodes[callee].children[0];
            return frameRefusalAt("a `thread.spawn` inside a block", "move the block to a function of its own",
              tree.nodes[namespace], tree.nodes[namespace].value.byteLength + 6);
          }
        }
        none => {}
      }
      none => {}
    }
  }
  if (cancels) return frameRefusalAt("awaiting `cancel()` on something this function did not start", "", join, 5);
  return frameRefusalAt("an `await` on a task not kept in the local it was started in", "", join, 5);
}

function taskLocalRefusal(in declaration: FunctionDeclaration, in threadNames: Array<String>): FrameRefusal {
  let tasks = Array<String>();
  // Frame-level statements: roots and the direct statements of unnamed scopes.
  let frameLevel = copy declaration.body.roots;
  for (const statement of declaration.body.nodes) {
    if (statement.kind != StatementKind.asyncScopeStatement || statement.children.length != 1) continue;
    for (const child of declaration.body.nodes[statement.children[0]].children) { frameLevel.push(child); }
  }
  let valueScope: usize = 0;
  while (valueScope < declaration.body.nodes.length) {
    const scopeStatements = valueScopeStatements(declaration.body, valueScope);
    for (const child of scopeStatements) { frameLevel.push(child); }
    valueScope = valueScope + 1;
  }
  const closureOwned = closureOwnedStatements(declaration.body);
  let spawnIndex: usize = 0;
  while (spawnIndex < declaration.body.nodes.length) {
    const statement = view declaration.body.nodes[spawnIndex];
    let root = false;
    for (const candidate of frameLevel) { if (candidate == spawnIndex) root = true; }
    spawnIndex = spawnIndex + 1;
    if (closureOwned[spawnIndex - 1]) continue;
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          // A root worker local is joined like a spawn local.
          if (root && statement.kind == StatementKind.variableStatement
            && isThreadSpawnCall(tree, tree.root, threadNames)) {
            for (const existing of tasks) { if (existing == statement.name) return secondTaskRefusal(statement); }
            tasks.push(copy statement.name);
          }
          if (tree.nodes[tree.root].kind == ExpressionKind.spawnExpression) {
            const call = tree.nodes[tree.root].children[0];
            const callee = tree.nodes[call].children[0];
            if (tree.nodes[callee].kind == ExpressionKind.identifierExpression
              && nameIsLocalBinding(declaration, tree.nodes[callee].value)) {
              return frameRefusalAt("`task` on a function kept in a local or a parameter", "", tree.nodes[tree.root], 4);
            }
            if (statement.kind == StatementKind.variableStatement) {
              if (!root) {
                return frameRefusalAt("a `task` inside a block", "move the block to a function of its own",
                  tree.nodes[tree.root], 4);
              }
              for (const existing of tasks) { if (existing == statement.name) return secondTaskRefusal(statement); }
              tasks.push(copy statement.name);
            } else if (statement.kind != StatementKind.expressionStatement) {
              return frameRefusalAt("a `task` whose handle is not kept in a local", "bind it to a const first",
                tree.nodes[tree.root], 4);
            }
          }
        }
        none => {}
      }
      none => {}
    }
  }
  // `scope.cancel()` joins a scope, not a task local: a named scope's handle,
  // or a local holding a `new` object (a task is never constructed).
  let scopes = Array<String>();
  let scopeIndex: usize = 0;
  for (const statement of declaration.body.nodes) {
    scopeIndex = scopeIndex + 1;
    if (closureOwned[scopeIndex - 1]) continue;
    if (statement.kind == StatementKind.asyncScopeStatement && statement.name.byteLength != 0) {
      scopes.push(copy statement.name);
    }
    if (statement.kind != StatementKind.variableStatement) continue;
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          if (tree.nodes[tree.root].kind == ExpressionKind.newExpression) scopes.push(copy statement.name);
        }
        none => {}
      }
      none => {}
    }
  }
  let joinIndex: usize = 0;
  for (const statement of declaration.body.nodes) {
    joinIndex = joinIndex + 1;
    if (closureOwned[joinIndex - 1]) continue;
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          for (const node of tree.nodes) {
            if (node.kind != ExpressionKind.awaitExpression || node.children.length != 1) continue;
            const operand = node.children[0];
            let joined = "";
            if (tree.nodes[operand].kind == ExpressionKind.identifierExpression) joined = copy tree.nodes[operand].value;
            const receiver = frameTaskCancelReceiver(tree, operand);
            if (receiver < tree.nodes.length) joined = copy tree.nodes[receiver].value;
            if (joined.byteLength == 0) continue;
            let joinsScope = false;
            for (const name of scopes) { if (name == joined) joinsScope = true; }
            if (joinsScope && receiver < tree.nodes.length) continue;
            let known = false;
            for (const task of tasks) { if (task == joined) known = true; }
            if (!known) return joinRefusal(declaration, threadNames, joined, node, receiver < tree.nodes.length);
          }
          for (const task of tasks) {
            const stray = strayTaskUse(tree, task);
            if (stray < tree.nodes.length) return taskUseRefusal(tree.nodes[stray]);
          }
        }
        none => {}
      }
      none => {}
    }
    // An assignment value may join a task (`x = await t`) too.
    match (in statement.secondExpression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          for (const node of tree.nodes) {
            if (node.kind != ExpressionKind.awaitExpression || node.children.length != 1) continue;
            const operand = node.children[0];
            if (tree.nodes[operand].kind != ExpressionKind.identifierExpression) continue;
            let known = false;
            for (const task of tasks) { if (task == tree.nodes[operand].value) known = true; }
            if (!known) return joinRefusal(declaration, threadNames, tree.nodes[operand].value, node, false);
          }
          for (const task of tasks) {
            const stray = strayTaskUse(tree, task);
            if (stray < tree.nodes.length) return taskUseRefusal(tree.nodes[stray]);
          }
        }
        none => {}
      }
      none => {}
    }
  }
  return noFrameRefusal();
}

// A `task f(args)` statement anywhere in the body.
export function functionContainsFrameSpawn(in declaration: FunctionDeclaration): boolean {
  let index: usize = 0;
  while (index < declaration.body.nodes.length) {
    if (statementRootIsSpawn(declaration.body, index)) return true;
    index = index + 1;
  }
  return false;
}

// A `task f()` statement of the function's own (not a closure's): only the
// general frame owns a spawn's slot and joins it, so no shape tier takes it.
export function functionSpawnsTask(in declaration: FunctionDeclaration): boolean {
  const closureOwned = closureOwnedStatements(declaration.body);
  let index: usize = 0;
  while (index < declaration.body.nodes.length) {
    if (!closureOwned[index]) {
      match (in declaration.body.nodes[index].expression) {
        some(syntax) => match (in syntax.tree) {
          some(tree) => {
            const root = view tree.nodes[tree.root];
            if (root.kind == ExpressionKind.spawnExpression
              || (root.kind == ExpressionKind.executorPlacementExpression && root.value == "spawn")) return true;
          }
          none => {}
        }
        none => {}
      }
    }
    index = index + 1;
  }
  return false;
}

// A named `async scope` anywhere in the body: only the general frame owns
// and joins its handle, so this selects it for `main` too.
export function functionContainsNamedScope(in declaration: FunctionDeclaration): boolean {
  const closureOwned = closureOwnedStatements(declaration.body);
  let index: usize = 0;
  while (index < declaration.body.nodes.length) {
    if (!closureOwned[index] && declaration.body.nodes[index].kind == StatementKind.asyncScopeStatement
      && declaration.body.nodes[index].name.byteLength != 0) return true;
    // A value-producing scope needs the frame's join in the same way.
    if (!closureOwned[index] && statementRunsValueScope(declaration.body, index)) return true;
    index = index + 1;
  }
  return false;
}

// A direct `await delay(ms)` statement anywhere in the body. Native `main`
// has no resumable entry outside the general frame, so this selects it.
// `await stream.next()` or `for await`: only the general frame resumes an
// async generator's stream (any `.next()` await counts; a class method named
// `next` also runs there).
// Whether an expression holds a match value that runs ahead of its statement
// as a prelude with operands spilled before it (lowering's
// appendNestedMatchPreludes). `rootRuns` says the statement runs a root match
// itself. The payload of enum constructors from the root is the one inner
// position the shape tiers have always run.
function expressionRunsMatchPrelude(in tree: ExpressionTree, rootRuns: boolean): boolean {
  let payload = tree.root;
  while (tree.nodes[payload].kind == ExpressionKind.callExpression
    && tree.nodes[payload].children.length == 2
    && tree.nodes[tree.nodes[payload].children[0]].kind == ExpressionKind.memberExpression
    && tree.nodes[tree.nodes[payload].children[0]].children.length == 1) {
    payload = tree.nodes[payload].children[1];
  }
  let node: usize = 0;
  while (node < tree.nodes.length) {
    if (tree.nodes[node].kind == ExpressionKind.matchExpression) {
      if (node == tree.root) {
        if (!rootRuns) return true;
      } else if (node != payload) return true;
    }
    node = node + 1;
  }
  return false;
}

// Whether a function runs such a prelude. Only the general frame lays those
// out, so the shape tiers are skipped for it.
export function functionRunsMatchPrelude(in declaration: FunctionDeclaration): boolean {
  const closureOwned = closureOwnedStatements(declaration.body);
  let index: usize = 0;
  while (index < declaration.body.nodes.length) {
    const statement = view declaration.body.nodes[index];
    index = index + 1;
    if (closureOwned[index - 1]) continue;
    const rootRuns = statement.kind == StatementKind.variableStatement
      || statement.kind == StatementKind.returnStatement || statement.kind == StatementKind.matchStatement
      || statement.kind == StatementKind.selectStatement;
    const first = match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => expressionRunsMatchPrelude(tree, rootRuns);
        none => false;
      }
      none => false;
    };
    const second = match (in statement.secondExpression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => expressionRunsMatchPrelude(tree, statement.kind == StatementKind.assignmentStatement);
        none => false;
      }
      none => false;
    };
    if (first || second) return true;
  }
  return false;
}

// Whether what an await or a `task` is given waits itself. Only the general
// frame has a place for what that gives.
export function functionAwaitsInArguments(in declaration: FunctionDeclaration): boolean {
  const closureOwned = closureOwnedStatements(declaration.body);
  let index: usize = 0;
  while (index < declaration.body.nodes.length) {
    const statement = view declaration.body.nodes[index];
    index = index + 1;
    if (closureOwned[index - 1]) continue;
    if (syntaxAwaitsInArguments(statement.expression) || syntaxAwaitsInArguments(statement.secondExpression)) return true;
  }
  return false;
}

function syntaxAwaitsInArguments(in value: Option<ExpressionSyntax>): boolean {
  return match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => treeAwaitsInArguments(tree, tree.root, false);
      none => false;
    }
    none => false;
  };
}

function treeAwaitsInArguments(in tree: ExpressionTree, index: usize, inside: boolean): boolean {
  const kind = tree.nodes[index].kind;
  if (kind == ExpressionKind.closureExpression) return false;
  if (inside && (kind == ExpressionKind.awaitExpression || kind == ExpressionKind.asyncScopeExpression)) return true;
  const awaits = kind == ExpressionKind.awaitExpression || kind == ExpressionKind.spawnExpression;
  for (const child of tree.nodes[index].children) {
    if (treeAwaitsInArguments(tree, child, inside || awaits)) return true;
  }
  return false;
}

export function functionAwaitsStreamStep(in declaration: FunctionDeclaration): boolean {
  if (!declaration.asynchronous) return false;
  for (const statement of declaration.body.nodes) {
    if (statement.kind == StatementKind.forAwaitStatement
      || statement.kind == StatementKind.forTryAwaitStatement) return true;
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => {
          for (const node of tree.nodes) {
            if (node.kind != ExpressionKind.awaitExpression || node.children.length != 1) continue;
            const call = view tree.nodes[node.children[0]];
            if (call.kind != ExpressionKind.callExpression || call.children.length != 1) continue;
            const callee = view tree.nodes[call.children[0]];
            if (callee.kind == ExpressionKind.memberExpression && callee.value == "next") return true;
          }
        }
        none => {}
      }
      none => {}
    }
  }
  return false;
}

export function functionContainsFrameDelay(
  in program: Program, in declaration: FunctionDeclaration
): boolean {
  let index: usize = 0;
  while (index < declaration.body.nodes.length) {
    if (isFrameDelay(program, declaration.body, index)) return true;
    index = index + 1;
  }
  return false;
}
