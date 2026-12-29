import {
  AggregateDeclaration,
  ConstructorDeclaration,
  DeinitDeclaration,
  ExpressionKind,
  ExpressionSyntax,
  ExpressionTree,
  FunctionDeclaration,
  Parameter,
  Statement,
  StatementArena,
  StatementKind,
} from "./parser.zs";
import { hasFailedName } from "./failed-declarations.zs";
import { ParsedModule } from "./module-symbols.zs";
import {
  ErrorReport,
  ModuleResolveError,
  ModuleResolveErrorKind,
  ModuleSymbol,
  moduleResolutionError,
  reportUnresolved,
} from "./semantic-model.zs";
import { constantHoldsData } from "./semantic-type-validation.zs";

export function isPublicCAbiReservedWord(in name: String): boolean {
  return name == "alignas"
    || name == "alignof"
    || name == "and"
    || name == "and_eq"
    || name == "asm"
    || name == "atomic_cancel"
    || name == "atomic_commit"
    || name == "atomic_noexcept"
    || name == "auto"
    || name == "bitand"
    || name == "bitor"
    || name == "bool"
    || name == "break"
    || name == "case"
    || name == "catch"
    || name == "char"
    || name == "char8_t"
    || name == "char16_t"
    || name == "char32_t"
    || name == "class"
    || name == "compl"
    || name == "concept"
    || name == "const"
    || name == "consteval"
    || name == "constexpr"
    || name == "constinit"
    || name == "const_cast"
    || name == "continue"
    || name == "co_await"
    || name == "co_return"
    || name == "co_yield"
    || name == "decltype"
    || name == "default"
    || name == "delete"
    || name == "do"
    || name == "double"
    || name == "dynamic_cast"
    || name == "else"
    || name == "enum"
    || name == "explicit"
    || name == "export"
    || name == "extern"
    || name == "false"
    || name == "final"
    || name == "float"
    || name == "for"
    || name == "friend"
    || name == "goto"
    || name == "if"
    || name == "import"
    || name == "inline"
    || name == "int"
    || name == "long"
    || name == "module"
    || name == "mutable"
    || name == "namespace"
    || name == "new"
    || name == "noexcept"
    || name == "not"
    || name == "not_eq"
    || name == "nullptr"
    || name == "operator"
    || name == "or"
    || name == "or_eq"
    || name == "override"
    || name == "private"
    || name == "protected"
    || name == "public"
    || name == "reflexpr"
    || name == "register"
    || name == "reinterpret_cast"
    || name == "requires"
    || name == "restrict"
    || name == "return"
    || name == "short"
    || name == "signed"
    || name == "sizeof"
    || name == "static"
    || name == "static_assert"
    || name == "static_cast"
    || name == "struct"
    || name == "switch"
    || name == "synchronized"
    || name == "template"
    || name == "this"
    || name == "thread_local"
    || name == "throw"
    || name == "true"
    || name == "try"
    || name == "typedef"
    || name == "typeid"
    || name == "typename"
    || name == "typeof"
    || name == "typeof_unqual"
    || name == "union"
    || name == "unsigned"
    || name == "using"
    || name == "virtual"
    || name == "void"
    || name == "volatile"
    || name == "wchar_t"
    || name == "while"
    || name == "xor"
    || name == "xor_eq"
    || name == "_Alignas"
    || name == "_Alignof"
    || name == "_Atomic"
    || name == "_BitInt"
    || name == "_Bool"
    || name == "_Complex"
    || name == "_Decimal32"
    || name == "_Decimal64"
    || name == "_Decimal128"
    || name == "_Generic"
    || name == "_Imaginary"
    || name == "_Noreturn"
    || name == "_Static_assert"
    || name == "_Thread_local";
}

function copyBindings(in bindings: Array<String>): Array<String> {
  let copied = Array<String>();
  for (const binding of bindings) {
    copied.push(binding.copyBytes(0, binding.byteLength));
  }
  return copied;
}

function copyIndices(in indices: Array<usize>): Array<usize> {
  let copied = Array<usize>();
  for (const index of indices) {
    copied.push(index);
  }
  return copied;
}

function identifierLookupName(in name: String): String {
  let index: usize = 0;
  while (index < name.byteLength) {
    if (name.byteAt(index) == 60) return name.copyBytes(0, index);
    index = index + 1;
  }
  return name.copyBytes(0, name.byteLength);
}

function qualifiedTypeBase(in name: String): String {
  let index: usize = 0;
  while (index < name.byteLength) {
    if (name.byteAt(index) == 46) return name.copyBytes(0, index);
    index = index + 1;
  }
  return name.copyBytes(0, name.byteLength);
}

function isNumericTypeName(in name: String): boolean {
  return name == "i8"
    || name == "i16"
    || name == "i32"
    || name == "i64"
    || name == "u8"
    || name == "u16"
    || name == "u32"
    || name == "u64"
    || name == "isize"
    || name == "usize"
    || name == "f32"
    || name == "f64";
}

function isIntrinsicName(in name: String): boolean {
  return name == "Array"
    || name == "Option"
    || name == "Result"
    || name == "Weak"
    || name == "String"
    || isNumericTypeName(name);
}

function hasName(
  in bindings: Array<String>,
  in symbols: Array<ModuleSymbol>,
  in name: String
): boolean {
  const lookup = identifierLookupName(name);
  if (isIntrinsicName(lookup)) return true;
  for (const binding of bindings) {
    if (binding == lookup) return true;
  }
  for (const symbol of symbols) {
    if (symbol.name == lookup) return true;
  }
  return false;
}

function requireKnownName(
  in module: ParsedModule,
  in symbols: Array<ModuleSymbol>,
  in bindings: Array<String>,
  in name: String,
  line: usize,
  column: usize,
  inout report: ErrorReport
): void throws ModuleResolveError {
  if (hasName(bindings, symbols, name)) return;
  const lookup = identifierLookupName(name);
  let error = moduleResolutionError(
    ModuleResolveErrorKind.unknownName,
    module.path,
    `unknown name ${lookup}`,
    line,
    column
  );
  error.dependent = hasFailedName(module.program.failedNames, lookup);
  try reportUnresolved(error, inout report);
}

function addMatchBindings(
  in tree: ExpressionTree,
  index: usize,
  inout bindings: Array<String>
): void {
  const kind = tree.nodes[index].kind;
  const value = tree.nodes[index].value.copyBytes(0, tree.nodes[index].value.byteLength);
  const children = copyIndices(tree.nodes[index].children);
  if (kind == ExpressionKind.matchBindingExpression) {
    bindings.push(value);
    return;
  }
  for (const child of children) {
    addMatchBindings(tree, child, inout bindings);
  }
}

function resolveExpressionNode(
  in module: ParsedModule,
  in symbols: Array<ModuleSymbol>,
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<String>,
  inout report: ErrorReport
): void throws ModuleResolveError {
  const kind = tree.nodes[index].kind;
  const value = tree.nodes[index].value.copyBytes(0, tree.nodes[index].value.byteLength);
  const line = tree.nodes[index].line;
  const column = tree.nodes[index].column;
  const children = copyIndices(tree.nodes[index].children);
  const statements = copyIndices(tree.nodes[index].statements);
  if (
    kind == ExpressionKind.identifierExpression
    || kind == ExpressionKind.argumentBindingExpression
  ) {
    try requireKnownName(module, symbols, bindings, value, line, column, inout report);
    return;
  }
  if (
    kind == ExpressionKind.newExpression
    || kind == ExpressionKind.variantExpression
  ) {
    const typeName = identifierLookupName(value);
    const typeRoot = qualifiedTypeBase(typeName);
    try requireKnownName(module, symbols, bindings, typeRoot, line, column, inout report);
  }
  if (kind == ExpressionKind.closureExpression) {
    let closureBindings = copyBindings(bindings);
    for (const child of children) {
      if (tree.nodes[child].kind == ExpressionKind.closureParameterExpression) {
        closureBindings.push(
          tree.nodes[child].value.copyBytes(0, tree.nodes[child].value.byteLength)
        );
      }
    }
    for (const child of children) {
      if (tree.nodes[child].kind == ExpressionKind.closureParameterExpression) continue;
      try resolveExpressionNode(module, symbols, arena, tree, child, closureBindings, inout report);
    }
    try resolveStatementSequence(module, symbols, arena, statements, closureBindings, inout report);
    return;
  }
  if (kind == ExpressionKind.asyncScopeExpression) {
    // The handle of a named scope is a name inside its block only.
    let scopeBindings = copyBindings(bindings);
    if (value.byteLength > 0) scopeBindings.push(value.copyBytes(0, value.byteLength));
    try resolveStatementSequence(module, symbols, arena, statements, scopeBindings, inout report);
    return;
  }
  if (kind == ExpressionKind.matchExpression) {
    if (children.length > 0) {
      try resolveExpressionNode(module, symbols, arena, tree, children[0], bindings, inout report);
    }
    let childIndex: usize = 1;
    while (childIndex < children.length) {
      const armIndex = children[childIndex];
      const patterns = copyIndices(tree.nodes[armIndex].children);
      const armStatements = copyIndices(tree.nodes[armIndex].statements);
      let armBindings = copyBindings(bindings);
      for (const pattern of patterns) {
        addMatchBindings(tree, pattern, inout armBindings);
      }
      try resolveStatementSequence(module, symbols, arena, armStatements, armBindings, inout report);
      childIndex = childIndex + 1;
    }
    return;
  }
  if (kind == ExpressionKind.whileExpression && children.length == 3) {
    try resolveExpressionNode(module, symbols, arena, tree, children[0], bindings, inout report);
    try resolveStatementSequence(
      module,
      symbols,
      arena,
      tree.nodes[children[1]].statements,
      bindings,
      inout report
    );
    try resolveStatementSequence(
      module,
      symbols,
      arena,
      tree.nodes[children[2]].statements,
      bindings,
      inout report
    );
    return;
  }
  if (kind == ExpressionKind.forExpression && children.length == 4) {
    try resolveExpressionNode(module, symbols, arena, tree, children[1], bindings, inout report);
    let loopBindings = copyBindings(bindings);
    addMatchBindings(tree, children[0], inout loopBindings);
    try resolveStatementSequence(
      module,
      symbols,
      arena,
      tree.nodes[children[2]].statements,
      loopBindings,
      inout report
    );
    try resolveStatementSequence(
      module,
      symbols,
      arena,
      tree.nodes[children[3]].statements,
      bindings,
      inout report
    );
    return;
  }
  if (
    kind == ExpressionKind.matchArmExpression
    || kind == ExpressionKind.matchBindingExpression
    || kind == ExpressionKind.matchObjectFieldExpression
    || kind == ExpressionKind.forBindingExpression
    || kind == ExpressionKind.closureParameterExpression
    || kind == ExpressionKind.variantMarkerExpression
  ) return;
  for (const child of children) {
    try resolveExpressionNode(module, symbols, arena, tree, child, bindings, inout report);
  }
  try resolveStatementSequence(module, symbols, arena, statements, bindings, inout report);
}

function resolveExpression(
  in module: ParsedModule,
  in symbols: Array<ModuleSymbol>,
  in arena: StatementArena,
  in expression: ExpressionSyntax,
  in bindings: Array<String>,
  inout report: ErrorReport
): void throws ModuleResolveError {
  match (in expression.tree) {
    some(tree) => {
      const root = tree.root;
      try resolveExpressionNode(module, symbols, arena, tree, root, bindings, inout report);
    }
    none => {}
  }
}

function resolveOptionalExpression(
  in module: ParsedModule,
  in symbols: Array<ModuleSymbol>,
  in arena: StatementArena,
  in expression: Option<ExpressionSyntax>,
  in bindings: Array<String>,
  inout report: ErrorReport
): void throws ModuleResolveError {
  match (in expression) {
    some(value) => try resolveExpression(module, symbols, arena, value, bindings, inout report);
    none => {}
  }
}

function resolveStatement(
  in module: ParsedModule,
  in symbols: Array<ModuleSymbol>,
  in arena: StatementArena,
  index: usize,
  inout bindings: Array<String>,
  inout report: ErrorReport
): void throws ModuleResolveError {
  const enclosing = report.place;
  report.place = arena.nodes[index].offset;
  try resolveOptionalExpression(module, symbols, arena, arena.nodes[index].expression, bindings, inout report);
  try resolveOptionalExpression(module, symbols, arena, arena.nodes[index].secondExpression, bindings, inout report);
  report.place = enclosing;

  if (arena.nodes[index].kind == StatementKind.variableStatement) {
    bindings.push(arena.nodes[index].name.copyBytes(0, arena.nodes[index].name.byteLength));
    return;
  }
  if (arena.nodes[index].kind == StatementKind.destructureStatement) {
    for (const binding of arena.nodes[index].objectBindings) {
      bindings.push(binding.bindingName.copyBytes(0, binding.bindingName.byteLength));
    }
    for (const binding of arena.nodes[index].arrayBindings) {
      if (binding.bindingName.byteLength > 0) {
        bindings.push(binding.bindingName.copyBytes(0, binding.bindingName.byteLength));
      }
    }
    return;
  }
  if (
    arena.nodes[index].kind == StatementKind.forStatement
    || arena.nodes[index].kind == StatementKind.forAwaitStatement
    || arena.nodes[index].kind == StatementKind.forTryAwaitStatement
  ) {
    let loopBindings = copyBindings(bindings);
    if (arena.nodes[index].name.byteLength > 0) {
      loopBindings.push(arena.nodes[index].name.copyBytes(0, arena.nodes[index].name.byteLength));
    }
    for (const binding of arena.nodes[index].objectBindings) {
      loopBindings.push(binding.bindingName.copyBytes(0, binding.bindingName.byteLength));
    }
    try resolveStatementSequence(module, symbols, arena, arena.nodes[index].children, loopBindings, inout report);
    return;
  }
  if (arena.nodes[index].kind == StatementKind.asyncScopeStatement) {
    let scopeBindings = copyBindings(bindings);
    if (arena.nodes[index].name.byteLength > 0) {
      scopeBindings.push(arena.nodes[index].name.copyBytes(0, arena.nodes[index].name.byteLength));
    }
    try resolveStatementSequence(module, symbols, arena, arena.nodes[index].children, scopeBindings, inout report);
    return;
  }
  if (arena.nodes[index].kind == StatementKind.unsafeStatement) {
    let unsafeBindings = copyBindings(bindings);
    try resolveStatementSequence(module, symbols, arena, arena.nodes[index].children, unsafeBindings, inout report);
    return;
  }
  try resolveStatementSequence(module, symbols, arena, arena.nodes[index].children, bindings, inout report);
}

function resolveStatementSequence(
  in module: ParsedModule,
  in symbols: Array<ModuleSymbol>,
  in arena: StatementArena,
  in indices: Array<usize>,
  in inherited: Array<String>,
  inout report: ErrorReport
): void throws ModuleResolveError {
  let bindings = copyBindings(inherited);
  for (const index of indices) {
    try resolveStatement(module, symbols, arena, index, inout bindings, inout report);
  }
}

function parameterBindings(in parameters: Array<Parameter>): Array<String> {
  let bindings = Array<String>();
  for (const parameter of parameters) {
    bindings.push(parameter.name.copyBytes(0, parameter.name.byteLength));
  }
  return bindings;
}

function resolveFunctionNames(
  in module: ParsedModule,
  in symbols: Array<ModuleSymbol>,
  in declaration: FunctionDeclaration,
  includeThis: boolean,
  includeSuper: boolean,
  inout report: ErrorReport
): void throws ModuleResolveError {
  // A parameter default runs in the caller's call, before the body: it sees
  // no parameters and no `this`, as a field default sees no fields.
  const noBindings = Array<String>();
  for (const parameter of declaration.parameters) {
    report.place = parameter.offset;
    try resolveOptionalExpression(module, symbols, parameter.defaultStatements, parameter.defaultValue, noBindings,
      inout report);
  }
  let bindings = parameterBindings(declaration.parameters);
  if (includeThis && !declaration.staticMethod) bindings.push("this");
  if (includeSuper && !declaration.staticMethod) bindings.push("super");
  try resolveStatementSequence(module, symbols, declaration.body, declaration.body.roots, bindings, inout report);
}

function resolveConstructorNames(
  in module: ParsedModule,
  in symbols: Array<ModuleSymbol>,
  in declaration: ConstructorDeclaration,
  includeSuper: boolean,
  inout report: ErrorReport
): void throws ModuleResolveError {
  let bindings = parameterBindings(declaration.parameters);
  bindings.push("this");
  if (includeSuper) bindings.push("super");
  try resolveStatementSequence(module, symbols, declaration.body, declaration.body.roots, bindings, inout report);
}

function resolveDeinitNames(
  in module: ParsedModule,
  in symbols: Array<ModuleSymbol>,
  in declaration: DeinitDeclaration,
  inout report: ErrorReport
): void throws ModuleResolveError {
  // The arena includes nested statement/expression blocks, including
  // unreachable ones. A deinitializer must always finish its cleanup body.
  for (const statement of declaration.body.nodes) {
    let forbidden = "";
    if (statement.kind == StatementKind.returnStatement) forbidden = "return";
    else if (statement.kind == StatementKind.throwStatement) forbidden = "throw";
    else if (statement.kind == StatementKind.yieldStatement) forbidden = "yield";
    else if (statement.kind == StatementKind.selectStatement) forbidden = "select";
    if (forbidden.byteLength == 0) continue;
    report.place = statement.offset;
    try reportUnresolved(moduleResolutionError(
      ModuleResolveErrorKind.typeMismatch, module.path,
      `deinit cannot contain "${forbidden}"`, statement.line, statement.column
    ), inout report);
  }
  let bindings = Array<String>();
  bindings.push("this");
  try resolveStatementSequence(module, symbols, declaration.body, declaration.body.roots, bindings, inout report);
}

export function resolveAggregateNames(
  in module: ParsedModule,
  in symbols: Array<ModuleSymbol>,
  in declaration: AggregateDeclaration,
  inout report: ErrorReport
): void throws ModuleResolveError {
  const nativeSubclass = match (in declaration.nativeBase) { some(_) => true; none => false; };
  // A field default has no locals in scope, not even sibling fields: it runs
  // wherever the aggregate is built.
  const noBindings = Array<String>();
  for (const field of declaration.fields) {
    report.place = field.offset;
    try resolveOptionalExpression(module, symbols, field.defaultStatements, field.defaultValue, noBindings,
      inout report);
  }
  for (const initializer of declaration.constructors) {
    try resolveConstructorNames(module, symbols, initializer, nativeSubclass, inout report);
  }
  for (const method of declaration.methods) {
    try resolveFunctionNames(module, symbols, method, true, nativeSubclass, inout report);
  }
  match (in declaration.deinitializer) {
    some(deinitializer) => try resolveDeinitNames(module, symbols, deinitializer, inout report);
    none => {}
  }
}

// A block in a constant's value, which requireConstantValue refuses.
function holdsStatements(in expression: ExpressionSyntax): boolean {
  match (in expression.tree) {
    some(tree) => for (const node of tree.nodes) {
      if (node.statements.length > 0) return true;
    }
    none => {}
  }
  return false;
}

// Checks every name in the module's bodies and defaults. An error in one is
// recorded in a report that collects, and thrown otherwise.
export function validateModuleNames(
  in module: ParsedModule,
  in symbols: Array<ModuleSymbol>,
  inout report: ErrorReport
): void throws ModuleResolveError {
  const noBindings = Array<String>();
  const noStatements = StatementArena({ nodes: Array<Statement>(), roots: Array<usize>() });
  for (const declaration of module.program.constants) {
    if (!constantHoldsData(module, declaration) || holdsStatements(declaration.initializer)) continue;
    report.place = declaration.offset;
    try resolveExpression(module, symbols, noStatements, declaration.initializer, noBindings, inout report);
  }
  for (const declaration of module.program.functions) {
    try resolveFunctionNames(module, symbols, declaration, false, false, inout report);
  }
  for (const declaration of module.program.aggregates) {
    try resolveAggregateNames(module, symbols, declaration, inout report);
  }
}
