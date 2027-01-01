// A function that waits keeps its locals in a frame, each in a field with the
// local's own name. Where such a function declares a name again, the later
// local gets a spelling of its own here, `name__2`, before lowering reads the
// syntax. The checker recorded which declaration each use of a name means.
import {
  DeinitDeclaration, ExpressionKind, ExpressionSyntax, Parameter, StatementArena, StatementKind,
} from "./parser.zs";
import { ParsedModule, moduleSymbolIndex } from "./module-symbols.zs";
import {
  ModuleGraph, ModuleResolveError, ModuleResolveErrorKind, ResolvedModule, codedModuleResolutionError,
} from "./semantic-model.zs";
import { decimalLabel } from "./module-resolver.zs";
import { nativeIdentifierByte } from "./foreign-contracts.zs";
import { Map, Set } from "std/collections";

// A local declared under a name its function already used.
export struct RespelledLocal {
  written: String;
  spelling: String;
  // Where its name is declared.
  offset: usize;
}

struct RespelledLocals {
  locals: Array<RespelledLocal>;
  // The index in `locals`, by offset.
  indices: Map<usize, usize>;
}

// The names a body declares, and where.
struct DeclaredNames {
  names: Array<String>;
  offsets: Array<usize>;
  // Those of parameters, which keep theirs.
  parameters: Array<String>;
}

export function respellRepeatedLocals(
  inout modules: Array<ParsedModule>,
  inout graph: ModuleGraph
): Array<RespelledLocal> throws ModuleResolveError {
  let every = Array<RespelledLocal>();
  const noParameters = Array<Parameter>();
  let moduleIndex: usize = 0;
  while (moduleIndex < modules.length && moduleIndex < graph.modules.length) {
    let found = RespelledLocals({ locals: Array<RespelledLocal>(), indices: Map<usize, usize>() });
    const path = copy modules[moduleIndex].path;
    let index: usize = 0;
    while (index < modules[moduleIndex].program.functions.length) {
      if (findRepeatedLocals(modules[moduleIndex].program.functions[index].asynchronous,
        modules[moduleIndex].program.functions[index].parameters,
        modules[moduleIndex].program.functions[index].body, graph.modules[moduleIndex], inout found)) {
        let body = copy modules[moduleIndex].program.functions[index].body;
        try respellBody(inout body, found, graph.modules[moduleIndex], path);
        modules[moduleIndex].program.functions[index].body = body;
      }
      index = index + 1;
    }
    index = 0;
    while (index < modules[moduleIndex].program.aggregates.length) {
      let member: usize = 0;
      while (member < modules[moduleIndex].program.aggregates[index].methods.length) {
        if (findRepeatedLocals(modules[moduleIndex].program.aggregates[index].methods[member].asynchronous,
          modules[moduleIndex].program.aggregates[index].methods[member].parameters,
          modules[moduleIndex].program.aggregates[index].methods[member].body,
          graph.modules[moduleIndex], inout found)) {
          let body = copy modules[moduleIndex].program.aggregates[index].methods[member].body;
          try respellBody(inout body, found, graph.modules[moduleIndex], path);
          modules[moduleIndex].program.aggregates[index].methods[member].body = body;
        }
        member = member + 1;
      }
      member = 0;
      while (member < modules[moduleIndex].program.aggregates[index].constructors.length) {
        if (findRepeatedLocals(false, modules[moduleIndex].program.aggregates[index].constructors[member].parameters,
          modules[moduleIndex].program.aggregates[index].constructors[member].body,
          graph.modules[moduleIndex], inout found)) {
          let body = copy modules[moduleIndex].program.aggregates[index].constructors[member].body;
          try respellBody(inout body, found, graph.modules[moduleIndex], path);
          modules[moduleIndex].program.aggregates[index].constructors[member].body = body;
        }
        member = member + 1;
      }
      let deinitializer = Option<DeinitDeclaration>.none;
      match (in modules[moduleIndex].program.aggregates[index].deinitializer) {
        some(source) => {
          if (findRepeatedLocals(false, noParameters, source.body, graph.modules[moduleIndex], inout found)) {
            let respelled = copy source;
            let body = copy respelled.body;
            try respellBody(inout body, found, graph.modules[moduleIndex], path);
            respelled.body = body;
            deinitializer = Option.some(respelled);
          }
        }
        none => {}
      }
      match (deinitializer) {
        some(source) => modules[moduleIndex].program.aggregates[index].deinitializer = Option.some(source);
        none => {}
      }
      index = index + 1;
    }
    if (found.locals.length > 0) respellRecords(inout graph, moduleIndex, found);
    for (const local of found.locals) {
      every.push(copy local);
    }
    moduleIndex = moduleIndex + 1;
  }
  return every;
}

// `message` with every local as the program spells it.
export function withWrittenNames(in message: String, in locals: Array<RespelledLocal>): String {
  let text = copy message;
  for (const local of locals) {
    let replaced = "";
    let start: usize = 0;
    let index: usize = 0;
    while (index < text.byteLength) {
      if (holdsWordAt(text, index, local.spelling)) {
        replaced = `${replaced}${text.copyBytes(start, index)}${local.written}`;
        index = index + local.spelling.byteLength;
        start = index;
      } else {
        index = index + 1;
      }
    }
    if (start > 0) text = `${replaced}${text.copyBytes(start, text.byteLength)}`;
  }
  return text;
}

// Whether `word` stands at `start`, and not inside a longer name.
function holdsWordAt(in text: String, start: usize, in word: String): boolean {
  const end = start + word.byteLength;
  if (end > text.byteLength) return false;
  let index: usize = 0;
  while (index < word.byteLength) {
    if (text.byteAt(start + index) != word.byteAt(index)) return false;
    index = index + 1;
  }
  if (start > 0 && nativeIdentifierByte(text.byteAt(start - 1))) return false;
  return end == text.byteLength || !nativeIdentifierByte(text.byteAt(end));
}

// Adds the locals of one body that need a spelling of their own to `found`,
// and returns whether there are any. A body needs them if it waits, yields, or
// holds an async closure, which has a frame of its own.
function findRepeatedLocals(
  asynchronous: boolean,
  in parameters: Array<Parameter>,
  in body: StatementArena,
  in resolved: ResolvedModule,
  inout found: RespelledLocals
): boolean {
  let declared = DeclaredNames({
    names: Array<String>(), offsets: Array<usize>(), parameters: Array<String>(),
  });
  let framed = asynchronous;
  const live = liveStatements(body);
  for (const index of live) {
    const statement = view body.nodes[index];
    if (statement.kind == StatementKind.yieldStatement) framed = true;
    declareName(inout declared, statement.name, statement.nameOffset);
    for (const binding of statement.objectBindings) {
      declareName(inout declared, binding.bindingName, binding.bindingOffset);
    }
    for (const binding of statement.arrayBindings) {
      declareName(inout declared, binding.bindingName, binding.bindingOffset);
    }
    if (declareExpressionNames(statement.expression, inout declared)) framed = true;
    if (declareExpressionNames(statement.secondExpression, inout declared)) framed = true;
  }
  if (!framed) return false;
  let taken = Set<String>();
  for (const parameter of parameters) {
    taken.add(copy parameter.name);
  }
  for (const name of declared.parameters) {
    taken.add(copy name);
  }
  let written = Set<String>();
  for (const name of declared.names) {
    written.add(copy name);
  }
  const before = found.locals.length;
  let placed = Set<usize>();
  let index: usize = 0;
  while (index < declared.names.length) {
    const name = copy declared.names[index];
    const offset = declared.offsets[index];
    index = index + 1;
    if (placed.has(offset)) continue;
    placed.add(offset);
    if (!taken.has(name)) {
      taken.add(name);
      continue;
    }
    let count: usize = 2;
    let spelling = `${name}__${count}`;
    while (taken.has(spelling) || written.has(spelling)
      || moduleSymbolIndex(resolved, spelling) < resolved.symbols.length) {
      count = count + 1;
      spelling = `${name}__${count}`;
    }
    taken.add(copy spelling);
    found.indices.set(offset, found.locals.length);
    found.locals.push(RespelledLocal({ written: name, spelling, offset }));
  }
  return found.locals.length > before;
}

// The statements of a body that can run. A branch left out for this target
// stays in the arena, unchecked.
function liveStatements(in body: StatementArena): Array<usize> {
  let live = Array<usize>();
  let seen = Set<usize>();
  for (const root of body.roots) {
    addStatement(root, inout live, inout seen);
  }
  let cursor: usize = 0;
  while (cursor < live.length) {
    const statement = view body.nodes[live[cursor]];
    cursor = cursor + 1;
    for (const child of statement.children) {
      addStatement(child, inout live, inout seen);
    }
    addExpressionStatements(statement.expression, inout live, inout seen);
    addExpressionStatements(statement.secondExpression, inout live, inout seen);
  }
  return live;
}

function addStatement(index: usize, inout live: Array<usize>, inout seen: Set<usize>): void {
  if (seen.has(index)) return;
  seen.add(index);
  live.push(index);
}

function addExpressionStatements(
  in syntax: Option<ExpressionSyntax>,
  inout live: Array<usize>,
  inout seen: Set<usize>
): void {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        for (const node of tree.nodes) {
          for (const statement of node.statements) {
            addStatement(statement, inout live, inout seen);
          }
        }
      }
      none => {}
    }
    none => {}
  }
}

function declareName(inout declared: DeclaredNames, in name: String, offset: usize): void {
  if (name.byteLength == 0 || offset == 0 || name == "_") return;
  declared.names.push(copy name);
  declared.offsets.push(offset);
}

// Collects the names an expression declares: those in patterns, those of
// scopes, and the parameters of async closures. Returns whether it holds such
// a closure.
function declareExpressionNames(in syntax: Option<ExpressionSyntax>, inout declared: DeclaredNames): boolean {
  let closure = false;
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        for (const node of tree.nodes) {
          if (node.kind == ExpressionKind.matchBindingExpression) {
            declareName(inout declared, node.value, node.offset);
          } else if (node.kind == ExpressionKind.asyncScopeExpression && node.labels.length == 3) {
            declareName(inout declared, node.value, decimalLabel(node.labels[0]));
          } else if (node.kind == ExpressionKind.closureExpression && node.labels.length >= 4
            && node.labels[3] == "async") {
            closure = true;
            for (const child of node.children) {
              if (tree.nodes[child].kind == ExpressionKind.closureParameterExpression) {
                declared.parameters.push(copy tree.nodes[child].value);
              }
            }
          }
        }
      }
      none => {}
    }
    none => {}
  }
  return closure;
}

// The new spelling of the local `name` declared at `offset`, or "".
function spellingOf(in found: RespelledLocals, in name: String, offset: usize): String {
  const known = found.indices.get(offset);
  const index: usize = match (in known) {
    some(position) => position;
    none => found.locals.length;
  };
  if (index >= found.locals.length || found.locals[index].written != name) return "";
  return copy found.locals[index].spelling;
}

function respellBody(
  inout body: StatementArena,
  in found: RespelledLocals,
  in resolved: ResolvedModule,
  in path: String
): void throws ModuleResolveError {
  const live = liveStatements(body);
  for (const index of live) {
    const name = spellingOf(found, body.nodes[index].name, body.nodes[index].nameOffset);
    if (name.byteLength > 0) body.nodes[index].name = name;
    let binding: usize = 0;
    while (binding < body.nodes[index].objectBindings.length) {
      const spelling = spellingOf(found, body.nodes[index].objectBindings[binding].bindingName,
        body.nodes[index].objectBindings[binding].bindingOffset);
      if (spelling.byteLength > 0) body.nodes[index].objectBindings[binding].bindingName = spelling;
      binding = binding + 1;
    }
    binding = 0;
    while (binding < body.nodes[index].arrayBindings.length) {
      const spelling = spellingOf(found, body.nodes[index].arrayBindings[binding].bindingName,
        body.nodes[index].arrayBindings[binding].bindingOffset);
      if (spelling.byteLength > 0) body.nodes[index].arrayBindings[binding].bindingName = spelling;
      binding = binding + 1;
    }
    let expression = copy body.nodes[index].expression;
    try respellExpression(inout expression, found, resolved, path);
    body.nodes[index].expression = expression;
    let second = copy body.nodes[index].secondExpression;
    try respellExpression(inout second, found, resolved, path);
    body.nodes[index].secondExpression = second;
  }
}

function respellExpression(
  inout syntax: Option<ExpressionSyntax>,
  in found: RespelledLocals,
  in resolved: ResolvedModule,
  in path: String
): void throws ModuleResolveError {
  let expression = match (in syntax) {
    some(source) => copy source;
    none => return;
  };
  let tree = match (in expression.tree) {
    some(source) => copy source;
    none => return;
  };
  let index: usize = 0;
  while (index < tree.nodes.length) {
    const kind = tree.nodes[index].kind;
    if (kind == ExpressionKind.identifierExpression || kind == ExpressionKind.argumentBindingExpression) {
      const recorded = resolved.semanticEvidence.nameDeclarations.get(tree.nodes[index].offset);
      const declaration: usize = match (in recorded) {
        some(offset) => offset;
        none => 0;
      };
      if (declaration == 0) try requireOtherName(tree.nodes[index].value, found, resolved, path,
        tree.nodes[index].line, tree.nodes[index].column);
      const spelling = spellingOf(found, tree.nodes[index].value, declaration);
      if (spelling.byteLength > 0) tree.nodes[index].value = spelling;
    } else if (kind == ExpressionKind.matchBindingExpression) {
      const spelling = spellingOf(found, tree.nodes[index].value, tree.nodes[index].offset);
      if (spelling.byteLength > 0) tree.nodes[index].value = spelling;
    } else if (kind == ExpressionKind.asyncScopeExpression && tree.nodes[index].labels.length == 3) {
      const spelling = spellingOf(found, tree.nodes[index].value, decimalLabel(tree.nodes[index].labels[0]));
      if (spelling.byteLength > 0) tree.nodes[index].value = spelling;
    }
    index = index + 1;
  }
  expression.tree = Option.some(tree);
  syntax = Option.some(expression);
}

// A use with no record that has a respelled local's name would silently mean
// the first local of that name.
function requireOtherName(
  in name: String,
  in found: RespelledLocals,
  in resolved: ResolvedModule,
  in path: String,
  line: usize,
  column: usize
): void throws ModuleResolveError {
  if (moduleSymbolIndex(resolved, name) < resolved.symbols.length) return;
  for (const local of found.locals) {
    if (local.written == name) throw codedModuleResolutionError(ModuleResolveErrorKind.unsupportedLowering, "Z1000",
      path, `the native compiler cannot tell which "${name}" this is; give one of them another name`,
      line, column, name.byteLength);
  }
}

// The checker's records gain each respelled local under its new spelling. The
// one with the written name stays, for the editor.
function respellRecords(inout graph: ModuleGraph, moduleIndex: usize, in found: RespelledLocals): void {
  const bindings = graph.modules[moduleIndex].semanticEvidence.bindingResolutions.length;
  let index: usize = 0;
  while (index < bindings) {
    let binding = copy graph.modules[moduleIndex].semanticEvidence.bindingResolutions[index];
    const spelling = spellingOf(found, binding.name, binding.offset);
    if (spelling.byteLength > 0) {
      binding.name = spelling;
      graph.modules[moduleIndex].semanticEvidence.bindingResolutions.push(binding);
    }
    index = index + 1;
  }
  let closure: usize = 0;
  while (closure < graph.modules[moduleIndex].semanticEvidence.closureCaptures.length) {
    let captures = copy graph.modules[moduleIndex].semanticEvidence.closureCaptures[closure];
    let captured: usize = 0;
    while (captured < captures.names.length && captured < captures.declarations.length) {
      const spelling = spellingOf(found, captures.names[captured], captures.declarations[captured]);
      if (spelling.byteLength > 0) captures.names[captured] = spelling;
      captured = captured + 1;
    }
    graph.modules[moduleIndex].semanticEvidence.closureCaptures[closure] = captures;
    closure = closure + 1;
  }
}
