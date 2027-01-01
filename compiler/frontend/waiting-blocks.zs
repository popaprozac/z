// An async function keeps what it waits for in the slots of its frame, and an
// `async scope` has slots of its own that it empties before it ends. So what a
// function starts in a block, and what it awaits in an operand that may not
// run, is given a scope here, after checking and before lowering:
//
// - a block that starts a worker or a task holds its statements in one, and
//   waits for them at its end;
// - `a || await b()` runs as `a || async scope { select await b(); }`, and so
//   do `&&` and the branches of `? :`.
//
// A `while` that awaits in its head asks inside the loop instead, and a
// `return` of a wait that gives nothing returns after it.
//
// native-lowerability.zs keeps the scopes only where the frame then holds the
// body.
import {
  asyncClosureBodyRunsAsFrame, asyncClosureFrameHoldsBody, collectOptionalHeldStatements, frameTreeContainsAwait,
  isLazyOperator, isThreadSpawnCall, mainPlacementThreadNames, runsElsewhere, strayTaskUse, subtreeOf,
} from "./async-yield-shape.zs";
import {
  ExpressionKind, ExpressionNode, ExpressionSyntax, ExpressionTree, FunctionDeclaration, ObjectBinding, Program,
  Statement, StatementArena, StatementKind, TypeReference,
} from "./parser.zs";

export function holdsAsyncClosure(in body: StatementArena): boolean {
  for (const statement of body.nodes) {
    if (valueHoldsAsyncClosure(statement.expression) || valueHoldsAsyncClosure(statement.secondExpression)) return true;
  }
  return false;
}

function valueHoldsAsyncClosure(in value: Option<ExpressionSyntax>): boolean {
  match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        let index: usize = 0;
        while (index < tree.nodes.length) {
          if (tree.nodes[index].kind == ExpressionKind.closureExpression
            && asyncClosureBodyRunsAsFrame(tree, index)) return true;
          index = index + 1;
        }
      }
      none => {}
    }
    none => {}
  }
  return false;
}

// Gives the bodies of async closures their scopes. A worker lowering does not
// lift, one of `unlifted`, may block its own thread and stays as it is.
export function scopeAsyncClosures(in program: Program, inout body: StatementArena, in unlifted: Array<usize>): boolean {
  const threadNames = mainPlacementThreadNames(program);
  let changed = false;
  const count = body.nodes.length;
  let index: usize = 0;
  while (index < count) {
    if (valueHoldsAsyncClosure(body.nodes[index].expression)) {
      const value = copy body.nodes[index].expression;
      if (scopeClosuresIn(program, inout body, value, threadNames, unlifted)) changed = true;
    }
    if (valueHoldsAsyncClosure(body.nodes[index].secondExpression)) {
      const value = copy body.nodes[index].secondExpression;
      if (scopeClosuresIn(program, inout body, value, threadNames, unlifted)) changed = true;
    }
    index = index + 1;
  }
  return changed;
}

function scopeClosuresIn(
  in program: Program, inout body: StatementArena, in value: Option<ExpressionSyntax>, in threadNames: Array<String>,
  in unlifted: Array<usize>
): boolean {
  let changed = false;
  match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        let index: usize = 0;
        while (index < tree.nodes.length) {
          const closure = index;
          index = index + 1;
          if (tree.nodes[closure].kind != ExpressionKind.closureExpression
            || !asyncClosureBodyRunsAsFrame(tree, closure)) continue;
          let stays = false;
          for (const offset of unlifted) { if (offset == tree.nodes[closure].offset) stays = true; }
          if (stays) continue;
          let statements = copy body;
          if (!scopeStatements(inout statements, tree.nodes[closure].statements, threadNames)) continue;
          if (!asyncClosureFrameHoldsBody(program, statements, tree, closure)) continue;
          body = statements;
          changed = true;
        }
      }
      none => {}
    }
    none => {}
  }
  return changed;
}

// Writes the scopes into the statements at and under `roots`, which have the
// frame's own slots. True when it changed any.
export function scopeStatements(inout arena: StatementArena, in roots: Array<usize>, in threadNames: Array<String>): boolean {
  let changed = false;
  let pending = copy roots;
  let cursor: usize = 0;
  while (cursor < pending.length) {
    const index = pending[cursor];
    cursor = cursor + 1;
    const kind = arena.nodes[index].kind;
    if (kind == StatementKind.whileStatement && arena.nodes[index].dispatchLine == 0
      && arena.nodes[index].children.length == 1 && valueAwaits(arena.nodes[index].expression)) {
      askInsideLoop(inout arena, index);
      changed = true;
    }
    let added = Array<Statement>();
    const first = scopedOperands(arena.nodes[index].expression, arena.nodes.length, inout added);
    const second = scopedOperands(arena.nodes[index].secondExpression, arena.nodes.length, inout added);
    match (first) {
      some(syntax) => arena.nodes[index].expression = Option.some(syntax);
      none => {}
    }
    match (second) {
      some(syntax) => arena.nodes[index].secondExpression = Option.some(syntax);
      none => {}
    }
    if (added.length > 0) changed = true;
    for (const statement of added) { arena.nodes.push(copy statement); }
    const given = copy arena.nodes[index].expression;
    match (scopedValueBlocks(inout arena, given, threadNames)) {
      some(syntax) => { arena.nodes[index].expression = Option.some(syntax); changed = true; }
      none => {}
    }
    const secondGiven = copy arena.nodes[index].secondExpression;
    match (scopedValueBlocks(inout arena, secondGiven, threadNames)) {
      some(syntax) => { arena.nodes[index].secondExpression = Option.some(syntax); changed = true; }
      none => {}
    }
    if (kind == StatementKind.blockStatement && startsWork(arena, arena.nodes[index].children, threadNames)) {
      const children = copy arena.nodes[index].children;
      const around = scopeAround(inout arena, children, index);
      arena.nodes[index].children = Array<usize>(around);
      changed = true;
    }
    if (kind == StatementKind.asyncScopeStatement && arena.nodes[index].children.length == 1) {
      // Its block is the scope's own.
      const block = arena.nodes[index].children[0];
      for (const child of arena.nodes[block].children) { pending.push(child); }
    } else {
      for (const child of arena.nodes[index].children) { pending.push(child); }
    }
    collectOptionalHeldStatements(arena.nodes[index].expression, inout pending);
    collectOptionalHeldStatements(arena.nodes[index].secondExpression, inout pending);
  }
  return changed;
}

function valueAwaits(in value: Option<ExpressionSyntax>): boolean {
  return match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => frameTreeContainsAwait(tree, tree.root);
      none => false;
    }
    none => false;
  };
}

function startsWork(in arena: StatementArena, in statements: Array<usize>, in threadNames: Array<String>): boolean {
  return startedWork(arena, statements, threadNames) < arena.nodes.length;
}

// The first statement of a block that starts a worker or a task that only this
// block and what is in it wait for, or the arena's length. One that is handed
// on, or kept elsewhere, outlives the block.
export function startedWork(in arena: StatementArena, in statements: Array<usize>, in threadNames: Array<String>): usize {
  let first = arena.nodes.length;
  for (const index of statements) {
    const statement = view arena.nodes[index];
    if (statement.kind != StatementKind.variableStatement && statement.kind != StatementKind.expressionStatement) continue;
    const spawned = match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => tree.nodes[tree.root].kind == ExpressionKind.spawnExpression
          || isThreadSpawnCall(tree, tree.root, threadNames);
        none => false;
      }
      none => false;
    };
    if (!spawned) continue;
    if (statement.kind == StatementKind.variableStatement && !onlyJoined(arena, statement.name)) return arena.nodes.length;
    if (first == arena.nodes.length) first = index;
  }
  return first;
}

function onlyJoined(in arena: StatementArena, in name: String): boolean {
  for (const statement of arena.nodes) {
    if (!valueOnlyJoins(statement.expression, name) || !valueOnlyJoins(statement.secondExpression, name)) return false;
  }
  return true;
}

function valueOnlyJoins(in value: Option<ExpressionSyntax>, in name: String): boolean {
  return match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => strayTaskUse(tree, name) == tree.nodes.length;
      none => true;
    }
    none => true;
  };
}

// `async scope { statements }`, placed where the statement at `index` is.
function scopeAround(inout arena: StatementArena, in statements: Array<usize>, index: usize): usize {
  let block = statementAt(StatementKind.blockStatement, arena.nodes[index]);
  block.children = copy statements;
  let around = statementAt(StatementKind.asyncScopeStatement, arena.nodes[index]);
  around.children.push(arena.nodes.length);
  arena.nodes.push(block);
  arena.nodes.push(around);
  return arena.nodes.length - 1;
}

// The value with its awaits in scopes, or none when it needs none. An await
// that may not run gets one, and so does every await written before a scope:
// scopes run ahead of the other awaits of a statement. Each scope's `select`
// goes into `added`; the arena gets them from `firstStatement` on.
function scopedOperands(
  in value: Option<ExpressionSyntax>, firstStatement: usize, inout added: Array<Statement>
): Option<ExpressionSyntax> {
  let syntax = match (in value) {
    some(found) => copy found;
    none => return Option<ExpressionSyntax>.none;
  };
  let tree = match (in syntax.tree) {
    some(found) => copy found;
    none => return Option<ExpressionSyntax>.none;
  };
  if (!frameTreeContainsAwait(tree, tree.root)) return Option<ExpressionSyntax>.none;
  let sites = Array<AwaitSite>();
  let lastScope: usize = 0;
  collectAwaitSites(tree, tree.root, false, inout sites, inout lastScope);
  let changed = false;
  for (const site of sites) {
    const operand = tree.nodes[site.parent].children[site.position];
    const offset = tree.nodes[operand].offset;
    if (site.key == "await" && !site.lazy && offset >= lastScope) continue;
    const line = tree.nodes[operand].line;
    const column = tree.nodes[operand].column;
    let chosen = statementAtPlace(StatementKind.selectStatement, offset, line, column);
    chosen.expression = Option.some(ExpressionSyntax({ tokens: "", assignment: false,
      tree: Option.some(subtreeOf(tree, operand)), offset, line, column }));
    added.push(chosen);
    tree.nodes[site.parent].children[site.position] = tree.nodes.length;
    tree.nodes.push(scopeOf(firstStatement + added.length - 1, site.key, offset, line, column,
      tree.nodes[operand].number));
    changed = true;
  }
  if (!changed) return Option<ExpressionSyntax>.none;
  syntax.tree = Option.some(subtreeOf(tree, tree.root));
  return Option.some(syntax);
}

// A node whose value is a scope that `statement` leaves with its `select`.
// It has the `number` of the expression it stands for, whose type it has.
function scopeOf(
  statement: usize, in key: String, offset: usize, line: usize, column: usize, number: usize
): ExpressionNode {
  return ExpressionNode({
    kind: ExpressionKind.asyncScopeExpression,
    value: "",
    optionalAccess: false,
    children: Array<usize>(),
    statements: Array<usize>(statement),
    labels: Array<String>(copy key),
    typeReferences: Array<TypeReference>(),
    offset,
    line,
    column,
    number,
  });
}

// An operand to give a scope: the child `position` of `parent`.
struct AwaitSite {
  parent: usize;
  position: usize;
  // "branch" for an operand that may not run, "await" for an await.
  key: String;
  // In an operator with an operand that may not run.
  lazy: boolean;
}

// The operands and awaits under `index` that run in the statement's own
// frame, and the offset of the last one that is or gets a scope.
function collectAwaitSites(
  in tree: ExpressionTree, index: usize, inOperator: boolean, inout sites: Array<AwaitSite>, inout lastScope: usize
): void {
  const node = view tree.nodes[index];
  if (runsElsewhere(node.kind)) return;
  const skips = isLazyOperator(node) && frameTreeContainsAwait(tree, index);
  const lazy = inOperator || skips;
  let position: usize = 0;
  for (const child of node.children) {
    const scoped = startsWithScope(tree, child);
    if (scoped && tree.nodes[child].offset > lastScope) lastScope = tree.nodes[child].offset;
    if (skips && position > 0 && !scoped && frameTreeContainsAwait(tree, child)) {
      if (tree.nodes[child].offset > lastScope) lastScope = tree.nodes[child].offset;
      sites.push(AwaitSite({ parent: index, position, key: "branch", lazy }));
    } else if (awaitsHere(tree, child) && !isAttempt(node.kind)) {
      // What the await is given runs before it, and so gets its scope first.
      collectAwaitSites(tree, child, false, inout sites, inout lastScope);
      if (lazy && tree.nodes[child].offset > lastScope) lastScope = tree.nodes[child].offset;
      sites.push(AwaitSite({ parent: index, position, key: "await", lazy }));
    } else {
      collectAwaitSites(tree, child, lazy, inout sites, inout lastScope);
    }
    position = position + 1;
  }
}

function isAttempt(kind: ExpressionKind): boolean {
  return kind == ExpressionKind.tryExpression || kind == ExpressionKind.attemptExpression;
}

// `await f()`, `try await f()`, or `attempt await f()`.
function awaitsHere(in tree: ExpressionTree, index: usize): boolean {
  if (tree.nodes[index].kind == ExpressionKind.awaitExpression) return true;
  return isAttempt(tree.nodes[index].kind) && tree.nodes[index].children.length == 1
    && tree.nodes[tree.nodes[index].children[0]].kind == ExpressionKind.awaitExpression;
}

// The value with a scope in every block that starts work and gives a value
// with its last `select`: a match arm's, or a branch's of a value `if`. The
// `select` then leaves that scope, whose value the block gives. None when no
// block of the expression's own needs one.
function scopedValueBlocks(
  inout arena: StatementArena, in value: Option<ExpressionSyntax>, in threadNames: Array<String>
): Option<ExpressionSyntax> {
  let syntax = match (in value) {
    some(found) => copy found;
    none => return Option<ExpressionSyntax>.none;
  };
  let tree = match (in syntax.tree) {
    some(found) => copy found;
    none => return Option<ExpressionSyntax>.none;
  };
  let changed = false;
  let index: usize = 0;
  while (index < tree.nodes.length) {
    const kind = tree.nodes[index].kind;
    if (kind == ExpressionKind.valueBlockExpression && givesFromWork(arena, tree.nodes[index].statements, threadNames)) {
      const statements = copy tree.nodes[index].statements;
      const chosen = selectFromScope(inout arena, statements);
      tree.nodes[index].statements = Array<usize>(chosen);
      changed = true;
    }
    if (kind == ExpressionKind.matchArmExpression && tree.nodes[index].statements.length == 1) {
      const body = tree.nodes[index].statements[0];
      if (arena.nodes[body].kind == StatementKind.blockStatement
        && givesFromWork(arena, arena.nodes[body].children, threadNames)) {
        const statements = copy arena.nodes[body].children;
        const chosen = selectFromScope(inout arena, statements);
        arena.nodes[body].children = Array<usize>(chosen);
        changed = true;
      }
    }
    index = index + 1;
  }
  if (!changed) return Option<ExpressionSyntax>.none;
  syntax.tree = Option.some(tree);
  return Option.some(syntax);
}

function givesFromWork(in arena: StatementArena, in statements: Array<usize>, in threadNames: Array<String>): boolean {
  if (statements.length == 0) return false;
  return arena.nodes[statements[statements.length - 1]].kind == StatementKind.selectStatement
    && startsWork(arena, statements, threadNames);
}

function valueNumber(in value: Option<ExpressionSyntax>): usize {
  return match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => tree.nodes[tree.root].number;
      none => 0;
    }
    none => 0;
  };
}

// `select async scope { statements };`, where the last of the statements is.
function selectFromScope(inout arena: StatementArena, in statements: Array<usize>): usize {
  let chosen = statementAt(StatementKind.selectStatement, arena.nodes[statements[statements.length - 1]]);
  let given = scopeOf(statements[0], "select", chosen.offset, chosen.line, chosen.column,
    valueNumber(arena.nodes[statements[statements.length - 1]].expression));
  given.statements = copy statements;
  let nodes = Array<ExpressionNode>();
  nodes.push(given);
  chosen.expression = Option.some(ExpressionSyntax({ tokens: "", assignment: false,
    tree: Option.some(ExpressionTree({ nodes, root: 0 })),
    offset: chosen.offset, line: chosen.line, column: chosen.column }));
  arena.nodes.push(chosen);
  return arena.nodes.length - 1;
}

// A scope's value is kept under its offset, which an operand that begins with
// a scope shares.
function startsWithScope(in tree: ExpressionTree, operand: usize): boolean {
  if (tree.nodes[operand].kind == ExpressionKind.asyncScopeExpression) return true;
  for (const child of tree.nodes[operand].children) {
    if (tree.nodes[child].offset == tree.nodes[operand].offset && startsWithScope(tree, child)) return true;
  }
  return false;
}

// `while (condition) { ... }` as
// `while (true) { if (condition) {} else { break; } ... }`, for a condition
// that has to run as a statement of its own on each pass.
export function askInsideLoop(inout arena: StatementArena, index: usize): void {
  const asked = arena.nodes.length;
  let ask = statementAt(StatementKind.ifStatement, arena.nodes[index]);
  ask.expression = copy arena.nodes[index].expression;
  ask.children.push(asked + 1);
  ask.children.push(asked + 2);
  const enter = statementAt(StatementKind.blockStatement, arena.nodes[index]);
  let leave = statementAt(StatementKind.blockStatement, arena.nodes[index]);
  leave.children.push(asked + 3);
  const stop = statementAt(StatementKind.breakStatement, arena.nodes[index]);
  const always = alwaysTrue(arena.nodes[index]);
  arena.nodes.push(ask);
  arena.nodes.push(enter);
  arena.nodes.push(leave);
  arena.nodes.push(stop);
  arena.nodes[index].expression = Option.some(always);
  const body = arena.nodes[index].children[0];
  let children = Array<usize>();
  children.push(asked);
  for (const child of arena.nodes[body].children) {
    children.push(child);
  }
  arena.nodes[body].children = children;
}

// `return await delay(1);` as `{ await delay(1); return; }`.
export function returnAfterWait(inout arena: StatementArena, index: usize): void {
  let wait = copy arena.nodes[index];
  wait.kind = StatementKind.expressionStatement;
  let block = statementAt(StatementKind.blockStatement, wait);
  const end = statementAt(StatementKind.returnStatement, wait);
  block.children.push(arena.nodes.length);
  block.children.push(arena.nodes.length + 1);
  arena.nodes.push(wait);
  arena.nodes.push(end);
  arena.nodes[index] = block;
}

function statementAt(kind: StatementKind, in place: Statement): Statement {
  return statementAtPlace(kind, place.offset, place.line, place.column);
}

function statementAtPlace(kind: StatementKind, offset: usize, line: usize, column: usize): Statement {
  return Statement({
    kind,
    mutableBinding: false,
    name: "",
    nameOffset: 0,
    nameLine: 0,
    nameColumn: 0,
    typeAnnotation: Option<TypeReference>.none,
    expression: Option<ExpressionSyntax>.none,
    secondExpression: Option<ExpressionSyntax>.none,
    objectBindings: Array<ObjectBinding>(),
    children: Array<usize>(),
    offset,
    line,
    column,
  });
}

function alwaysTrue(in loop: Statement): ExpressionSyntax {
  let nodes = Array<ExpressionNode>();
  nodes.push(ExpressionNode({
    kind: ExpressionKind.booleanExpression,
    value: "true",
    optionalAccess: false,
    children: Array<usize>(),
    statements: Array<usize>(),
    labels: Array<String>(),
    typeReferences: Array<TypeReference>(),
    offset: loop.offset,
    line: loop.line,
    column: loop.column,
  }));
  return ExpressionSyntax({
    tokens: "true",
    assignment: false,
    tree: Option.some(ExpressionTree({ nodes, root: 0 })),
    offset: loop.offset,
    line: loop.line,
    column: loop.column,
  });
}
