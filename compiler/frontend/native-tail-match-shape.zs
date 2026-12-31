// The async function shapes that run without the general frame. Acceptance and
// lowering both ask here, so that a function is only accepted as a shape that
// lowering gives it.
import { isFrameSchedulerYield } from "./async-yield-shape.zs";
import {
  ExpressionKind, ExpressionTree, FunctionDeclaration, Program, StatementArena, StatementKind,
} from "./parser.zs";

export function expressionTreeContainsSuspension(
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize
): boolean {
  if (
    tree.nodes[index].kind == ExpressionKind.awaitExpression
    || tree.nodes[index].kind
      == ExpressionKind.executorPlacementExpression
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

export function statementContainsSuspension(
  in arena: StatementArena,
  index: usize
): boolean {
  if (
    arena.nodes[index].kind == StatementKind.asyncScopeStatement
    || arena.nodes[index].kind == StatementKind.forAwaitStatement
    || arena.nodes[index].kind == StatementKind.forTryAwaitStatement
  ) return true;
  match (in arena.nodes[index].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const root = tree.root;
        if (expressionTreeContainsSuspension(arena, tree, root)) return true;
      }
      none => {}
    }
    none => {}
  }
  match (in arena.nodes[index].secondExpression) {
    some(syntax) => match (in syntax.tree) {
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

export function functionContainsSuspension(
  in declaration: FunctionDeclaration
): boolean {
  for (const root of declaration.body.roots) {
    if (statementContainsSuspension(declaration.body, root)) return true;
  }
  return false;
}

export function expressionTreeContainsTry(
  in tree: ExpressionTree,
  index: usize
): boolean {
  if (tree.nodes[index].kind == ExpressionKind.tryExpression) return true;
  if (tree.nodes[index].kind == ExpressionKind.closureExpression) return false;
  for (const child of tree.nodes[index].children) {
    if (expressionTreeContainsTry(tree, child)) return true;
  }
  return false;
}

export function statementContainsNestedLoopOrMatch(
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

function statementContainsLexicalFrameLocal(in arena: StatementArena, index: usize): boolean {
  const kind = arena.nodes[index].kind;
  if (kind == StatementKind.variableStatement || kind == StatementKind.destructureStatement) return true;
  for (const child of arena.nodes[index].children) {
    if (statementContainsLexicalFrameLocal(arena, child)) return true;
  }
  return false;
}

// These arms already lower to ordinary returns. Recognize that same value
// destination before lowering instead of requiring redundant source `return`s.
// None means the suspension needs a broader continuation, not zero awaits.
function terminalAwaitCount(in arena: StatementArena, index: usize, propagating: boolean): Option<usize> {
  if (!statementContainsSuspension(arena, index)) return Option.some(0);
  const statement = view arena.nodes[index];
  if (statement.kind == StatementKind.blockStatement) {
    if (statement.children.length != 1) return Option<usize>.none;
    return terminalAwaitCount(arena, statement.children[0], propagating);
  }
  if (statement.kind != StatementKind.returnStatement
    && statement.kind != StatementKind.expressionStatement
    && statement.kind != StatementKind.selectStatement
    && statement.kind != StatementKind.matchStatement) return Option<usize>.none;
  return match (in statement.expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const root = tree.root;
        select terminalTreeAwaitCount(arena, tree, root, propagating);
      }
      none => Option<usize>.none;
    }
    none => Option<usize>.none;
  };
}

function terminalTreeAwaitCount(in arena: StatementArena, in tree: ExpressionTree, index: usize, propagating: boolean): Option<usize> {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.matchExpression) {
    if (node.value == "in" || node.children.length < 2) return Option<usize>.none;
    if (expressionTreeContainsSuspension(arena, tree, node.children[0])) return Option<usize>.none;
    let total: usize = 0;
    let position: usize = 1;
    while (position < node.children.length) {
      const arm = view tree.nodes[node.children[position]];
      if (arm.statements.length != 1 || arm.children.length > 1) return Option<usize>.none;
      if (arm.children.length == 1 && tree.nodes[arm.children[0]].kind != ExpressionKind.matchBindingExpression) return Option<usize>.none;
      const body = arm.statements[0];
      const count = match (terminalAwaitCount(arena, body, propagating)) {
        some(count) => count;
        none => return Option<usize>.none;
      };
      total = total + count;
      position = position + 1;
    }
    return Option.some(total);
  }
  let awaited = index;
  if (propagating && node.kind != ExpressionKind.tryExpression) return Option<usize>.none;
  if (node.kind == ExpressionKind.tryExpression && node.children.length == 1) awaited = node.children[0];
  if (tree.nodes[awaited].kind != ExpressionKind.awaitExpression || tree.nodes[awaited].children.length != 1) return Option<usize>.none;
  const call = view tree.nodes[tree.nodes[awaited].children[0]];
  if (call.kind != ExpressionKind.callExpression || call.children.length == 0) return Option<usize>.none;
  const callee = view tree.nodes[call.children[0]];
  if (callee.kind != ExpressionKind.identifierExpression && callee.kind != ExpressionKind.memberExpression) return Option<usize>.none;
  for (const child of call.children) {
    if (expressionTreeContainsSuspension(arena, tree, child)) return Option<usize>.none;
  }
  return Option.some(1);
}

export function functionUsesReturnedMatchTailAwait(in declaration: FunctionDeclaration): boolean {
  if (declaration.body.roots.length != 1) return false;
  const statementRoot = declaration.body.roots[0];
  if (declaration.body.nodes[statementRoot].kind != StatementKind.returnStatement) return false;
  const propagating = match (in declaration.errorType) { some(_) => true; none => false; };
  return match (in declaration.body.nodes[statementRoot].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        const root = tree.root;
        if (tree.nodes[root].kind != ExpressionKind.matchExpression) return false;
        select match (terminalTreeAwaitCount(declaration.body, tree, root, propagating)) {
          some(count) => count == 1;
          none => false;
        };
      }
      none => false;
    }
    none => false;
  };
}

export function functionUsesFirstTierSchedulerYield(
  in program: Program,
  in declaration: FunctionDeclaration
): boolean {
  if (declaration.body.roots.length < 2) return false;
  const firstRoot = declaration.body.roots[0];
  if (!isFrameSchedulerYield(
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
          tree.nodes[awaitRoot].kind == ExpressionKind.tryExpression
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
        if (expressionTreeContainsTry(tree, operation)) return false;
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

export function functionUsesFirstTierTailAwait(
  in declaration: FunctionDeclaration
): boolean {
  if (declaration.body.roots.length != 1) return false;
  const root = declaration.body.roots[0];
  return statementIsFirstTierTailAwait(
    declaration.body,
    root
  );
}

export function functionUsesFirstTierPrefixedTailAwait(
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

export function statementFirstTierTailAwaitCount(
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

export function functionUsesFirstTierMatchedTailAwait(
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

export function functionUsesFirstTierBranchedTailAwait(
  in declaration: FunctionDeclaration
): boolean {
  if (declaration.body.roots.length < 2) return false;
  let awaitCount: usize = 0;
  for (const root of declaration.body.roots) {
    // A branched tail call may be preceded or separated by ordinary
    // synchronous work. The tail dispatcher already preserves those roots
    // in its owned frame; only roots that actually suspend need the stricter
    // terminal-if/return shape below.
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

export function statementIsFirstTierAwaitLocal(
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
        // `attempt await` keeps the child's Result as the local value. No
        // propagation rewrite is required; the linear task frame receives
        // and owns the complete Result after the child finishes.
        if (
          tree.nodes[root].kind == ExpressionKind.attemptExpression
          && tree.nodes[root].children.length == 1
        ) root = tree.nodes[root].children[0];
        if (
          tree.nodes[root].kind != ExpressionKind.awaitExpression
          || tree.nodes[root].children.length != 1
        ) return false;
        const operation = tree.nodes[root].children[0];
        // A started Task<T, E> is itself awaitable. Recognize a local task
        // binding alongside a direct async call so an ordinary async function
        // or method can start native work, retain its frame, and join it later.
        if (
          tree.nodes[operation].kind == ExpressionKind.identifierExpression
          || tree.nodes[operation].kind == ExpressionKind.memberExpression
        ) return true;
        if (
          tree.nodes[operation].kind != ExpressionKind.callExpression
          || tree.nodes[operation].children.length == 0
        ) return false;
        // As for a tail await, a `try` among the operands needs the frame.
        if (expressionTreeContainsTry(tree, operation)) return false;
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

// One awaited local. `joins` are the root statements that only wait for a
// worker, a task or a scope to end: telling one takes the caller's types.
export function functionUsesFirstTierLinearAwait(
  in declaration: FunctionDeclaration,
  in joins: Array<usize>
): boolean {
  if (declaration.body.roots.length < 2) return false;
  let awaitCount: usize = 0;
  for (const root of declaration.body.roots) {
    if (!statementContainsSuspension(declaration.body, root)) continue;
    let joined = false;
    for (const join of joins) {
      if (join == root) joined = true;
    }
    if (awaitCount == 1 && joined) continue;
    // An early terminal await chooses the parent's final result. It does not
    // initialize the later awaited local or resume through that continuation.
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

// The call that `await` of a placement makes on another executor.
export function placedAwaitCall(in tree: ExpressionTree, placement: usize): Option<usize> {
  if (
    tree.nodes[placement].kind != ExpressionKind.executorPlacementExpression
    || tree.nodes[placement].value != "await"
    || tree.nodes[placement].labels.length < 3
    || tree.nodes[placement].labels[2] != "call"
    || tree.nodes[placement].children.length != 3
  ) return Option<usize>.none;
  const operation = tree.nodes[placement].children[2];
  if (
    tree.nodes[operation].kind != ExpressionKind.callExpression
    || tree.nodes[operation].children.length == 0
  ) return Option<usize>.none;
  return Option.some(operation);
}

// Whether a call names a function, or a method unless `functionsOnly`.
function callNamesTarget(in tree: ExpressionTree, call: usize, functionsOnly: boolean): boolean {
  const callee = tree.nodes[call].children[0];
  return tree.nodes[callee].kind == ExpressionKind.identifierExpression
    || (!functionsOnly && tree.nodes[callee].kind == ExpressionKind.memberExpression);
}

export function functionUsesFirstTierPlacedTailAwait(
  in declaration: FunctionDeclaration,
  functionsOnly: boolean
): boolean {
  if (declaration.body.roots.length != 1) return false;
  const root = declaration.body.roots[0];
  if (
    declaration.body.nodes[root].kind != StatementKind.returnStatement
  ) return false;
  return match (in declaration.body.nodes[root].expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => match (placedAwaitCall(tree, tree.root)) {
        some(call) => callNamesTarget(tree, call, functionsOnly);
        none => false;
      }
      none => false;
    }
    none => false;
  };
}

export function statementIsFirstTierPlacedAwaitLocal(
  in arena: StatementArena,
  index: usize,
  functionsOnly: boolean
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
        const call = match (placedAwaitCall(tree, placement)) {
          some(found) => found;
          none => return false;
        };
        for (const child of tree.nodes[placement].children) {
          if (expressionTreeContainsSuspension(arena, tree, child)) return false;
        }
        select callNamesTarget(tree, call, functionsOnly);
      }
      none => false;
    }
    none => false;
  };
}

export function functionUsesFirstTierPlacedLinearAwait(
  in declaration: FunctionDeclaration,
  functionsOnly: boolean
): boolean {
  if (declaration.body.roots.length < 2) return false;
  let awaitCount: usize = 0;
  for (const root of declaration.body.roots) {
    if (statementIsFirstTierPlacedAwaitLocal(declaration.body, root, functionsOnly)) {
      awaitCount = awaitCount + 1;
      continue;
    }
    if (statementContainsSuspension(declaration.body, root)) return false;
  }
  return awaitCount == 1;
}

export function functionUsesFirstTierDoubleAwait(
  in declaration: FunctionDeclaration
): boolean {
  if (declaration.body.roots.length < 3) return false;
  let awaitCount: usize = 0;
  for (const root of declaration.body.roots) {
    if (!statementContainsSuspension(declaration.body, root)) continue;
    if (
      !statementIsFirstTierAwaitLocal(declaration.body, root)
      && !statementIsFirstTierPlacedAwaitLocal(declaration.body, root, true)
    ) return false;
    awaitCount = awaitCount + 1;
  }
  return awaitCount == 2;
}
