import { Set } from "std/collections";
import {
  AggregateDeclaration,
  ArrayBinding,
  ConstructorDeclaration,
  Declaration,
  DeinitDeclaration,
  EnumDeclaration,
  ExpressionKind,
  ExpressionNode,
  ExpressionSyntax,
  ExpressionTree,
  FieldDeclaration,
  FunctionDeclaration,
  ImportBinding,
  ImportDeclaration,
  ModuleConstantDeclaration,
  ObjectBinding,
  Program,
  ProgramMark,
  StatementArena,
  StatementKind,
  TraitDeclaration,
  TypeAliasDeclaration,
  TypeReference,
} from "./parser.zs";
import { ParsedModule, moduleSymbolIndex } from "./module-symbols.zs";
import {
  ModuleGraph,
  ModuleResolveError,
  ModuleResolveErrorKind,
  ModuleSymbolKind,
  ResolvedModule,
  codedModuleResolutionError,
  moduleResolutionError,
} from "./semantic-model.zs";
import { identifierLookupName } from "./semantic-expression-ownership.zs";
import { mainPlacementThreadNames } from "./async-yield-shape.zs";

// `if comptime` and the facts of std/build and std/target
// (docs/language-reference.md, "Compile-time conditions"). Target facts are
// known when a module loads, so `pruneTargetBranches` drops the dead branch
// of an `if comptime` they decide before anything resolves or checks it: that
// branch may name what exists only on another platform. Before that,
// `pruneModuleConditionals` keeps one branch of each module-level chain, so a
// dropped branch's imports never resolve. Checking sees every other branch;
// once the build mode is known, `foldCompileTimeBranches` gives each fact read
// its value and keeps only the live branch of each `if comptime`, before
// lowering.

// The facts std/build provides.
export function buildFactKnown(in name: String): boolean {
  return name == "release";
}

// Whether `localName` is this module's import of `build` from std/build.
export function namesBuildFacts(in module: ParsedModule, in localName: String): boolean {
  return programNamesBuildFacts(module.program, localName);
}

function programNamesBuildFacts(in program: Program, in localName: String): boolean {
  for (const declaration of program.imports) {
    if (declaration.header != "std/build" || !declaration.selective) continue;
    for (const binding of declaration.bindings) {
      if (binding.localName == localName && binding.importedName == "build") return true;
    }
  }
  return false;
}

// The facts std/target provides: the operating system the module is built
// for, and the architecture of the machine building it.
export function targetFactKnown(in name: String): boolean {
  return name == "macos" || name == "linux" || name == "windows" || name == "arm64" || name == "x64";
}

// Whether `localName` is this program's import of `target` from std/target.
export function namesTargetFacts(in program: Program, in localName: String): boolean {
  for (const declaration of program.imports) {
    if (declaration.header != "std/target" || !declaration.selective) continue;
    for (const binding of declaration.bindings) {
      if (binding.localName == localName && binding.importedName == "target") return true;
    }
  }
  return false;
}

function importsTargetFacts(in program: Program): boolean {
  for (const declaration of program.imports) {
    if (declaration.header == "std/target") return true;
  }
  return false;
}

// One std/target fact for a module built for `platform` on `architecture`.
export function targetFactValue(in platform: String, in architecture: String, in name: String): boolean {
  if (name == "macos") return platform == "macos" || platform == "macosx" || platform == "darwin";
  if (name == "linux") return platform == "linux";
  if (name == "windows") return platform == "windows" || platform == "win32";
  if (name == "arm64" || name == "x64") return architecture == name;
  return false;
}

// std/build and std/target are imported by name, and each provides one name.
export function validateFactImports(in module: ParsedModule): void throws ModuleResolveError {
  try validateFactImport(module, "std/build", "build");
  try validateFactImport(module, "std/target", "target");
}

function validateFactImport(
  in module: ParsedModule,
  in header: String,
  in exported: String
): void throws ModuleResolveError {
  for (const declaration of module.program.imports) {
    if (declaration.header != header) continue;
    if (!declaration.selective) {
      throw codedModuleResolutionError(ModuleResolveErrorKind.missingExport, "Z0501", module.path,
        `${header} requires a selective import: \`import { ${exported} } from "${header}";\``,
        declaration.line, declaration.column, 1);
    }
    for (const binding of declaration.bindings) {
      if (binding.importedName != exported) {
        throw codedModuleResolutionError(ModuleResolveErrorKind.missingExport, "Z0501", module.path,
          `${header} has no export "${binding.importedName}"; it exports \`${exported}\``,
          binding.line, binding.column, binding.importedName.byteLength);
      }
    }
  }
}

// Whether `name`, in this module's scope, is a boolean module constant whose
// value is known at compile time (following imports to the declaring module).
export function compileTimeSymbol(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String
): boolean {
  return compileTimeSymbolAt(modules, moduleIndex, name, 0);
}

function compileTimeSymbolAt(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String,
  depth: usize
): boolean {
  if (depth > 64 || moduleIndex >= modules.length) return false;
  const symbolIndex = moduleSymbolIndex(modules[moduleIndex], name);
  if (symbolIndex >= modules[moduleIndex].symbols.length) return false;
  const symbol = view modules[moduleIndex].symbols[symbolIndex];
  if (symbol.kind == ModuleSymbolKind.constantSymbol) return symbol.compileTimeBoolean;
  if (symbol.kind != ModuleSymbolKind.importedSymbol) return false;
  return match (in symbol.targetModule) {
    some(target) => compileTimeSymbolAt(modules, target, symbol.importedName, depth + 1);
    none => false;
  };
}

// `namespace.name`: a compile-time constant of a namespace-imported module.
export function compileTimeNamespaceMember(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in namespaceName: String,
  in member: String
): boolean {
  const symbolIndex = moduleSymbolIndex(modules[moduleIndex], namespaceName);
  if (symbolIndex >= modules[moduleIndex].symbols.length) return false;
  const symbol = view modules[moduleIndex].symbols[symbolIndex];
  if (symbol.kind != ModuleSymbolKind.namespaceSymbol) return false;
  return match (in symbol.targetModule) {
    some(target) => compileTimeSymbol(modules, target, member);
    none => false;
  };
}

// A module constant's initializer, read at module scope, where no local can
// shadow a name.
function compileTimeInitializer(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize
): boolean {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.booleanExpression) return true;
  if (node.kind == ExpressionKind.unaryExpression && node.value == "!" && node.children.length == 1) {
    return compileTimeInitializer(module, modules, moduleIndex, tree, node.children[0]);
  }
  if (node.kind == ExpressionKind.binaryExpression && (node.value == "&&" || node.value == "||")
    && node.children.length == 2) {
    return compileTimeInitializer(module, modules, moduleIndex, tree, node.children[0])
      && compileTimeInitializer(module, modules, moduleIndex, tree, node.children[1]);
  }
  if (node.kind == ExpressionKind.identifierExpression) {
    const name = identifierLookupName(node.value);
    return compileTimeSymbol(modules, moduleIndex, name);
  }
  if (node.kind == ExpressionKind.memberExpression && node.children.length == 1
    && tree.nodes[node.children[0]].kind == ExpressionKind.identifierExpression) {
    const owner = identifierLookupName(tree.nodes[node.children[0]].value);
    const member = identifierLookupName(node.value);
    if (namesBuildFacts(module, owner)) return buildFactKnown(member);
    if (namesTargetFacts(module.program, owner)) return targetFactKnown(member);
    return compileTimeNamespaceMember(modules, moduleIndex, owner, member);
  }
  return false;
}

// Marks each boolean module constant whose value is known at compile time.
// One constant may name another, in any module, so this repeats until no
// more are marked; constants that name each other in a cycle never are.
export function markCompileTimeConstants(
  in parsed: Array<ParsedModule>,
  inout modules: Array<ResolvedModule>
): void {
  let changed = true;
  while (changed) {
    changed = false;
    let moduleIndex: usize = 0;
    while (moduleIndex < parsed.length && moduleIndex < modules.length) {
      for (const constant of parsed[moduleIndex].program.constants) {
        const symbolIndex = moduleSymbolIndex(modules[moduleIndex], constant.name);
        if (symbolIndex >= modules[moduleIndex].symbols.length) continue;
        if (modules[moduleIndex].symbols[symbolIndex].kind != ModuleSymbolKind.constantSymbol) continue;
        if (modules[moduleIndex].symbols[symbolIndex].compileTimeBoolean) continue;
        const declared = view modules[moduleIndex].symbols[symbolIndex].valueType;
        if (declared.byteLength > 0 && declared != "boolean") continue;
        const known = match (in constant.initializer.tree) {
          some(tree) => compileTimeInitializer(parsed[moduleIndex], modules, moduleIndex, tree, tree.root);
          none => false;
        };
        if (known) {
          modules[moduleIndex].symbols[symbolIndex].compileTimeBoolean = true;
          modules[moduleIndex].symbols[symbolIndex].valueType = "boolean";
          changed = true;
        }
      }
      moduleIndex = moduleIndex + 1;
    }
  }
}

// The value of one std/build fact in this build.
function buildFactValue(in name: String, release: boolean): boolean {
  return name == "release" && release;
}

struct CompileTimeFold {
  // Offsets of the `build` and `target` names of this module's checked fact
  // reads; `targetReads` holds the `target` ones.
  reads: Set<usize>;
  targetReads: Set<usize>;
  release: boolean;
  platform: String;
  architecture: String;
  moduleIndex: usize;
  // Offsets of this module's checked awaited hops (placeAwaitedHops), and the
  // local name of std/thread's `thread` their placed calls name.
  hops: Set<usize>;
  threadName: String;
}

// After checking, once the build mode is known: each checked `build.<fact>`
// read becomes its value, and each `if comptime` keeps only its live branch,
// so no later pass sees the other one.
export function foldCompileTimeBranches(
  inout modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  release: boolean
): void {
  let moduleIndex: usize = 0;
  while (moduleIndex < modules.length && moduleIndex < graph.modules.length) {
    const evidence = view graph.modules[moduleIndex].semanticEvidence;
    if (evidence.buildFactReads.length > 0 || evidence.targetFactReads.length > 0
      || evidence.compileTimeBranches || evidence.awaitedHops.length > 0
      || foldsConstants(modules[moduleIndex], graph.modules[moduleIndex])) {
      let reads = Set<usize>();
      let targetReads = Set<usize>();
      for (const offset of evidence.buildFactReads) {
        reads.add(offset);
      }
      for (const offset of evidence.targetFactReads) {
        reads.add(offset);
        targetReads.add(offset);
      }
      let program = copy modules[moduleIndex].program;
      let hops = Set<usize>();
      for (const offset of evidence.awaitedHops) {
        hops.add(offset);
      }
      // A placed call names std/thread's `thread`; a file that marks its
      // threads with `@thread` need not import it, so a hidden import does.
      const threadNames = mainPlacementThreadNames(program);
      let threadName = "__z_thread";
      if (threadNames.length > 0) threadName = copy threadNames[0];
      else if (evidence.awaitedHops.length > 0) {
        let bindings = Array<ImportBinding>();
        bindings.push(ImportBinding({ importedName: "thread", localName: "__z_thread", offset: 0, line: 0, column: 0 }));
        program.imports.push(ImportDeclaration({
          moduleName: "",
          bindings,
          selective: true,
          header: "std/thread",
          offset: 0,
          line: 0,
          column: 0,
        }));
      }
      const fold = CompileTimeFold({
        reads,
        targetReads,
        release,
        platform: copy modules[moduleIndex].targetPlatform,
        architecture: copy modules[moduleIndex].targetArchitecture,
        moduleIndex,
        hops,
        threadName,
      });
      foldProgram(inout program, fold, modules, graph);
      modules[moduleIndex].program = program;
    }
    moduleIndex = moduleIndex + 1;
  }
}

// A compile-time constant whose initializer is not yet a literal.
function constantFolds(in constant: ModuleConstantDeclaration, in resolved: ResolvedModule): boolean {
  const symbolIndex = moduleSymbolIndex(resolved, constant.name);
  if (symbolIndex >= resolved.symbols.length || !resolved.symbols[symbolIndex].compileTimeBoolean) return false;
  return match (in constant.initializer.tree) {
    some(tree) => tree.nodes[tree.root].kind != ExpressionKind.booleanExpression;
    none => false;
  };
}

function foldsConstants(in module: ParsedModule, in resolved: ResolvedModule): boolean {
  for (const constant of module.program.constants) {
    if (constantFolds(constant, resolved)) return true;
  }
  return false;
}

function foldProgram(
  inout program: Program,
  in fold: CompileTimeFold,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph
): void {
  // A compile-time constant's initializer becomes its value, so lowering
  // meets only the literal it already holds for other constants.
  let constantIndex: usize = 0;
  while (constantIndex < program.constants.length) {
    if (constantFolds(program.constants[constantIndex], graph.modules[fold.moduleIndex])) {
      let tree = match (in program.constants[constantIndex].initializer.tree) {
        some(tree) => copy tree;
        none => ExpressionTree({ nodes: Array<ExpressionNode>(), root: 0 });
      };
      const value = compileTimeValue(modules, graph, fold.moduleIndex, tree, tree.root, fold.release, 0);
      let literal = copy tree.nodes[tree.root];
      literal.kind = ExpressionKind.booleanExpression;
      literal.value = value ? "true" : "false";
      literal.children = Array<usize>();
      let nodes = Array<ExpressionNode>();
      nodes.push(literal);
      let initializer = copy program.constants[constantIndex].initializer;
      initializer.tree = Option.some(ExpressionTree({ nodes, root: 0 }));
      program.constants[constantIndex].initializer = initializer;
    }
    constantIndex = constantIndex + 1;
  }
  let functionIndex: usize = 0;
  while (functionIndex < program.functions.length) {
    let declaration = copy program.functions[functionIndex];
    foldFunction(inout declaration, fold, modules, graph);
    program.functions[functionIndex] = declaration;
    functionIndex = functionIndex + 1;
  }
  let aggregateIndex: usize = 0;
  while (aggregateIndex < program.aggregates.length) {
    let aggregate = copy program.aggregates[aggregateIndex];
    let fieldIndex: usize = 0;
    while (fieldIndex < aggregate.fields.length) {
      let defaultValue = copy aggregate.fields[fieldIndex].defaultValue;
      foldOptionalFacts(inout defaultValue, fold);
      aggregate.fields[fieldIndex].defaultValue = defaultValue;
      let defaultStatements = copy aggregate.fields[fieldIndex].defaultStatements;
      foldArena(inout defaultStatements, fold, modules, graph);
      aggregate.fields[fieldIndex].defaultStatements = defaultStatements;
      fieldIndex = fieldIndex + 1;
    }
    let constructorFolded = Option<ConstructorDeclaration>.none;
    match (in aggregate.constructorDeclaration) {
      some(initializer) => {
        let folded = copy initializer;
        let body = copy folded.body;
        foldArena(inout body, fold, modules, graph);
        folded.body = body;
        constructorFolded = Option.some(folded);
      }
      none => {}
    }
    match (constructorFolded) {
      some(initializer) => aggregate.constructorDeclaration = Option.some(initializer);
      none => {}
    }
    let methodIndex: usize = 0;
    while (methodIndex < aggregate.methods.length) {
      let method = copy aggregate.methods[methodIndex];
      foldFunction(inout method, fold, modules, graph);
      aggregate.methods[methodIndex] = method;
      methodIndex = methodIndex + 1;
    }
    let deinitializer = Option<DeinitDeclaration>.none;
    match (in aggregate.deinitializer) {
      some(source) => {
        let folded = copy source;
        let body = copy folded.body;
        foldArena(inout body, fold, modules, graph);
        folded.body = body;
        deinitializer = Option.some(folded);
      }
      none => {}
    }
    match (deinitializer) {
      some(source) => aggregate.deinitializer = Option.some(source);
      none => {}
    }
    program.aggregates[aggregateIndex] = aggregate;
    aggregateIndex = aggregateIndex + 1;
  }
}

function foldFunction(
  inout declaration: FunctionDeclaration,
  in fold: CompileTimeFold,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph
): void {
  let body = copy declaration.body;
  foldArena(inout body, fold, modules, graph);
  declaration.body = body;
  let parameterIndex: usize = 0;
  while (parameterIndex < declaration.parameters.length) {
    let defaultValue = copy declaration.parameters[parameterIndex].defaultValue;
    foldOptionalFacts(inout defaultValue, fold);
    declaration.parameters[parameterIndex].defaultValue = defaultValue;
    let defaultStatements = copy declaration.parameters[parameterIndex].defaultStatements;
    foldArena(inout defaultStatements, fold, modules, graph);
    declaration.parameters[parameterIndex].defaultStatements = defaultStatements;
    parameterIndex = parameterIndex + 1;
  }
}

function foldArena(
  inout arena: StatementArena,
  in fold: CompileTimeFold,
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph
): void {
  let index: usize = 0;
  while (index < arena.nodes.length) {
    if (optionalHasHop(arena.nodes[index].expression, fold.hops)) {
      let expression = copy arena.nodes[index].expression;
      placeAwaitedHops(inout expression, fold);
      arena.nodes[index].expression = expression;
    }
    if (optionalHasHop(arena.nodes[index].secondExpression, fold.hops)) {
      let secondExpression = copy arena.nodes[index].secondExpression;
      placeAwaitedHops(inout secondExpression, fold);
      arena.nodes[index].secondExpression = secondExpression;
    }
    if (optionalReadsFact(arena.nodes[index].expression, fold.reads)) {
      let expression = copy arena.nodes[index].expression;
      foldOptionalFacts(inout expression, fold);
      arena.nodes[index].expression = expression;
    }
    if (optionalReadsFact(arena.nodes[index].secondExpression, fold.reads)) {
      let secondExpression = copy arena.nodes[index].secondExpression;
      foldOptionalFacts(inout secondExpression, fold);
      arena.nodes[index].secondExpression = secondExpression;
    }
    index = index + 1;
  }
  index = 0;
  while (index < arena.nodes.length) {
    if (arena.nodes[index].kind == StatementKind.ifStatement && arena.nodes[index].compileTime) {
      let live = false;
      match (in arena.nodes[index].expression) {
        some(condition) => match (in condition.tree) {
          some(tree) => live = compileTimeValue(modules, graph, fold.moduleIndex, tree, tree.root, fold.release, 0);
          none => {}
        }
        none => {}
      }
      keepLiveBranch(inout arena, index, live);
    }
    index = index + 1;
  }
}

// The `if comptime` at `index` becomes a block of its live branch, and the
// other branch is emptied.
function keepLiveBranch(inout arena: StatementArena, index: usize, live: boolean): void {
  const branches = copy arena.nodes[index].children;
  let kept = Array<usize>();
  let dropped = Array<usize>();
  let branch: usize = 0;
  while (branch < branches.length) {
    if ((branch == 0) == live) kept.push(branches[branch]);
    else dropped.push(branches[branch]);
    branch = branch + 1;
  }
  clearStatements(inout arena, dropped);
  arena.nodes[index].kind = StatementKind.blockStatement;
  arena.nodes[index].expression = Option<ExpressionSyntax>.none;
  arena.nodes[index].compileTime = false;
  arena.nodes[index].children = kept;
}

// Keeps the declarations whose `@if(...)` holds and the live branch of each
// module-level `if comptime` chain, then the class and struct members whose
// `@if(...)` holds, so what is kept reads as if written unconditionally.
// This runs before any import resolves, so a condition may read only target
// facts, `true`, `false`, and this module's boolean constants that target
// facts decide; a constant inside a chain counts once that chain keeps it.
export function pruneModuleConditionals(
  inout program: Program,
  in path: String,
  in platform: String,
  in architecture: String
): void throws ModuleResolveError {
  try pruneModuleChains(inout program, path, platform, architecture);
  try pruneMemberConditions(inout program, path, platform, architecture);
}

function pruneMemberConditions(
  inout program: Program,
  in path: String,
  in platform: String,
  in architecture: String
): void throws ModuleResolveError {
  let index: usize = 0;
  while (index < program.aggregates.length) {
    let fields = Array<FieldDeclaration>();
    let methods = Array<FunctionDeclaration>();
    let dropped = false;
    for (const field of program.aggregates[index].fields) {
      if (try memberKept(program, path, field.condition, platform, architecture)) fields.push(copy field);
      else dropped = true;
    }
    for (const method of program.aggregates[index].methods) {
      if (try memberKept(program, path, method.condition, platform, architecture)) methods.push(copy method);
      else dropped = true;
    }
    if (dropped) {
      program.aggregates[index].fields = fields;
      program.aggregates[index].methods = methods;
    }
    index = index + 1;
  }
}

function memberKept(
  in program: Program,
  in path: String,
  in condition: Option<ExpressionSyntax>,
  in platform: String,
  in architecture: String
): boolean throws ModuleResolveError {
  return match (in condition) {
    some(expression) => try moduleConditionValue(program, path, expression, platform, architecture, "`@if`");
    none => true;
  };
}

function pruneModuleChains(
  inout program: Program,
  in path: String,
  in platform: String,
  in architecture: String
): void throws ModuleResolveError {
  if (program.conditionals.length == 0) return;
  let decided = Array<boolean>();
  let live = Array<usize>();
  for (const _ of program.conditionals) {
    decided.push(false);
    live.push(0);
  }
  let index: usize = 0;
  while (index < program.conditionals.length) {
    const conditional = view program.conditionals[index];
    // A chain inside a dropped branch is dropped with it, unread.
    const active = match (conditional.parent) {
      some(parent) => decided[parent] && live[parent] == conditional.parentBranch;
      none => true;
    };
    if (active) {
      const visibleNames = moduleConditionScope(program, decided, live);
      // Every condition in the chain is checked, so a mistake in another
      // platform's branch is reported on this one too.
      let chosen = conditional.branches.length;
      let branchIndex: usize = 0;
      const subject = conditional.attribute ? "`@if`" : "a module-level `if comptime`";
      for (const branch of conditional.branches) {
        let holds = true;
        match (in branch.condition) {
          some(condition) => {
            holds = try moduleConditionValue(visibleNames, path, condition, platform, architecture, subject);
          }
          none => {}
        }
        if (holds && chosen == conditional.branches.length) chosen = branchIndex;
        branchIndex = branchIndex + 1;
      }
      decided[index] = true;
      live[index] = chosen;
    }
    index = index + 1;
  }
  const declarations = visibleItems(program, decided, live, 0, program.declarations.length);
  const imports = visibleItems(program, decided, live, 1, program.imports.length);
  const reexports = visibleItems(program, decided, live, 2, program.reexports.length);
  const constants = visibleItems(program, decided, live, 3, program.constants.length);
  const typeAliases = visibleItems(program, decided, live, 4, program.typeAliases.length);
  const functions = visibleItems(program, decided, live, 5, program.functions.length);
  const aggregates = visibleItems(program, decided, live, 6, program.aggregates.length);
  const traits = visibleItems(program, decided, live, 7, program.traits.length);
  const enums = visibleItems(program, decided, live, 8, program.enums.length);
  let pruned = Program({
    declarations: Array<Declaration>(),
    imports: Array<ImportDeclaration>(),
    reexports: Array<ImportDeclaration>(),
    constants: Array<ModuleConstantDeclaration>(),
    typeAliases: Array<TypeAliasDeclaration>(),
    functions: Array<FunctionDeclaration>(),
    aggregates: Array<AggregateDeclaration>(),
    traits: Array<TraitDeclaration>(),
    enums: Array<EnumDeclaration>(),
    threadAttributes: program.threadAttributes,
  });
  for (const item of declarations) {
    pruned.declarations.push(copy program.declarations[item]);
  }
  for (const item of imports) {
    pruned.imports.push(copy program.imports[item]);
  }
  for (const item of reexports) {
    pruned.reexports.push(copy program.reexports[item]);
  }
  for (const item of constants) {
    pruned.constants.push(copy program.constants[item]);
  }
  for (const item of typeAliases) {
    pruned.typeAliases.push(copy program.typeAliases[item]);
  }
  for (const item of functions) {
    pruned.functions.push(copy program.functions[item]);
  }
  for (const item of aggregates) {
    pruned.aggregates.push(copy program.aggregates[item]);
  }
  for (const item of traits) {
    pruned.traits.push(copy program.traits[item]);
  }
  for (const item of enums) {
    pruned.enums.push(copy program.enums[item]);
  }
  program = pruned;
}

function markLength(in mark: ProgramMark, list: usize): usize {
  if (list == 0) return mark.declarations;
  if (list == 1) return mark.imports;
  if (list == 2) return mark.reexports;
  if (list == 3) return mark.constants;
  if (list == 4) return mark.typeAliases;
  if (list == 5) return mark.functions;
  if (list == 6) return mark.aggregates;
  if (list == 7) return mark.traits;
  return mark.enums;
}

// The indexes of one of a Program's lists whose items every enclosing chain
// keeps; an item in a chain not yet decided is left out.
function visibleItems(
  in program: Program,
  in decided: Array<boolean>,
  in live: Array<usize>,
  list: usize,
  count: usize
): Array<usize> {
  let visible = Array<usize>();
  let item: usize = 0;
  while (item < count) {
    let kept = true;
    let conditionalIndex: usize = 0;
    while (kept && conditionalIndex < program.conditionals.length) {
      let branchIndex: usize = 0;
      for (const branch of program.conditionals[conditionalIndex].branches) {
        if (markLength(branch.start, list) <= item && item < markLength(branch.end, list)
          && !(decided[conditionalIndex] && live[conditionalIndex] == branchIndex)) {
          kept = false;
        }
        branchIndex = branchIndex + 1;
      }
      conditionalIndex = conditionalIndex + 1;
    }
    if (kept) visible.push(item);
    item = item + 1;
  }
  return visible;
}

// The module-scope names a chain's condition can read so far.
function moduleConditionScope(
  in program: Program,
  in decided: Array<boolean>,
  in live: Array<usize>
): Program {
  let visibleNames = Program({
    declarations: Array<Declaration>(),
    imports: Array<ImportDeclaration>(),
    reexports: Array<ImportDeclaration>(),
    constants: Array<ModuleConstantDeclaration>(),
    typeAliases: Array<TypeAliasDeclaration>(),
    functions: Array<FunctionDeclaration>(),
    aggregates: Array<AggregateDeclaration>(),
    traits: Array<TraitDeclaration>(),
    enums: Array<EnumDeclaration>(),
  });
  const declarations = visibleItems(program, decided, live, 0, program.declarations.length);
  for (const item of declarations) {
    visibleNames.declarations.push(copy program.declarations[item]);
  }
  const imports = visibleItems(program, decided, live, 1, program.imports.length);
  for (const item of imports) {
    visibleNames.imports.push(copy program.imports[item]);
  }
  const constants = visibleItems(program, decided, live, 3, program.constants.length);
  for (const item of constants) {
    visibleNames.constants.push(copy program.constants[item]);
  }
  return visibleNames;
}

// A module-level condition must be decided now: its form is checked like any
// `if comptime` condition's, and then target facts must settle it.
function moduleConditionValue(
  in visibleNames: Program,
  in path: String,
  in condition: ExpressionSyntax,
  in platform: String,
  in architecture: String,
  in subject: String
): boolean throws ModuleResolveError {
  match (in condition.tree) {
    some(tree) => {
      try requireTargetConditionForm(visibleNames, path, tree, tree.root, subject);
      let readsTarget = false;
      const value = targetConditionValue(visibleNames, platform, architecture, tree, tree.root, inout readsTarget, 0);
      return match (value) {
        some(known) => known;
        none => throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0620", path,
          `${subject} is decided when the module loads, and this condition is not known then: it may read target facts, \`true\`, \`false\`, and boolean constants of this module that those decide, but not imported constants`,
          condition.line, condition.column, 1);
      };
    }
    none => throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0620", path,
      `${subject} needs a condition known when the module loads`,
      condition.line, condition.column, 1);
  }
}

// When a module loads: each `if comptime` whose condition reads a target fact,
// and which target facts decide, keeps only its live branch. The dead branch
// is parsed but never resolved or checked, since it may name what exists only
// on another platform. A condition target facts leave open, such as
// `target.linux && build.release` on Linux, stays for checking and folding.
export function pruneTargetBranches(
  inout program: Program,
  in path: String,
  in platform: String,
  in architecture: String
): void throws ModuleResolveError {
  if (!importsTargetFacts(program)) return;
  // A condition reads only module-scope names, so those are all the scope it
  // needs while the bodies change.
  const facts = Program({
    declarations: copy program.declarations,
    imports: copy program.imports,
    reexports: Array<ImportDeclaration>(),
    constants: copy program.constants,
    typeAliases: Array<TypeAliasDeclaration>(),
    functions: Array<FunctionDeclaration>(),
    aggregates: Array<AggregateDeclaration>(),
    traits: Array<TraitDeclaration>(),
    enums: Array<EnumDeclaration>(),
  });
  let functionIndex: usize = 0;
  while (functionIndex < program.functions.length) {
    let declaration = copy program.functions[functionIndex];
    try pruneFunction(inout declaration, facts, path, platform, architecture);
    program.functions[functionIndex] = declaration;
    functionIndex = functionIndex + 1;
  }
  let aggregateIndex: usize = 0;
  while (aggregateIndex < program.aggregates.length) {
    let aggregate = copy program.aggregates[aggregateIndex];
    let fieldIndex: usize = 0;
    while (fieldIndex < aggregate.fields.length) {
      let defaultStatements = copy aggregate.fields[fieldIndex].defaultStatements;
      try pruneArena(inout defaultStatements, facts, path, platform, architecture);
      aggregate.fields[fieldIndex].defaultStatements = defaultStatements;
      fieldIndex = fieldIndex + 1;
    }
    let constructorPruned = Option<ConstructorDeclaration>.none;
    match (in aggregate.constructorDeclaration) {
      some(initializer) => {
        let pruned = copy initializer;
        try pruneArena(inout pruned.body, facts, path, platform, architecture);
        constructorPruned = Option.some(pruned);
      }
      none => {}
    }
    match (constructorPruned) {
      some(initializer) => aggregate.constructorDeclaration = Option.some(initializer);
      none => {}
    }
    let methodIndex: usize = 0;
    while (methodIndex < aggregate.methods.length) {
      let method = copy aggregate.methods[methodIndex];
      try pruneFunction(inout method, facts, path, platform, architecture);
      aggregate.methods[methodIndex] = method;
      methodIndex = methodIndex + 1;
    }
    let deinitializer = Option<DeinitDeclaration>.none;
    match (in aggregate.deinitializer) {
      some(source) => {
        let pruned = copy source;
        try pruneArena(inout pruned.body, facts, path, platform, architecture);
        deinitializer = Option.some(pruned);
      }
      none => {}
    }
    match (deinitializer) {
      some(source) => aggregate.deinitializer = Option.some(source);
      none => {}
    }
    program.aggregates[aggregateIndex] = aggregate;
    aggregateIndex = aggregateIndex + 1;
  }
  let traitIndex: usize = 0;
  while (traitIndex < program.traits.length) {
    let declaration = copy program.traits[traitIndex];
    let methodIndex: usize = 0;
    while (methodIndex < declaration.methods.length) {
      let method = copy declaration.methods[methodIndex];
      try pruneFunction(inout method, facts, path, platform, architecture);
      declaration.methods[methodIndex] = method;
      methodIndex = methodIndex + 1;
    }
    program.traits[traitIndex] = declaration;
    traitIndex = traitIndex + 1;
  }
}

function pruneFunction(
  inout declaration: FunctionDeclaration,
  in program: Program,
  in path: String,
  in platform: String,
  in architecture: String
): void throws ModuleResolveError {
  let body = copy declaration.body;
  try pruneArena(inout body, program, path, platform, architecture);
  declaration.body = body;
  let parameterIndex: usize = 0;
  while (parameterIndex < declaration.parameters.length) {
    let defaultStatements = copy declaration.parameters[parameterIndex].defaultStatements;
    try pruneArena(inout defaultStatements, program, path, platform, architecture);
    declaration.parameters[parameterIndex].defaultStatements = defaultStatements;
    parameterIndex = parameterIndex + 1;
  }
}

function pruneArena(
  inout arena: StatementArena,
  in program: Program,
  in path: String,
  in platform: String,
  in architecture: String
): void throws ModuleResolveError {
  let index: usize = 0;
  while (index < arena.nodes.length) {
    if (arena.nodes[index].kind == StatementKind.ifStatement && arena.nodes[index].compileTime) {
      let decided = Option<boolean>.none;
      match (in arena.nodes[index].expression) {
        some(condition) => match (in condition.tree) {
          some(tree) => {
            let readsTarget = false;
            const value = targetConditionValue(program, platform, architecture, tree, tree.root, inout readsTarget, 0);
            if (readsTarget) {
              match (value) {
                some(live) => {
                  // The checker never sees this condition, so its form is checked here.
                  try requireTargetConditionForm(program, path, tree, tree.root, "");
                  decided = Option.some(live);
                }
                none => {}
              }
            }
          }
          none => {}
        }
        none => {}
      }
      match (decided) {
        some(live) => keepLiveBranch(inout arena, index, live);
        none => {}
      }
    }
    index = index + 1;
  }
}

// What target facts alone make of a condition: `none` when something else,
// such as a build fact, decides it. A name is read at module scope, through
// this module's boolean constants; an imported constant is left open.
function targetConditionValue(
  in program: Program,
  in platform: String,
  in architecture: String,
  in tree: ExpressionTree,
  index: usize,
  inout readsTarget: boolean,
  depth: usize
): Option<boolean> {
  if (depth > 64) return Option<boolean>.none;
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.booleanExpression) return Option.some(node.value == "true");
  if (node.kind == ExpressionKind.unaryExpression && node.value == "!" && node.children.length == 1) {
    return match (targetConditionValue(program, platform, architecture, tree, node.children[0], inout readsTarget, depth)) {
      some(value) => Option.some(!value);
      none => Option<boolean>.none;
    };
  }
  if (node.kind == ExpressionKind.binaryExpression && (node.value == "&&" || node.value == "||")
    && node.children.length == 2) {
    const left = targetConditionValue(program, platform, architecture, tree, node.children[0], inout readsTarget, depth);
    const right = targetConditionValue(program, platform, architecture, tree, node.children[1], inout readsTarget, depth);
    // `false && x` and `true || x` are decided whatever x is.
    const absorbing = node.value == "||";
    const leftAbsorbs = match (left) {
      some(value) => value == absorbing;
      none => false;
    };
    const rightAbsorbs = match (right) {
      some(value) => value == absorbing;
      none => false;
    };
    if (leftAbsorbs || rightAbsorbs) return Option.some(absorbing);
    const leftKnown = match (left) {
      some(_) => true;
      none => false;
    };
    const rightKnown = match (right) {
      some(_) => true;
      none => false;
    };
    if (leftKnown && rightKnown) return Option.some(!absorbing);
    return Option<boolean>.none;
  }
  if (node.kind == ExpressionKind.identifierExpression) {
    const name = identifierLookupName(node.value);
    for (const constant of program.constants) {
      if (constant.name != name) continue;
      return match (in constant.initializer.tree) {
        some(initializer) => targetConditionValue(program, platform, architecture, initializer, initializer.root,
          inout readsTarget, depth + 1);
        none => Option<boolean>.none;
      };
    }
    return Option<boolean>.none;
  }
  if (node.kind == ExpressionKind.memberExpression && node.children.length == 1
    && tree.nodes[node.children[0]].kind == ExpressionKind.identifierExpression) {
    const owner = identifierLookupName(tree.nodes[node.children[0]].value);
    const member = identifierLookupName(node.value);
    if (namesTargetFacts(program, owner) && targetFactKnown(member)) {
      readsTarget = true;
      return Option.some(targetFactValue(platform, architecture, member));
    }
  }
  return Option<boolean>.none;
}

// The checker's rules for an `if comptime` condition that target facts decide
// before checking: the same forms, and known facts. A module-level condition
// keeps one branch's declarations, so it cannot read build facts, whose
// conditions check both branches.
function requireTargetConditionForm(
  in program: Program,
  in path: String,
  in tree: ExpressionTree,
  index: usize,
  // What decides at load time, such as "`@if`"; empty in a body, where
  // build facts are allowed.
  in subject: String
): void throws ModuleResolveError {
  const moduleLevel = subject.byteLength > 0;
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.booleanExpression) return;
  if (node.kind == ExpressionKind.identifierExpression) {
    try requireModuleScopeName(program, path, node.value, node.line, node.column);
    return;
  }
  if (node.kind == ExpressionKind.unaryExpression && node.value == "!" && node.children.length == 1) {
    try requireTargetConditionForm(program, path, tree, node.children[0], subject);
    return;
  }
  if (node.kind == ExpressionKind.binaryExpression && (node.value == "&&" || node.value == "||")
    && node.children.length == 2) {
    try requireTargetConditionForm(program, path, tree, node.children[0], subject);
    try requireTargetConditionForm(program, path, tree, node.children[1], subject);
    return;
  }
  if (node.kind == ExpressionKind.memberExpression && node.children.length == 1
    && tree.nodes[node.children[0]].kind == ExpressionKind.identifierExpression) {
    const ownerNode = view tree.nodes[node.children[0]];
    try requireModuleScopeName(program, path, ownerNode.value, ownerNode.line, ownerNode.column);
    const owner = identifierLookupName(ownerNode.value);
    const fact = identifierLookupName(node.value);
    if (namesTargetFacts(program, owner) && !targetFactKnown(fact)) {
      throw codedModuleResolutionError(ModuleResolveErrorKind.unknownMember, "Z0501", path,
        `std/target has no fact "${fact}"; ${targetFactList()}`, node.line, node.column, 1);
    }
    if (moduleLevel && programNamesBuildFacts(program, owner)) {
      throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0620", path,
        `${subject} cannot read build facts: it decides which declarations exist, while a build condition checks both branches; read \`build.release\` in an \`if comptime\` inside a function`,
        node.line, node.column, 1);
    }
    if (programNamesBuildFacts(program, owner) && !buildFactKnown(fact)) {
      throw codedModuleResolutionError(ModuleResolveErrorKind.unknownMember, "Z0501", path,
        `std/build has no fact "${fact}"; it provides \`build.release\``, node.line, node.column, 1);
    }
    return;
  }
  if (moduleLevel) {
    throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0620", path,
      `${subject} needs a condition known when the module loads, and this part is not: the condition may use only target facts, \`true\`, \`false\`, boolean module constants, \`!\`, \`&&\`, \`||\`, and parentheses`,
      node.line, node.column, 1);
  }
  throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0620", path,
    "`if comptime` needs a condition known at compile time, and this part is not: the condition may use only build and target facts, `true`, `false`, boolean module constants, `!`, `&&`, `||`, and parentheses",
    node.line, node.column, 1);
}

// A name in a decided condition must exist, though what it names is checked
// only where target facts leave the condition open.
function requireModuleScopeName(
  in program: Program,
  in path: String,
  in spelling: String,
  line: usize,
  column: usize
): void throws ModuleResolveError {
  const name = identifierLookupName(spelling);
  for (const declaration of program.declarations) {
    if (declaration.name == name) return;
  }
  for (const constant of program.constants) {
    if (constant.name == name) return;
  }
  for (const declaration of program.imports) {
    if (!declaration.selective && declaration.moduleName == name) return;
    for (const binding of declaration.bindings) {
      if (binding.localName == name) return;
    }
  }
  throw moduleResolutionError(ModuleResolveErrorKind.unknownName, path, `unknown name ${name}`, line, column);
}

export function targetFactList(): String {
  return "it provides `target.macos`, `target.linux`, `target.windows`, `target.arm64`, and `target.x64`";
}

// Empties each statement under `roots`, with those of the closures and value
// blocks in their expressions, so a pass that reads the whole arena never
// meets the dead branch.
function clearStatements(inout arena: StatementArena, in roots: Array<usize>): void {
  let pending = copy roots;
  let cursor: usize = 0;
  while (cursor < pending.length) {
    const index = pending[cursor];
    cursor = cursor + 1;
    if (index >= arena.nodes.length) continue;
    for (const child of arena.nodes[index].children) {
      pending.push(child);
    }
    appendExpressionStatements(arena.nodes[index].expression, inout pending);
    appendExpressionStatements(arena.nodes[index].secondExpression, inout pending);
    arena.nodes[index].kind = StatementKind.blockStatement;
    arena.nodes[index].name = "";
    arena.nodes[index].typeAnnotation = Option<TypeReference>.none;
    arena.nodes[index].expression = Option<ExpressionSyntax>.none;
    arena.nodes[index].secondExpression = Option<ExpressionSyntax>.none;
    arena.nodes[index].objectBindings = Array<ObjectBinding>();
    arena.nodes[index].arrayBindings = Array<ArrayBinding>();
    arena.nodes[index].children = Array<usize>();
    arena.nodes[index].compileTime = false;
    arena.nodes[index].dispatchLine = 0;
  }
}

function appendExpressionStatements(in value: Option<ExpressionSyntax>, inout pending: Array<usize>): void {
  match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => for (const node of tree.nodes) {
        for (const owned of node.statements) {
          pending.push(owned);
        }
      }
      none => {}
    }
    none => {}
  }
}

function syntaxReadsFact(in syntax: ExpressionSyntax, in reads: Set<usize>): boolean {
  match (in syntax.tree) {
    some(tree) => {
      let index: usize = 0;
      while (index < tree.nodes.length) {
        if (nodeReadsFact(tree, index, reads)) return true;
        index = index + 1;
      }
    }
    none => {}
  }
  return false;
}

function nodeReadsFact(in tree: ExpressionTree, index: usize, in reads: Set<usize>): boolean {
  const node = view tree.nodes[index];
  return node.kind == ExpressionKind.memberExpression
    && node.children.length == 1
    && tree.nodes[node.children[0]].kind == ExpressionKind.identifierExpression
    && reads.has(tree.nodes[node.children[0]].offset);
}

function optionalReadsFact(in value: Option<ExpressionSyntax>, in reads: Set<usize>): boolean {
  return match (in value) {
    some(syntax) => syntaxReadsFact(syntax, reads);
    none => false;
  };
}

function optionalHasHop(in value: Option<ExpressionSyntax>, in hops: Set<usize>): boolean {
  match (in value) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        for (const node of tree.nodes) {
          if (hops.has(node.offset)
            && (node.kind == ExpressionKind.awaitExpression || node.kind == ExpressionKind.spawnExpression)) return true;
        }
      }
      none => {}
    }
    none => {}
  }
  return false;
}

// Each checked awaited hop, an `await f()` or `task f()` whose callee runs on
// thread.main, becomes the placed call `await on thread.main f()` it was
// checked as, so lowering meets only that form.
function placeAwaitedHops(inout value: Option<ExpressionSyntax>, in fold: CompileTimeFold): void {
  let syntax = match (in value) {
    some(syntax) => copy syntax;
    none => return;
  };
  let tree = match (in syntax.tree) {
    some(tree) => copy tree;
    none => return;
  };
  const count = tree.nodes.length;
  let index: usize = 0;
  while (index < count) {
    const kind = tree.nodes[index].kind;
    if ((kind == ExpressionKind.awaitExpression || kind == ExpressionKind.spawnExpression)
      && tree.nodes[index].children.length == 1 && fold.hops.has(tree.nodes[index].offset)) {
      const call = tree.nodes[index].children[0];
      let namespace = hopNode(tree.nodes[index], ExpressionKind.identifierExpression, fold.threadName, Array<usize>());
      const namespaceIndex = tree.nodes.length;
      tree.nodes.push(namespace);
      let memberChildren = Array<usize>();
      memberChildren.push(namespaceIndex);
      let executor = hopNode(tree.nodes[index], ExpressionKind.memberExpression, "main", memberChildren);
      const executorIndex = tree.nodes.length;
      tree.nodes.push(executor);
      let onNode = hopNode(tree.nodes[index], ExpressionKind.executorOnExpression, "", Array<usize>());
      const onIndex = tree.nodes.length;
      tree.nodes.push(onNode);
      let children = Array<usize>();
      children.push(onIndex);
      children.push(executorIndex);
      children.push(call);
      let labels = Array<String>();
      labels.push("");
      labels.push("");
      labels.push("call");
      tree.nodes[index].value = kind == ExpressionKind.spawnExpression ? "spawn" : "await";
      tree.nodes[index].kind = ExpressionKind.executorPlacementExpression;
      tree.nodes[index].children = children;
      tree.nodes[index].labels = labels;
    }
    index = index + 1;
  }
  syntax.tree = Option.some(tree);
  value = Option.some(syntax);
}

function hopNode(in at: ExpressionNode, kind: ExpressionKind, in value: String, in children: Array<usize>): ExpressionNode {
  return ExpressionNode({
    kind,
    value: copy value,
    optionalAccess: false,
    children: copy children,
    statements: Array<usize>(),
    labels: Array<String>(),
    typeReferences: Array<TypeReference>(),
    offset: at.offset,
    line: at.line,
    column: at.column,
  });
}

function foldOptionalFacts(inout value: Option<ExpressionSyntax>, in fold: CompileTimeFold): void {
  if (!optionalReadsFact(value, fold.reads)) return;
  let syntax = match (in value) {
    some(syntax) => copy syntax;
    none => return;
  };
  foldSyntaxFacts(inout syntax, fold);
  value = Option.some(syntax);
}

function foldSyntaxFacts(inout syntax: ExpressionSyntax, in fold: CompileTimeFold): void {
  let tree = match (in syntax.tree) {
    some(tree) => copy tree;
    none => return;
  };
  let index: usize = 0;
  while (index < tree.nodes.length) {
    if (nodeReadsFact(tree, index, fold.reads)) {
      const fact = identifierLookupName(tree.nodes[index].value);
      const value = fold.targetReads.has(tree.nodes[tree.nodes[index].children[0]].offset)
        ? targetFactValue(fold.platform, fold.architecture, fact)
        : buildFactValue(fact, fold.release);
      tree.nodes[index].kind = ExpressionKind.booleanExpression;
      tree.nodes[index].value = value ? "true" : "false";
      tree.nodes[index].children = Array<usize>();
    }
    index = index + 1;
  }
  syntax.tree = Option.some(tree);
}

// A checked `if comptime` condition's value: the checker allowed only these
// forms, and only module-scope names in them.
function compileTimeValue(
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  release: boolean,
  depth: usize
): boolean {
  if (depth > 64) return false;
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.booleanExpression) return node.value == "true";
  if (node.kind == ExpressionKind.unaryExpression && node.children.length == 1) {
    return !compileTimeValue(modules, graph, moduleIndex, tree, node.children[0], release, depth);
  }
  if (node.kind == ExpressionKind.binaryExpression && node.children.length == 2) {
    const left = compileTimeValue(modules, graph, moduleIndex, tree, node.children[0], release, depth);
    if (node.value == "&&") {
      return left && compileTimeValue(modules, graph, moduleIndex, tree, node.children[1], release, depth);
    }
    return left || compileTimeValue(modules, graph, moduleIndex, tree, node.children[1], release, depth);
  }
  if (node.kind == ExpressionKind.identifierExpression) {
    const name = identifierLookupName(node.value);
    return constantValue(modules, graph, moduleIndex, name, release, depth + 1);
  }
  if (node.kind == ExpressionKind.memberExpression && node.children.length == 1) {
    const owner = identifierLookupName(tree.nodes[node.children[0]].value);
    const member = identifierLookupName(node.value);
    if (namesBuildFacts(modules[moduleIndex], owner)) return buildFactValue(member, release);
    if (namesTargetFacts(modules[moduleIndex].program, owner)) {
      return targetFactValue(modules[moduleIndex].targetPlatform, modules[moduleIndex].targetArchitecture, member);
    }
    const symbolIndex = moduleSymbolIndex(graph.modules[moduleIndex], owner);
    if (symbolIndex >= graph.modules[moduleIndex].symbols.length) return false;
    return match (in graph.modules[moduleIndex].symbols[symbolIndex].targetModule) {
      some(target) => constantValue(modules, graph, target, member, release, depth + 1);
      none => false;
    };
  }
  return false;
}

function constantValue(
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  moduleIndex: usize,
  in name: String,
  release: boolean,
  depth: usize
): boolean {
  if (depth > 64 || moduleIndex >= modules.length || moduleIndex >= graph.modules.length) return false;
  const symbolIndex = moduleSymbolIndex(graph.modules[moduleIndex], name);
  if (symbolIndex >= graph.modules[moduleIndex].symbols.length) return false;
  const symbol = view graph.modules[moduleIndex].symbols[symbolIndex];
  if (symbol.kind == ModuleSymbolKind.importedSymbol) {
    return match (in symbol.targetModule) {
      some(target) => constantValue(modules, graph, target, symbol.importedName, release, depth + 1);
      none => false;
    };
  }
  for (const constant of modules[moduleIndex].program.constants) {
    if (constant.name != name) continue;
    return match (in constant.initializer.tree) {
      some(tree) => compileTimeValue(modules, graph, moduleIndex, tree, tree.root, release, depth + 1);
      none => false;
    };
  }
  return false;
}
