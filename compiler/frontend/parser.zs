import { Token, TokenKind, tokenKindName } from "./lexer.zs";
import { TextBuffer } from "std/text";
import { normalizeNumericLiteral } from "./numeric-literal.zs";

export enum DeclarationKind {
  importDeclaration,
  constantDeclaration,
  functionDeclaration,
  structDeclaration,
  classDeclaration,
  traitDeclaration,
  typeAliasDeclaration,
  enumDeclaration,
}

export struct Declaration {
  kind: DeclarationKind;
  name: String;
  exported: boolean;
  packageVisible: boolean;
  asynchronous: boolean;
  offset: usize;
  line: usize;
  column: usize;
}

export enum ParameterMode {
  value,
  input,
  inputOutput,
  output,
}

export enum ReceiverMode {
  none,
  inputOutput,
  move,
}

export enum Visibility {
  publicVisibility,
  internalVisibility,
  privateVisibility,
}

export struct TypeReference {
  name: String;
  references: Array<TypeNameReference>;
  offset: usize;
  line: usize;
  column: usize;
}

export struct TypeNameReference {
  name: String;
  offset: usize;
  line: usize;
  column: usize;
}

export struct TypeParameter {
  name: String;
  constraints: Array<TypeReference>;
  offset: usize;
  line: usize;
  column: usize;
}

export struct Parameter {
  name: String;
  mode: ParameterMode;
  type: TypeReference;
  offset: usize;
  line: usize;
  column: usize;
  // `name: Type = value`: evaluated at each call that omits the argument.
  defaultValue: Option<ExpressionSyntax> = Option<ExpressionSyntax>.none;
  defaultStatements: StatementArena = StatementArena({
    nodes: Array<Statement>(),
    roots: Array<usize>(),
  });
}

export enum StatementKind {
  variableStatement,
  destructureStatement,
  assignmentStatement,
  returnStatement,
  throwStatement,
  yieldStatement,
  selectStatement,
  expressionStatement,
  blockStatement,
  ifStatement,
  whileStatement,
  forStatement,
  forAwaitStatement,
  forTryAwaitStatement,
  matchStatement,
  unsafeStatement,
  asyncScopeStatement,
  breakStatement,
  continueStatement,
}

export struct ObjectBinding {
  fieldName: String;
  bindingName: String;
  fieldOffset: usize;
  fieldLine: usize;
  fieldColumn: usize;
  bindingOffset: usize;
  bindingLine: usize;
  bindingColumn: usize;
}

export enum ArrayBindingKind {
  binding,
  discard,
  rest,
}

export struct ArrayBinding {
  kind: ArrayBindingKind;
  bindingName: String;
  offset: usize;
  line: usize;
  column: usize;
  bindingOffset: usize;
  bindingLine: usize;
  bindingColumn: usize;
}

export enum ExpressionKind {
  identifierExpression,
  numberExpression,
  stringExpression,
  booleanExpression,
  nullExpression,
  templateTextExpression,
  templateExpression,
  closureParameterExpression,
  closureExpression,
  arrayExpression,
  objectExpression,
  memberExpression,
  callExpression,
  indexExpression,
  unaryExpression,
  binaryExpression,
  conditionalExpression,
  newExpression,
  variantMarkerExpression,
  variantExpression,
  argumentBindingExpression,
  argumentReferenceExpression,
  weakExpression,
  tryExpression,
  attemptExpression,
  awaitExpression,
  spawnExpression,
  matchExpression,
  matchArmExpression,
  matchBindingExpression,
  matchObjectFieldExpression,
  ifExpression,
  unsafeExpression,
  whileExpression,
  forExpression,
  forBindingExpression,
  valueBlockExpression,
  executorPlacementExpression,
  executorOnExpression,
  executorCaptureExpression,
  // `raw c using (in a, inout b, out c): T { source }`: value is the native
  // source; labels are the language and the source's line and column;
  // children are the operands as capability arguments; the type is T.
  rawExpression,
  // `async scope [name] { ... select value; }` as a value.
  asyncScopeExpression,
  // Added after checking, never parsed: an argument a call left off, as a
  // call of the hidden function (value) that evaluates its default.
  defaultArgumentExpression,
}

export struct ExpressionNode {
  kind: ExpressionKind;
  value: String;
  optionalAccess: boolean;
  children: Array<usize>;
  statements: Array<usize>;
  labels: Array<String>;
  typeReferences: Array<TypeReference>;
  offset: usize;
  line: usize;
  column: usize;
  // A call or `new` expression: the offset just past its closing `)`.
  endOffset: usize = 0;
  syntheticPackageIdentity: String = "";
  // Set on a node lowering makes or retypes: its type, where no checker
  // evidence at its position says so.
  syntheticType: String = "";
}

export struct ExpressionTree {
  nodes: Array<ExpressionNode>;
  root: usize;
}

export struct ExpressionSyntax {
  tokens: String;
  assignment: boolean;
  tree: Option<ExpressionTree>;
  offset: usize;
  line: usize;
  column: usize;
}

export struct Statement {
  kind: StatementKind;
  mutableBinding: boolean;
  name: String;
  nameOffset: usize;
  nameLine: usize;
  nameColumn: usize;
  typeAnnotation: Option<TypeReference>;
  expression: Option<ExpressionSyntax>;
  secondExpression: Option<ExpressionSyntax>;
  objectBindings: Array<ObjectBinding>;
  arrayBindings: Array<ArrayBinding> = Array<ArrayBinding>();
  children: Array<usize>;
  offset: usize;
  line: usize;
  column: usize;
  // `dispatch while`: where the mark is, or line 0 for an ordinary loop
  // (docs/dispatch-loop-design.md).
  dispatchLine: usize = 0;
  dispatchColumn: usize = 0;
  // `if comptime (...)`: the condition is known at compile time, and only
  // the live branch is lowered (comptime.zs).
  compileTime: boolean = false;
}

export struct StatementArena {
  nodes: Array<Statement>;
  roots: Array<usize>;
}

export struct FunctionDeclaration {
  name: String;
  testDeclaration: boolean;
  testName: String;
  nativeCExport: boolean;
  // `@abi(c, name: "...")`: the C symbol when it differs from the Z name.
  nativeCName: String = "";
  asynchronous: boolean;
  staticMethod: boolean;
  overrideMethod: boolean = false;
  // `inline` (inlined into every caller) or `cold` (kept out of line, placed
  // apart, optimized for size), with the mark's position for diagnostics.
  optimization: String = "";
  optimizationLine: usize = 0;
  optimizationColumn: usize = 0;
  visibility: Visibility;
  typeParameters: Array<TypeParameter>;
  receiverMode: ReceiverMode;
  parameters: Array<Parameter>;
  returnType: TypeReference;
  errorType: Option<TypeReference>;
  executorAffinity: String;
  threadContract: String;
  objectiveCSelector: String = "";
  rawLanguage: String = "";
  rawSource: String = "";
  rawLine: usize = 0;
  rawColumn: usize = 0;
  // Nonzero when lowering synthesized this function from a closure body: the
  // closure's source offset. Such a function always runs as a general frame.
  liftedFromOffset: usize = 0;
  // `@if(...)` on a class or struct method: loading keeps it only where the
  // condition holds.
  condition: Option<ExpressionSyntax> = Option<ExpressionSyntax>.none;
  body: StatementArena;
  offset: usize;
  line: usize;
  column: usize;
}

export struct FieldDeclaration {
  name: String;
  type: TypeReference;
  executorAffinity: String;
  optionalField: boolean;
  defaultValue: Option<ExpressionSyntax>;
  defaultStatements: StatementArena;
  visibility: Visibility;
  readonlyField: boolean;
  // `@if(...)` on the field: loading keeps it only where the condition holds.
  condition: Option<ExpressionSyntax> = Option<ExpressionSyntax>.none;
  offset: usize;
  line: usize;
  column: usize;
}

export struct ConstructorDeclaration {
  visibility: Visibility;
  parameters: Array<Parameter>;
  errorType: Option<TypeReference>;
  body: StatementArena;
  offset: usize;
  line: usize;
  column: usize;
}

export struct DeinitDeclaration {
  threadContract: String = "";
  body: StatementArena;
  offset: usize;
  line: usize;
  column: usize;
}

export struct AggregateDeclaration {
  kind: DeclarationKind;
  name: String;
  nativeCLayout: boolean;
  // `@abi(c, name: "...")`: the C type name when it differs from the Z name.
  nativeCName: String = "";
  nativeBase: Option<TypeReference> = Option<TypeReference>.none;
  typeParameters: Array<TypeParameter>;
  executorAffinity: String;
  implementedTraits: Array<TypeReference>;
  fields: Array<FieldDeclaration>;
  constructorDeclaration: Option<ConstructorDeclaration>;
  methods: Array<FunctionDeclaration>;
  deinitializer: Option<DeinitDeclaration>;
  offset: usize;
  line: usize;
  column: usize;
}

export struct TraitDeclaration {
  name: String;
  typeParameters: Array<TypeParameter>;
  // `trait View on thread.main`: every requirement runs on that executor, so
  // a trait value may hold an implementor bound to it.
  executorAffinity: String = "";
  methods: Array<FunctionDeclaration>;
  offset: usize;
  line: usize;
  column: usize;
}

export struct TypeAliasDeclaration {
  name: String;
  target: TypeReference;
  offset: usize;
  line: usize;
  column: usize;
}

export struct EnumVariant {
  name: String;
  payload: Option<TypeReference>;
  offset: usize;
  line: usize;
  column: usize;
}

export struct EnumDeclaration {
  name: String;
  nativeCLayout: boolean;
  // `@abi(c, name: "...")`: the C type name when it differs from the Z name.
  nativeCName: String = "";
  underlyingType: Option<TypeReference>;
  variants: Array<EnumVariant>;
  offset: usize;
  line: usize;
  column: usize;
}

export struct ImportBinding {
  importedName: String;
  localName: String;
  offset: usize;
  line: usize;
  column: usize;
}

export struct ImportDeclaration {
  // Set only by validated driver call adaptation, never by source parsing.
  // Name/visibility resolution includes the link; initialization order does not.
  generatedAdapterLink: boolean = false;
  // `export { name as alias } from "module";`: each binding's localName is
  // the name this module exports. It binds nothing in this module.
  reexport: boolean = false;
  moduleName: String;
  bindings: Array<ImportBinding>;
  selective: boolean;
  header: String;
  offset: usize;
  line: usize;
  column: usize;
}

export struct ModuleConstantDeclaration {
  name: String;
  typeAnnotation: Option<TypeReference>;
  initializer: ExpressionSyntax;
  offset: usize;
  line: usize;
  column: usize;
}

// How long each of a Program's lists was at one point in parsing, so a
// module-level `if comptime` branch names its items as ranges.
export struct ProgramMark {
  declarations: usize;
  imports: usize;
  reexports: usize;
  constants: usize;
  typeAliases: usize;
  functions: usize;
  aggregates: usize;
  traits: usize;
  enums: usize;
}

// One branch of a module-level `if comptime` chain; `else` has no condition.
export struct ModuleBranch {
  condition: Option<ExpressionSyntax>;
  start: ProgramMark;
  end: ProgramMark;
}

// A module-level `if comptime` chain. Loading keeps the live branch's items
// and drops the others before any import resolves.
export struct ModuleConditional {
  branches: Array<ModuleBranch>;
  // The chain and branch this one sits in, when it is nested.
  parent: Option<usize>;
  parentBranch: usize;
  // `@if(...)` on one declaration: a one-branch chain around it.
  attribute: boolean = false;
}

struct ModuleBlockFrame {
  conditional: usize;
  condition: Option<ExpressionSyntax>;
  start: ProgramMark;
  opening: Token;
}

export struct Program {
  declarations: Array<Declaration>;
  imports: Array<ImportDeclaration>;
  // `export { ... } from` declarations: dependencies that bind nothing here,
  // kept apart so no pass that reads `imports` treats them as bindings.
  reexports: Array<ImportDeclaration>;
  constants: Array<ModuleConstantDeclaration>;
  typeAliases: Array<TypeAliasDeclaration>;
  functions: Array<FunctionDeclaration>;
  aggregates: Array<AggregateDeclaration>;
  traits: Array<TraitDeclaration>;
  enums: Array<EnumDeclaration>;
  // Module-level `if comptime` chains, an outer chain before those inside it.
  // Their branches' items sit in the lists above until loading prunes them.
  conditionals: Array<ModuleConditional> = Array<ModuleConditional>();
  // The file uses a compiler attribute such as `@thread(main)`, whose thread
  // names are built in and need no `std/thread` import.
  threadAttributes: boolean = false;
}

export struct ParserError {
  message: String;
  offset: usize;
  line: usize;
  column: usize;
}

function snapshot(in token: Token): Token {
  return Token({
    kind: token.kind,
    text: token.text.copyBytes(0, token.text.byteLength),
    offset: token.offset,
    line: token.line,
    column: token.column,
  });
}

function fail(in token: Token, in message: String): ParserError {
  return ParserError({
    message: message.copyBytes(0, message.byteLength),
    offset: token.offset,
    line: token.line,
    column: token.column,
  });
}

function expect(
  in tokens: Array<Token>,
  inout current: usize,
  kind: TokenKind,
  in description: String
): Token throws ParserError {
  const token = snapshot(tokens[current]);
  if (token.kind != kind) throw fail(token, `expected ${description}, found ${token.text}`);
  current = current + 1;
  return token;
}

function expectKind(
  in tokens: Array<Token>,
  inout current: usize,
  kind: TokenKind,
  in description: String
): void throws ParserError {
  if (tokens[current].kind != kind) throw fail(tokens[current], `expected ${description}, found ${tokens[current].text}`);
  current = current + 1;
}

function expectEnumVariantName(
  in tokens: Array<Token>,
  inout current: usize
): Token throws ParserError {
  const token = snapshot(tokens[current]);
  if (
    token.kind != TokenKind.identifier
    && token.kind != TokenKind.onKeyword
  ) throw fail(token, `expected an enum variant name, found ${token.text}`);
  current = current + 1;
  return token;
}

function takeIf(in tokens: Array<Token>, inout current: usize, kind: TokenKind): boolean {
  if (tokens[current].kind != kind) return false;
  current = current + 1;
  return true;
}

function expectTypeGreater(
  in tokens: Array<Token>,
  inout current: usize,
  inout pendingGreater: usize
): void throws ParserError {
  if (pendingGreater > 0) {
    pendingGreater = pendingGreater - 1;
    return;
  }
  if (tokens[current].kind == TokenKind.greater) {
    current = current + 1;
    return;
  }
  if (tokens[current].kind == TokenKind.shiftRight) {
    current = current + 1;
    pendingGreater = pendingGreater + 1;
    return;
  }
  throw fail(tokens[current], "expected `>` to close a type argument list");
}

function parameterMode(in tokens: Array<Token>, inout current: usize): ParameterMode {
  if (takeIf(tokens, inout current, TokenKind.inKeyword)) return ParameterMode.input;
  if (takeIf(tokens, inout current, TokenKind.inoutKeyword)) return ParameterMode.inputOutput;
  if (takeIf(tokens, inout current, TokenKind.outKeyword)) return ParameterMode.output;
  return ParameterMode.value;
}

function parameterModeName(mode: ParameterMode): String {
  return match (mode) {
    value => "";
    input => "in ";
    inputOutput => "inout ";
    output => "out ";
  };
}

// `inline` and `cold` are keywords only directly before `function`: the
// mark taken, or an empty token when the next words are something else.
function takeOptimizationMark(in tokens: Array<Token>, inout current: usize): Token throws ParserError {
  const none = Token({ kind: TokenKind.identifier, text: "", offset: 0, line: 0, column: 0 });
  if (current + 1 >= tokens.length || tokens[current].kind != TokenKind.identifier) return none;
  if (tokens[current].text != "inline" && tokens[current].text != "cold") return none;
  const next = tokens[current + 1].kind;
  const markFollows = next == TokenKind.identifier
    && (tokens[current + 1].text == "inline" || tokens[current + 1].text == "cold");
  if (next != TokenKind.functionKeyword && next != TokenKind.asyncKeyword && !markFollows) return none;
  const mark = copy tokens[current];
  current = current + 1;
  if (next == TokenKind.asyncKeyword) throw fail(mark, `\`${mark.text}\` cannot modify an async function`);
  if (markFollows) throw fail(mark, "a function cannot be both `inline` and `cold`");
  return mark;
}

// `@thread(main)` or `@thread(any)` before a declaration or a function type.
// The argument names a built-in thread, so it needs no `std/thread` import.
struct Attribute {
  value: String;
  token: Token;
  // `@abi(c, name: "...")`.
  cName: String = "";
}

// The C spelling of an `@abi(c)` declaration: its `name:`, else its Z name.
export function nativeCSpelling(in name: String, in cName: String): String {
  if (cName.byteLength > 0) return cName.copyBytes(0, cName.byteLength);
  return name.copyBytes(0, name.byteLength);
}

function isCIdentifier(in text: String): boolean {
  if (text.byteLength == 0) return false;
  let index: usize = 0;
  while (index < text.byteLength) {
    const byte = text.byteAt(index);
    const letter = (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122) || byte == 95;
    const digit = byte >= 48 && byte <= 57;
    if (!letter && !(digit && index > 0)) return false;
    index = index + 1;
  }
  return true;
}

// The compiler attributes written before one declaration. An absent attribute
// has an empty value.
struct Attributes {
  thread: Attribute;
  abi: Attribute;
  raw: Attribute;
  // `@if(...)`: the declaration exists only where the condition holds.
  condition: Attribute;
  conditionExpression: Option<ExpressionSyntax> = Option<ExpressionSyntax>.none;
}

function parseAttributes(in tokens: Array<Token>, inout current: usize): Attributes throws ParserError {
  let result = Attributes({
    thread: Attribute({ value: "", token: snapshot(tokens[current]) }),
    abi: Attribute({ value: "", token: snapshot(tokens[current]) }),
    raw: Attribute({ value: "", token: snapshot(tokens[current]) }),
    condition: Attribute({ value: "", token: snapshot(tokens[current]) }),
  });
  while (tokens[current].kind == TokenKind.at) {
    const at = snapshot(tokens[current]);
    const first = current == 0;
    current = current + 1;
    if (tokens[current].kind == TokenKind.ifKeyword) {
      current = current + 1;
      if (result.condition.value.byteLength > 0) {
        throw fail(at, "a declaration can have only one `@if` attribute; join the conditions with `&&`");
      }
      try expectKind(tokens, inout current, TokenKind.leftParen, "`(` after `@if`");
      const conditionStart = current;
      const conditionEnd = try parenthesizedExpressionEnd(tokens, current, "`@if` condition");
      let nodes = Array<Statement>();
      const condition = try projectExpressionRange(tokens, conditionStart, conditionEnd, inout nodes);
      current = conditionEnd + 1;
      result.condition = Attribute({ value: "if", token: copy at });
      result.conditionExpression = Option.some(condition);
      try requireAdjacent(tokens, current, at, false);
      continue;
    }
    const name = try expect(tokens, inout current, TokenKind.identifier, "an attribute name after `@`");
    let accepted = "";
    let seen = false;
    if (name.text == "thread") {
      accepted = "`main` or `any`";
      seen = result.thread.value.byteLength > 0;
    } else if (name.text == "abi") {
      accepted = "`c`";
      seen = result.abi.value.byteLength > 0;
    } else if (name.text == "raw") {
      accepted = "`c`, `cpp`, or `objc`";
      seen = result.raw.value.byteLength > 0;
    } else {
      throw fail(name, `unknown attribute \`@${name.text}\`; the compiler attributes are \`@thread\`, \`@if\`, \`@abi\`, and \`@raw\``);
    }
    if (seen) throw fail(at, `a declaration can have only one \`@${name.text}\` attribute`);
    try expectKind(tokens, inout current, TokenKind.leftParen, `\`(\` after \`@${name.text}\``);
    const value = try expect(tokens, inout current, TokenKind.identifier, `${accepted} in \`@${name.text}(...)\``);
    let valid = value.text == "c";
    if (name.text == "thread") valid = value.text == "main" || value.text == "any";
    else if (name.text == "raw") valid = valid || value.text == "cpp" || value.text == "objc";
    if (!valid) throw fail(value, `\`@${name.text}\` takes ${accepted}`);
    let cName = "";
    if (name.text == "abi" && tokens[current].kind == TokenKind.comma) {
      current = current + 1;
      const label = try expect(tokens, inout current, TokenKind.identifier, "`name:` after `@abi(c,`");
      if (label.text != "name") throw fail(label, "`@abi(c, ...)` takes only `name: \"...\"`");
      try expectKind(tokens, inout current, TokenKind.colon, "`:` after `name`");
      const spelling = try expect(tokens, inout current, TokenKind.string, "a C name string after `name:`");
      if (!isCIdentifier(spelling.text)) {
        throw fail(spelling, "`name:` in `@abi(c, ...)` must be a C identifier: letters, digits, and `_`, not starting with a digit");
      }
      cName = spelling.text.copyBytes(0, spelling.text.byteLength);
    }
    try expectKind(tokens, inout current, TokenKind.rightParen, `\`)\` after the \`@${name.text}\` argument`);
    try requireAdjacent(tokens, current, at, first && name.text == "thread");
    const attribute = Attribute({ value: value.text.copyBytes(0, value.text.byteLength), token: at, cName });
    if (name.text == "thread") result.thread = attribute;
    else if (name.text == "abi") result.abi = attribute;
    else result.raw = attribute;
  }
  return result;
}

// A declaration starts on its attribute's line or the next, so an attribute
// never floats between members; doc comments go above the attributes. `first`
// is an `@thread` at the top of the file, likely a header missing its `;`.
function requireAdjacent(in tokens: Array<Token>, current: usize, in at: Token, first: boolean): void throws ParserError {
  const next = tokens[current].kind;
  if (next == TokenKind.eof || next == TokenKind.semicolon) return;
  if (tokens[current].line <= tokens[current - 1].line + 1) return;
  if (first) throw fail(at, "an attribute must sit directly above its declaration; to mark the whole file, write `@thread(main);`");
  throw fail(at, "an attribute must sit directly above its declaration, with no blank line or comment between them");
}

function rejectAttribute(in attribute: Attribute, in name: String, in target: String): void throws ParserError {
  if (attribute.value.byteLength > 0) throw fail(attribute.token, `\`@${name}\` cannot modify ${target}`);
}

// `@abi` and `@raw` apply only to top-level declarations.
function rejectNonThreadAttributes(in attributes: Attributes, in target: String): void throws ParserError {
  try rejectAttribute(attributes.abi, "abi", target);
  try rejectAttribute(attributes.raw, "raw", target);
}

function duplicateThread(in attribute: Attribute): ParserError {
  return fail(attribute.token, "write the thread once: keep `@thread(...)` and remove the `on thread...` suffix");
}

// A function's thread from its attribute, its `on` suffix, or the file's
// `@thread(main);` default.
function applyFunctionThread(
  inout declaration: FunctionDeclaration,
  in attribute: Attribute,
  fileDefault: boolean
): void throws ParserError {
  const suffixed = declaration.executorAffinity.byteLength > 0 || declaration.threadContract.byteLength > 0;
  if (attribute.value.byteLength == 0) {
    if (fileDefault && !suffixed) declaration.executorAffinity = "thread.main";
    return;
  }
  if (suffixed) throw duplicateThread(attribute);
  if (attribute.value == "main") declaration.executorAffinity = "thread.main";
  else declaration.threadContract = "thread.any";
}

// A type's affinity. `@thread(any)` on a type means it is not pinned to a
// thread, which also opts it out of the file's default.
function attributedTypeAffinity(
  in suffix: String,
  in attribute: Attribute,
  fileDefault: boolean
): String throws ParserError {
  if (attribute.value.byteLength == 0) {
    if (fileDefault && suffix.byteLength == 0) return "thread.main";
    return suffix.copyBytes(0, suffix.byteLength);
  }
  if (suffix.byteLength > 0) throw duplicateThread(attribute);
  if (attribute.value == "main") return "thread.main";
  return "";
}

function rejectThreadAttribute(in attribute: Attribute, in target: String): void throws ParserError {
  try rejectAttribute(attribute, "thread", target);
}

function rejectCondition(in attributes: Attributes, in target: String): void throws ParserError {
  try rejectAttribute(attributes.condition, "if", target);
}

function applyOptimizationMark(inout declaration: FunctionDeclaration, in mark: Token): void {
  if (mark.text.byteLength == 0) return;
  declaration.optimization = copy mark.text;
  declaration.optimizationLine = mark.line;
  declaration.optimizationColumn = mark.column;
}

function isPositiveInteger(in text: String): boolean {
  let current: usize = 0;
  let positive = false;
  while (current < text.byteLength) {
    const byte = text.byteAt(current);
    if (byte < 48 || byte > 57) return false;
    if (byte != 48) positive = true;
    current = current + 1;
  }
  return positive;
}

function appendTypeNameReferences(
  inout target: Array<TypeNameReference>,
  in source: Array<TypeNameReference>
): void {
  for (const reference of source) {
    target.push(TypeNameReference({
      name: reference.name.copyBytes(0, reference.name.byteLength),
      offset: reference.offset,
      line: reference.line,
      column: reference.column,
    }));
  }
}

function appendGenericArgumentReference(
  inout target: Array<TypeReference>,
  in type: TypeReference
): void {
  if (type.references.length < 2) return;
  let references = Array<TypeNameReference>();
  let index: usize = 1;
  while (index < type.references.length) {
    references.push(TypeNameReference({
      name: type.references[index].name.copyBytes(0, type.references[index].name.byteLength),
      offset: type.references[index].offset,
      line: type.references[index].line,
      column: type.references[index].column,
    }));
    index = index + 1;
  }
  target.push(TypeReference({
    name: type.name.copyBytes(0, type.name.byteLength),
    references,
    offset: type.offset,
    line: type.line,
    column: type.column,
  }));
}

function parseType(
  in tokens: Array<Token>,
  inout current: usize,
  inout pendingGreater: usize
): TypeReference throws ParserError {
  if (tokens[current].kind == TokenKind.readonlyKeyword) {
    const offset = tokens[current].offset;
    const line = tokens[current].line;
    const column = tokens[current].column;
    current = current + 1;
    const target = try parseType(tokens, inout current, inout pendingGreater);
    let references = Array<TypeNameReference>();
    appendTypeNameReferences(inout references, target.references);
    return TypeReference({
      name: `readonly ${target.name}`,
      references,
      offset,
      line,
      column,
    });
  }
  let attributeThread = "";
  let attributeToken = snapshot(tokens[current]);
  if (tokens[current].kind == TokenKind.at) {
    const attributes = try parseAttributes(tokens, inout current);
    try rejectNonThreadAttributes(attributes, "a type");
    try rejectCondition(attributes, "a type");
    attributeThread = attributes.thread.value.copyBytes(0, attributes.thread.value.byteLength);
    attributeToken = snapshot(attributes.thread.token);
    if (tokens[current].kind != TokenKind.asyncKeyword && tokens[current].kind != TokenKind.leftParen) {
      throw fail(attributeToken, "`@thread` in a type applies to a function type: `@thread(main) () => void`");
    }
  }
  const asynchronous = tokens[current].kind == TokenKind.asyncKeyword;
  if (asynchronous || tokens[current].kind == TokenKind.leftParen) {
    const start = snapshot(tokens[current]);
    if (asynchronous) {
      current = current + 1;
      try expectKind(tokens, inout current, TokenKind.leftParen, "`(` after `async` in a function type");
    } else {
      current = current + 1;
    }
    let output = TextBuffer();
    let references = Array<TypeNameReference>();
    if (asynchronous) output.append("async ");
    output.append("(");
    let first = true;
    while (tokens[current].kind != TokenKind.rightParen) {
      if (!first) {
        try expectKind(tokens, inout current, TokenKind.comma, "`,` between function-type parameters");
        if (tokens[current].kind == TokenKind.rightParen) break;
        output.append(", ");
      }
      first = false;
      const mode = parameterMode(tokens, inout current);
      const name = try expect(tokens, inout current, TokenKind.identifier, "a function-type parameter name");
      try expectKind(tokens, inout current, TokenKind.colon, "`:` after a function-type parameter name");
      const type = try parseType(tokens, inout current, inout pendingGreater);
      output.append(parameterModeName(mode));
      output.append(name.text);
      output.append(": ");
      output.append(type.name);
      appendTypeNameReferences(inout references, type.references);
    }
    try expectKind(tokens, inout current, TokenKind.rightParen, "`)` after function-type parameters");
    try expectKind(tokens, inout current, TokenKind.fatArrow, "`=>` in a function type");
    const returnType = try parseType(tokens, inout current, inout pendingGreater);
    output.append(") => ");
    output.append(returnType.name);
    appendTypeNameReferences(inout references, returnType.references);
    if (takeIf(tokens, inout current, TokenKind.throwsKeyword)) {
      const errorType = try parseType(tokens, inout current, inout pendingGreater);
      output.append(" throws ");
      output.append(errorType.name);
      appendTypeNameReferences(inout references, errorType.references);
    }
    if (takeIf(tokens, inout current, TokenKind.onKeyword)) {
      if (attributeThread.byteLength > 0) {
        throw fail(attributeToken, "write the thread once: keep `@thread(...)` and remove the `on thread...` suffix");
      }
      const namespace = try expect(tokens, inout current, TokenKind.identifier, "`thread` after `on` in a function type");
      try expectKind(tokens, inout current, TokenKind.dot, "`.` after `thread`");
      const member = try expect(tokens, inout current, TokenKind.identifier, "`main` or `any` after `thread.` in a function type");
      if (
        namespace.text != "thread"
        || (member.text != "main" && member.text != "any")
      ) {
        throw fail(namespace, "function types currently support only `on thread.main` and `on thread.any` callable contracts");
      }
      output.append(` on thread.${member.text}`);
    } else if (attributeThread.byteLength > 0) {
      output.append(` on thread.${attributeThread}`);
    }
    return TypeReference({
      name: output.finish(),
      references,
      offset: start.offset,
      line: start.line,
      column: start.column,
    });
  }

  const start = try expect(tokens, inout current, TokenKind.identifier, "a type name");
  if (start.text == "view") {
    const target = try parseType(tokens, inout current, inout pendingGreater);
    let references = Array<TypeNameReference>();
    appendTypeNameReferences(inout references, target.references);
    return TypeReference({
      name: `view ${target.name}`,
      references,
      offset: start.offset,
      line: start.line,
      column: start.column,
    });
  }

  let name = start.text.copyBytes(0, start.text.byteLength);
  let references = Array<TypeNameReference>();
  while (takeIf(tokens, inout current, TokenKind.dot)) {
    const member = try expect(tokens, inout current, TokenKind.identifier, "an imported type name");
    name = `${name}.${member.text}`;
  }
  references.push(TypeNameReference({
    name: name.copyBytes(0, name.byteLength),
    offset: start.offset,
    line: start.line,
    column: start.column,
  }));

  if (takeIf(tokens, inout current, TokenKind.less)) {
    let output = TextBuffer();
    output.append(name);
    output.append("<");
    let first = true;
    while (true) {
      if (!first) output.append(", ");
      first = false;
      const argument = try parseType(tokens, inout current, inout pendingGreater);
      output.append(argument.name);
      appendTypeNameReferences(inout references, argument.references);
      if (pendingGreater > 0) break;
      if (!takeIf(tokens, inout current, TokenKind.comma)) break;
      if (tokens[current].kind == TokenKind.greater || tokens[current].kind == TokenKind.shiftRight) break;
    }
    try expectTypeGreater(tokens, inout current, inout pendingGreater);
    output.append(">");
    name = output.finish();
  }

  while (takeIf(tokens, inout current, TokenKind.leftBracket)) {
    const length = try expect(tokens, inout current, TokenKind.number, "a fixed array length");
    const normalizedLength = normalizeNumericLiteral(length.text);
    if (!isPositiveInteger(normalizedLength)) throw fail(length, "a fixed array length must be a positive integer");
    let tooLarge = normalizedLength.byteLength > 16;
    if (normalizedLength.byteLength == 16) {
      const maximum = "9007199254740991";
      let digit: usize = 0;
      while (digit < 16) {
        if (normalizedLength.byteAt(digit) != maximum.byteAt(digit)) {
          tooLarge = normalizedLength.byteAt(digit) > maximum.byteAt(digit);
          break;
        }
        digit = digit + 1;
      }
    }
    if (tooLarge) {
      throw fail(length, "a fixed array length must not exceed 9007199254740991");
    }
    try expectKind(tokens, inout current, TokenKind.rightBracket, "`]` after a fixed array length");
    name = `${name}[${normalizedLength}]`;
  }

  if (takeIf(tokens, inout current, TokenKind.bitOr)) {
    try expectKind(tokens, inout current, TokenKind.nullKeyword, "`null` after `|` in an optional type");
    name = `${name} | null`;
  }

  return TypeReference({
    name,
    references,
    offset: start.offset,
    line: start.line,
    column: start.column,
  });
}

function parseTypeParameters(
  in tokens: Array<Token>,
  inout current: usize,
  inout pendingGreater: usize
): Array<TypeParameter> throws ParserError {
  let parameters = Array<TypeParameter>();
  if (!takeIf(tokens, inout current, TokenKind.less)) return parameters;
  while (true) {
    const name = try expect(tokens, inout current, TokenKind.identifier, "a type parameter name");
    let constraints = Array<TypeReference>();
    if (takeIf(tokens, inout current, TokenKind.colon)) {
      while (true) {
        const constraint = try parseType(tokens, inout current, inout pendingGreater);
        constraints.push(constraint);
        if (!takeIf(tokens, inout current, TokenKind.bitAnd)) break;
      }
    }
    parameters.push(TypeParameter({
      name: name.text.copyBytes(0, name.text.byteLength),
      constraints,
      offset: name.offset,
      line: name.line,
      column: name.column,
    }));
    if (!takeIf(tokens, inout current, TokenKind.comma)) break;
    if (tokens[current].kind == TokenKind.greater) break;
  }
  try expectTypeGreater(tokens, inout current, inout pendingGreater);
  return parameters;
}

function parseParameters(
  in tokens: Array<Token>,
  inout current: usize,
  inout pendingGreater: usize
): Array<Parameter> throws ParserError {
  let parameters = Array<Parameter>();
  if (tokens[current].kind == TokenKind.rightParen) return parameters;
  while (true) {
    const mode = parameterMode(tokens, inout current);
    const name = try expect(tokens, inout current, TokenKind.identifier, "a parameter name");
    try expectKind(tokens, inout current, TokenKind.colon, "`:` after a parameter name");
    const type = try parseType(tokens, inout current, inout pendingGreater);
    let defaultValue = Option<ExpressionSyntax>.none;
    let defaultNodes = Array<Statement>();
    if (takeIf(tokens, inout current, TokenKind.equal)) {
      const value = try scanParameterDefault(tokens, inout current, inout defaultNodes);
      defaultValue = Option.some(value);
    }
    parameters.push(Parameter({
      name: name.text.copyBytes(0, name.text.byteLength),
      mode,
      type,
      offset: name.offset,
      line: name.line,
      column: name.column,
      defaultValue,
      defaultStatements: StatementArena({
        nodes: defaultNodes,
        roots: Array<usize>(),
      }),
    }));
    if (!takeIf(tokens, inout current, TokenKind.comma)) break;
    if (tokens[current].kind == TokenKind.rightParen) break;
  }
  return parameters;
}

// A parameter default runs to the `,` or `)` that ends its parameter. A
// generic name such as `Map<String, i32>()` keeps its own commas.
function scanParameterDefault(
  in tokens: Array<Token>,
  inout current: usize,
  inout statementNodes: Array<Statement>
): ExpressionSyntax throws ParserError {
  const startIndex = current;
  const start = snapshot(tokens[current]);
  let depth: usize = 0;
  let templates: usize = 0;
  while (true) {
    const kind = tokens[current].kind;
    if (kind == TokenKind.eof || kind == TokenKind.semicolon) throw fail(start, "unterminated parameter default value");
    if (depth == 0 && templates == 0 && (kind == TokenKind.comma || kind == TokenKind.rightParen)) break;
    if (kind == TokenKind.identifier && current + 1 < tokens.length && tokens[current + 1].kind == TokenKind.less) {
      let candidate = current;
      let pendingGreater: usize = 0;
      const typeOutcome = attempt parseType(tokens, inout candidate, inout pendingGreater);
      let generic = false;
      match (typeOutcome) {
        success(_) => generic = candidate < tokens.length && (tokens[candidate].kind == TokenKind.leftParen
          || tokens[candidate].kind == TokenKind.leftBrace || tokens[candidate].kind == TokenKind.dot);
        failure(_) => {}
      }
      if (generic) {
        current = candidate;
        continue;
      }
    }
    if (kind == TokenKind.leftParen || kind == TokenKind.leftBracket || kind == TokenKind.leftBrace) depth = depth + 1;
    else if ((kind == TokenKind.rightParen || kind == TokenKind.rightBracket || kind == TokenKind.rightBrace) && depth > 0) {
      depth = depth - 1;
    } else if (kind == TokenKind.templateExpressionStart) templates = templates + 1;
    else if (kind == TokenKind.templateExpressionEnd && templates > 0) templates = templates - 1;
    current = current + 1;
  }
  if (current == startIndex) throw fail(start, "expected a parameter default value");
  return try projectExpressionRange(tokens, startIndex, current, inout statementNodes);
}

function skipDelimited(
  in tokens: Array<Token>,
  inout current: usize,
  opening: TokenKind,
  closing: TokenKind,
  in description: String
): void throws ParserError {
  const startIndex = current;
  if (tokens[current].kind != opening) throw fail(tokens[current], `expected ${description}`);
  current = current + 1;
  let depth: usize = 1;
  while (depth > 0) {
    if (tokens[current].kind == TokenKind.eof) throw fail(tokens[startIndex], `unterminated ${description}`);
    if (tokens[current].kind == opening) depth = depth + 1;
    if (tokens[current].kind == closing) depth = depth - 1;
    current = current + 1;
  }
}

function pushExpressionNode(
  inout nodes: Array<ExpressionNode>,
  kind: ExpressionKind,
  value: String,
  children: Array<usize>,
  labels: Array<String>,
  in token: Token
): usize {
  return pushExpressionNodeAt(
    inout nodes,
    kind,
    value,
    children,
    labels,
    token.offset,
    token.line,
    token.column
  );
}

function pushExpressionNodeAt(
  inout nodes: Array<ExpressionNode>,
  kind: ExpressionKind,
  value: String,
  children: Array<usize>,
  labels: Array<String>,
  offset: usize,
  line: usize,
  column: usize
): usize {
  const index = nodes.length;
  nodes.push(ExpressionNode({
    kind,
    value,
    optionalAccess: false,
    children,
    statements: Array<usize>(),
    labels,
    typeReferences: Array<TypeReference>(),
    offset,
    line,
    column,
  }));
  return index;
}

function pushExpressionNodeWithStatements(
  inout nodes: Array<ExpressionNode>,
  kind: ExpressionKind,
  value: String,
  children: Array<usize>,
  statements: Array<usize>,
  labels: Array<String>,
  in token: Token
): usize {
  const index = nodes.length;
  nodes.push(ExpressionNode({
    kind,
    value,
    optionalAccess: false,
    children,
    statements,
    labels,
    typeReferences: Array<TypeReference>(),
    offset: token.offset,
    line: token.line,
    column: token.column,
  }));
  return index;
}

function pushExpressionNodeWithTypes(
  inout nodes: Array<ExpressionNode>,
  kind: ExpressionKind,
  value: String,
  children: Array<usize>,
  labels: Array<String>,
  typeReferences: Array<TypeReference>,
  in token: Token
): usize {
  const index = nodes.length;
  nodes.push(ExpressionNode({
    kind,
    value,
    optionalAccess: false,
    children,
    statements: Array<usize>(),
    labels,
    typeReferences,
    offset: token.offset,
    line: token.line,
    column: token.column,
  }));
  return index;
}

function pushExpressionNodeWithStatementsAndTypes(
  inout nodes: Array<ExpressionNode>,
  kind: ExpressionKind,
  value: String,
  children: Array<usize>,
  statements: Array<usize>,
  labels: Array<String>,
  typeReferences: Array<TypeReference>,
  in token: Token
): usize {
  const index = nodes.length;
  nodes.push(ExpressionNode({
    kind,
    value,
    optionalAccess: false,
    children,
    statements,
    labels,
    typeReferences,
    offset: token.offset,
    line: token.line,
    column: token.column,
  }));
  return index;
}

function isAsciiMemberName(in token: Token): boolean {
  if (token.text.byteLength == 0) return false;
  const first = token.text.byteAt(0);
  if (
    !((first >= 65 && first <= 90)
      || (first >= 97 && first <= 122)
      || first == 95)
  ) return false;
  let index: usize = 1;
  while (index < token.text.byteLength) {
    const byte = token.text.byteAt(index);
    if (
      !((byte >= 65 && byte <= 90)
        || (byte >= 97 && byte <= 122)
        || (byte >= 48 && byte <= 57)
        || byte == 95)
    ) return false;
    index = index + 1;
  }
  return true;
}

function startsClosureExpression(
  in tokens: Array<Token>,
  current: usize,
  end: usize
): boolean {
  let cursor = current;
  if (
    cursor < end
    && tokens[cursor].kind == TokenKind.asyncKeyword
  ) cursor = cursor + 1;
  if (
    cursor < end
    && tokens[cursor].kind == TokenKind.identifier
    && tokens[cursor].text == "move"
  ) cursor = cursor + 1;
  if (cursor >= end || tokens[cursor].kind != TokenKind.leftParen) return false;
  let depth: usize = 1;
  cursor = cursor + 1;
  while (cursor < end && depth > 0) {
    if (tokens[cursor].kind == TokenKind.leftParen) depth = depth + 1;
    else if (tokens[cursor].kind == TokenKind.rightParen) depth = depth - 1;
    cursor = cursor + 1;
  }
  if (depth != 0 || cursor >= end) return false;
  if (tokens[cursor].kind == TokenKind.fatArrow) return true;
  // A parenthesized ternary arm is also followed by `:`. Only treat that
  // colon as a closure return annotation when a complete signature reaches
  // `=>`; otherwise parse the parentheses as an ordinary expression.
  if (tokens[cursor].kind == TokenKind.colon) {
    cursor = cursor + 1;
    let pendingGreater: usize = 0;
    match (attempt parseType(tokens, inout cursor, inout pendingGreater)) {
      success(_) => {}
      failure(_) => return false;
    }
    if (pendingGreater != 0) return false;
  }
  if (cursor < end && tokens[cursor].kind == TokenKind.throwsKeyword) {
    cursor = cursor + 1;
    let pendingGreater: usize = 0;
    match (attempt parseType(tokens, inout cursor, inout pendingGreater)) {
      success(_) => {}
      failure(_) => return false;
    }
    if (pendingGreater != 0) return false;
  }
  return cursor < end && tokens[cursor].kind == TokenKind.fatArrow;
}

function parseMatchTree(
  in tokens: Array<Token>,
  inout current: usize,
  end: usize,
  inout nodes: Array<ExpressionNode>,
  inout statementNodes: Array<Statement>
): usize throws ParserError {
  const start = snapshot(tokens[current]);
  try expectKind(tokens, inout current, TokenKind.matchKeyword, "`match`");
  try expectKind(tokens, inout current, TokenKind.leftParen, "`(` after `match`");
  let mode = "auto";
  if (takeIf(tokens, inout current, TokenKind.inKeyword)) mode = "in";
  let children = Array<usize>();
  const subject = try parseConditionalTree(tokens, inout current, end, inout nodes, inout statementNodes);
  children.push(subject);
  try expectKind(tokens, inout current, TokenKind.rightParen, "`)` after the match subject");
  try expectKind(tokens, inout current, TokenKind.leftBrace, "`{` starting match arms");
  while (tokens[current].kind != TokenKind.rightBrace && tokens[current].kind != TokenKind.eof) {
    const variant = try expectEnumVariantName(tokens, inout current);
    let patternKind = "none";
    let patternChildren = Array<usize>();
    if (takeIf(tokens, inout current, TokenKind.leftParen)) {
      if (takeIf(tokens, inout current, TokenKind.leftBrace)) {
        patternKind = "object";
        if (tokens[current].kind != TokenKind.rightBrace) {
          while (true) {
            const field = snapshot(tokens[current]);
            try expectKind(tokens, inout current, TokenKind.identifier, "a payload field name");
            let bindingName = field.text.copyBytes(0, field.text.byteLength);
            let bindingOffset = field.offset;
            let bindingLine = field.line;
            let bindingColumn = field.column;
            if (takeIf(tokens, inout current, TokenKind.colon)) {
              const binding = snapshot(tokens[current]);
              try expectKind(tokens, inout current, TokenKind.identifier, "a pattern binding name");
              bindingName = binding.text.copyBytes(0, binding.text.byteLength);
              bindingOffset = binding.offset;
              bindingLine = binding.line;
              bindingColumn = binding.column;
            }
            const bindingNode = pushExpressionNodeAt(
              inout nodes,
              ExpressionKind.matchBindingExpression,
              bindingName,
              Array<usize>(),
              Array<String>(),
              bindingOffset,
              bindingLine,
              bindingColumn
            );
            let fieldChildren = Array<usize>();
            fieldChildren.push(bindingNode);
            patternChildren.push(pushExpressionNode(
              inout nodes,
              ExpressionKind.matchObjectFieldExpression,
              field.text.copyBytes(0, field.text.byteLength),
              fieldChildren,
              Array<String>(),
              field
            ));
            if (!takeIf(tokens, inout current, TokenKind.comma)) break;
            if (tokens[current].kind == TokenKind.rightBrace) break;
          }
        }
        try expectKind(tokens, inout current, TokenKind.rightBrace, "`}` ending an object pattern");
      } else {
        patternKind = "binding";
        const binding = snapshot(tokens[current]);
        try expectKind(tokens, inout current, TokenKind.identifier, "a payload binding");
        patternChildren.push(pushExpressionNode(
          inout nodes,
          ExpressionKind.matchBindingExpression,
          binding.text.copyBytes(0, binding.text.byteLength),
          Array<usize>(),
          Array<String>(),
          binding
        ));
      }
      try expectKind(tokens, inout current, TokenKind.rightParen, "`)` ending a variant pattern");
    }
    try expectKind(tokens, inout current, TokenKind.fatArrow, "`=>` after a variant pattern");
    let body = Array<usize>();
    const parsedBody = try parseProjectedStatement(tokens, inout current, inout statementNodes);
    match (parsedBody) {
      some(index) => body.push(index);
      none => {}
    }
    let labels = Array<String>();
    labels.push(patternKind);
    const arm = pushExpressionNodeWithStatements(
      inout nodes,
      ExpressionKind.matchArmExpression,
      variant.text.copyBytes(0, variant.text.byteLength),
      patternChildren,
      body,
      labels,
      variant
    );
    children.push(arm);
  }
  try expectKind(tokens, inout current, TokenKind.rightBrace, "`}` ending match arms");
  return pushExpressionNode(
    inout nodes,
    ExpressionKind.matchExpression,
    mode,
    children,
    Array<String>(),
    start
  );
}

function parseValueBlockTree(
  in tokens: Array<Token>,
  inout current: usize,
  in description: String,
  inout nodes: Array<ExpressionNode>,
  inout statementNodes: Array<Statement>
): usize throws ParserError {
  const start = snapshot(tokens[current]);
  const statements = try parseProjectedBlock(tokens, inout current, description, inout statementNodes);
  return pushExpressionNodeWithStatements(
    inout nodes,
    ExpressionKind.valueBlockExpression,
    "",
    Array<usize>(),
    statements,
    Array<String>(),
    start
  );
}

function parseIfExpressionTree(
  in tokens: Array<Token>,
  inout current: usize,
  end: usize,
  inout nodes: Array<ExpressionNode>,
  inout statementNodes: Array<Statement>
): usize throws ParserError {
  const start = snapshot(tokens[current]);
  try expectKind(tokens, inout current, TokenKind.ifKeyword, "`if`");
  try expectKind(tokens, inout current, TokenKind.leftParen, "`(` after `if`");
  let children = Array<usize>();
  const condition = try parseConditionalTree(tokens, inout current, end, inout nodes, inout statementNodes);
  children.push(condition);
  try expectKind(tokens, inout current, TokenKind.rightParen, "`)` after an if-expression condition");
  const thenBranch = try parseValueBlockTree(
    tokens,
    inout current,
    "an `if` expression body",
    inout nodes,
    inout statementNodes
  );
  children.push(thenBranch);
  try expectKind(tokens, inout current, TokenKind.elseKeyword, "`else` in a value-producing `if`");
  let elseBranch: usize;
  if (tokens[current].kind == TokenKind.ifKeyword) {
    elseBranch = try parseIfExpressionTree(tokens, inout current, end, inout nodes, inout statementNodes);
  } else {
    elseBranch = try parseValueBlockTree(
      tokens,
      inout current,
      "an `else` expression body",
      inout nodes,
      inout statementNodes
    );
  }
  children.push(elseBranch);
  return pushExpressionNode(
    inout nodes,
    ExpressionKind.ifExpression,
    "",
    children,
    Array<String>(),
    start
  );
}

function parseUnsafeExpressionTree(
  in tokens: Array<Token>,
  inout current: usize,
  inout nodes: Array<ExpressionNode>,
  inout statementNodes: Array<Statement>
): usize throws ParserError {
  const start = snapshot(tokens[current]);
  try expectKind(tokens, inout current, TokenKind.unsafeKeyword, "`unsafe`");
  const statements = try parseProjectedBlock(
    tokens,
    inout current,
    "an `unsafe` expression body",
    inout statementNodes
  );
  return pushExpressionNodeWithStatements(
    inout nodes,
    ExpressionKind.unsafeExpression,
    "",
    Array<usize>(),
    statements,
    Array<String>(),
    start
  );
}

// `async scope [name] { ... }` in expression position: the scope's value is
// the `select` that leaves it, handed over once every child has joined. The
// name, when given, is the scope's handle inside the block; its position is
// kept for the checker.
function parseAsyncScopeExpressionTree(
  in tokens: Array<Token>,
  inout current: usize,
  inout nodes: Array<ExpressionNode>,
  inout statementNodes: Array<Statement>
): usize throws ParserError {
  const start = snapshot(tokens[current]);
  try expectKind(tokens, inout current, TokenKind.asyncKeyword, "`async`");
  try expectKind(tokens, inout current, TokenKind.scopeKeyword, "`scope` after `async`");
  let name = "";
  let labels = Array<String>();
  if (tokens[current].kind == TokenKind.identifier) {
    name = copy tokens[current].text;
    labels.push(`${tokens[current].offset}`);
    labels.push(`${tokens[current].line}`);
    labels.push(`${tokens[current].column}`);
    current = current + 1;
  }
  const statements = try parseProjectedBlock(
    tokens,
    inout current,
    "an `async scope` body",
    inout statementNodes
  );
  return pushExpressionNodeWithStatements(
    inout nodes,
    ExpressionKind.asyncScopeExpression,
    name,
    Array<usize>(),
    statements,
    labels,
    start
  );
}

function parseWhileExpressionTree(
  in tokens: Array<Token>,
  inout current: usize,
  end: usize,
  inout nodes: Array<ExpressionNode>,
  inout statementNodes: Array<Statement>
): usize throws ParserError {
  const start = snapshot(tokens[current]);
  try expectKind(tokens, inout current, TokenKind.whileKeyword, "`while`");
  try expectKind(tokens, inout current, TokenKind.leftParen, "`(` after `while`");
  let children = Array<usize>();
  const condition = try parseConditionalTree(tokens, inout current, end, inout nodes, inout statementNodes);
  children.push(condition);
  try expectKind(tokens, inout current, TokenKind.rightParen, "`)` after a while-expression condition");
  const body = try parseValueBlockTree(
    tokens,
    inout current,
    "a `while` expression body",
    inout nodes,
    inout statementNodes
  );
  children.push(body);
  try expectKind(tokens, inout current, TokenKind.elseKeyword, "`else` in a value-producing `while`");
  const elseBranch = try parseValueBlockTree(
    tokens,
    inout current,
    "a `while` exhaustion body",
    inout nodes,
    inout statementNodes
  );
  children.push(elseBranch);
  return pushExpressionNode(
    inout nodes,
    ExpressionKind.whileExpression,
    "",
    children,
    Array<String>(),
    start
  );
}

function parseForExpressionTree(
  in tokens: Array<Token>,
  inout current: usize,
  end: usize,
  inout nodes: Array<ExpressionNode>,
  inout statementNodes: Array<Statement>
): usize throws ParserError {
  const start = snapshot(tokens[current]);
  try expectKind(tokens, inout current, TokenKind.forKeyword, "`for`");
  try expectKind(tokens, inout current, TokenKind.leftParen, "`(` after `for`");
  try expectKind(tokens, inout current, TokenKind.constKeyword, "`const` in a read-only `for...of` binding");
  let patternChildren = Array<usize>();
  let patternKind = "binding";
  let patternStart = snapshot(tokens[current]);
  if (takeIf(tokens, inout current, TokenKind.leftBrace)) {
    patternKind = "object";
    if (tokens[current].kind != TokenKind.rightBrace) {
      while (true) {
        const field = snapshot(tokens[current]);
        try expectKind(tokens, inout current, TokenKind.identifier, "an iteration field name");
        let bindingName = field.text.copyBytes(0, field.text.byteLength);
        let bindingOffset = field.offset;
        let bindingLine = field.line;
        let bindingColumn = field.column;
        if (takeIf(tokens, inout current, TokenKind.colon)) {
          const binding = snapshot(tokens[current]);
          try expectKind(tokens, inout current, TokenKind.identifier, "an iteration binding name");
          bindingName = binding.text.copyBytes(0, binding.text.byteLength);
          bindingOffset = binding.offset;
          bindingLine = binding.line;
          bindingColumn = binding.column;
        }
        const bindingNode = pushExpressionNodeAt(
          inout nodes,
          ExpressionKind.matchBindingExpression,
          bindingName,
          Array<usize>(),
          Array<String>(),
          bindingOffset,
          bindingLine,
          bindingColumn
        );
        let fieldChildren = Array<usize>();
        fieldChildren.push(bindingNode);
        patternChildren.push(pushExpressionNode(
          inout nodes,
          ExpressionKind.matchObjectFieldExpression,
          field.text.copyBytes(0, field.text.byteLength),
          fieldChildren,
          Array<String>(),
          field
        ));
        if (!takeIf(tokens, inout current, TokenKind.comma)) break;
        if (tokens[current].kind == TokenKind.rightBrace) break;
      }
    }
    try expectKind(tokens, inout current, TokenKind.rightBrace, "`}` ending an iteration pattern");
  } else {
    const binding = snapshot(tokens[current]);
    try expectKind(tokens, inout current, TokenKind.identifier, "an iteration binding");
    patternChildren.push(pushExpressionNode(
      inout nodes,
      ExpressionKind.matchBindingExpression,
      binding.text.copyBytes(0, binding.text.byteLength),
      Array<usize>(),
      Array<String>(),
      binding
    ));
  }
  const pattern = pushExpressionNode(
    inout nodes,
    ExpressionKind.forBindingExpression,
    patternKind,
    patternChildren,
    Array<String>(),
    patternStart
  );
  try expectKind(tokens, inout current, TokenKind.ofKeyword, "`of` after an iteration binding");
  let mode = "auto";
  if (takeIf(tokens, inout current, TokenKind.inoutKeyword)) mode = "inout";
  let children = Array<usize>();
  children.push(pattern);
  const iterable = try parseConditionalTree(tokens, inout current, end, inout nodes, inout statementNodes);
  children.push(iterable);
  try expectKind(tokens, inout current, TokenKind.rightParen, "`)` after a `for...of` expression header");
  const body = try parseValueBlockTree(
    tokens,
    inout current,
    "a `for...of` expression body",
    inout nodes,
    inout statementNodes
  );
  children.push(body);
  try expectKind(tokens, inout current, TokenKind.elseKeyword, "`else` in a value-producing `for...of`");
  const elseBranch = try parseValueBlockTree(
    tokens,
    inout current,
    "a `for...of` exhaustion body",
    inout nodes,
    inout statementNodes
  );
  children.push(elseBranch);
  return pushExpressionNode(
    inout nodes,
    ExpressionKind.forExpression,
    mode,
    children,
    Array<String>(),
    start
  );
}

function parseExecutorPlacementTree(
  in tokens: Array<Token>,
  inout current: usize,
  end: usize,
  inout nodes: Array<ExpressionNode>,
  inout statementNodes: Array<Statement>
): usize throws ParserError {
  const start = snapshot(tokens[current]);
  let mode = "await";
  if (tokens[current].kind == TokenKind.awaitKeyword) {
    current = current + 1;
  } else if (
    tokens[current].kind == TokenKind.identifier
    && tokens[current].text == "task"
  ) {
    mode = "spawn";
    current = current + 1;
  }
  const onToken = snapshot(tokens[current]);
  try expectKind(tokens, inout current, TokenKind.onKeyword, "`on` in an executor placement");
  let children = Array<usize>();
  children.push(pushExpressionNode(
    inout nodes,
    ExpressionKind.executorOnExpression,
    "",
    Array<usize>(),
    Array<String>(),
    onToken
  ));
  const executorRoot = snapshot(tokens[current]);
  try expectKind(tokens, inout current, TokenKind.identifier, "an executor capability");
  let executor = pushExpressionNode(
    inout nodes,
    ExpressionKind.identifierExpression,
    executorRoot.text.copyBytes(0, executorRoot.text.byteLength),
    Array<usize>(),
    Array<String>(),
    executorRoot
  );
  while (takeIf(tokens, inout current, TokenKind.dot)) {
    const property = snapshot(tokens[current]);
    try expectKind(tokens, inout current, TokenKind.identifier, "an executor capability member");
    let memberChildren = Array<usize>();
    memberChildren.push(executor);
    executor = pushExpressionNode(
      inout nodes,
      ExpressionKind.memberExpression,
      property.text.copyBytes(0, property.text.byteLength),
      memberChildren,
      Array<String>(),
      property
    );
  }
  children.push(executor);
  if (
    tokens[current].kind == TokenKind.identifier
    && tokens[current].text == "using"
  ) {
    current = current + 1;
    try expectKind(tokens, inout current, TokenKind.leftParen, "`(` after `using`");
    while (tokens[current].kind != TokenKind.rightParen) {
      const capability = snapshot(tokens[current]);
      if (
        tokens[current].kind == TokenKind.inKeyword
        || tokens[current].kind == TokenKind.inoutKeyword
        || (
          tokens[current].kind == TokenKind.identifier
          && tokens[current].text == "move"
        )
      ) {
        current = current + 1;
      } else {
        throw fail(tokens[current], "executor captures require `in`, `inout`, or `move`");
      }
      const name = snapshot(tokens[current]);
      try expectKind(tokens, inout current, TokenKind.identifier, "a captured binding name");
      let captureLabels = Array<String>();
      captureLabels.push(name.text.copyBytes(0, name.text.byteLength));
      children.push(pushExpressionNode(
        inout nodes,
        ExpressionKind.executorCaptureExpression,
        capability.text.copyBytes(0, capability.text.byteLength),
        Array<usize>(),
        captureLabels,
        capability
      ));
      if (!takeIf(tokens, inout current, TokenKind.comma)) break;
    }
    try expectKind(tokens, inout current, TokenKind.rightParen, "`)` after executor captures");
  }
  if (
    tokens[current].kind != TokenKind.colon
    && tokens[current].kind != TokenKind.throwsKeyword
    && tokens[current].kind != TokenKind.leftBrace
  ) {
    const call = try parsePostfixTree(tokens, inout current, end, inout nodes, inout statementNodes);
    if (nodes[call].kind != ExpressionKind.callExpression) {
      throw fail(tokens[current], "executor placement requires a direct call or block");
    }
    children.push(call);
    let labels = Array<String>();
    labels.push("");
    labels.push("");
    labels.push("call");
    return pushExpressionNodeWithStatementsAndTypes(
      inout nodes,
      ExpressionKind.executorPlacementExpression,
      mode,
      children,
      Array<usize>(),
      labels,
      Array<TypeReference>(),
      start
    );
  }
  let typeReferences = Array<TypeReference>();
  let returnType = "";
  if (takeIf(tokens, inout current, TokenKind.colon)) {
    let pendingGreater: usize = 0;
    const type = try parseType(tokens, inout current, inout pendingGreater);
    returnType = type.name.copyBytes(0, type.name.byteLength);
    typeReferences.push(type);
  }
  let errorType = "";
  if (takeIf(tokens, inout current, TokenKind.throwsKeyword)) {
    let pendingGreater: usize = 0;
    const type = try parseType(tokens, inout current, inout pendingGreater);
    errorType = type.name.copyBytes(0, type.name.byteLength);
    typeReferences.push(type);
  }
  const statements = try parseProjectedBlock(
    tokens,
    inout current,
    "an executor-placement body",
    inout statementNodes
  );
  let labels = Array<String>();
  labels.push(returnType);
  labels.push(errorType);
  labels.push("");
  return pushExpressionNodeWithStatementsAndTypes(
    inout nodes,
    ExpressionKind.executorPlacementExpression,
    mode,
    children,
    statements,
    labels,
    typeReferences,
    start
  );
}

// `raw c using (in a, inout b, out c): T { source }`. Each operand is the
// capability argument a call would take for it.
function parseRawExpressionTree(
  in tokens: Array<Token>,
  inout current: usize,
  inout nodes: Array<ExpressionNode>
): usize throws ParserError {
  const start = snapshot(tokens[current]);
  const language = tokens[current + 1].text.copyBytes(0, tokens[current + 1].text.byteLength);
  current = current + 2;
  const boundary = try expect(tokens, inout current, TokenKind.identifier, "`using` after the raw native language");
  if (boundary.text != "using") throw fail(boundary, "a raw expression requires an explicit `using` boundary");
  try expectKind(tokens, inout current, TokenKind.leftParen, "`(` after `using`");
  let children = Array<usize>();
  while (tokens[current].kind != TokenKind.rightParen) {
    const capability = snapshot(tokens[current]);
    if (
      capability.kind != TokenKind.inKeyword
      && capability.kind != TokenKind.inoutKeyword
      && capability.kind != TokenKind.outKeyword
    ) throw fail(capability, "raw operands require `in`, `inout`, or `out`");
    current = current + 1;
    const name = try expect(tokens, inout current, TokenKind.identifier, "a captured binding name");
    const binding = pushExpressionNode(
      inout nodes,
      ExpressionKind.argumentBindingExpression,
      name.text.copyBytes(0, name.text.byteLength),
      Array<usize>(),
      Array<String>(),
      name
    );
    children.push(pushExpressionNode(
      inout nodes,
      ExpressionKind.argumentReferenceExpression,
      capability.text.copyBytes(0, capability.text.byteLength),
      Array<usize>(binding),
      Array<String>(),
      capability
    ));
    if (!takeIf(tokens, inout current, TokenKind.comma)) break;
  }
  try expectKind(tokens, inout current, TokenKind.rightParen, "`)` after raw captures");
  try expectKind(tokens, inout current, TokenKind.colon, "`:` before a raw expression result type");
  let pendingGreater: usize = 0;
  const resultType = try parseType(tokens, inout current, inout pendingGreater);
  try expectKind(tokens, inout current, TokenKind.leftBrace, "`{` starting a raw native body");
  const body = try expect(tokens, inout current, TokenKind.rawBody, "raw native source");
  try expectKind(tokens, inout current, TokenKind.rightBrace, "`}` ending a raw native body");
  let labels = Array<String>();
  labels.push(language);
  labels.push(`${body.line}`);
  labels.push(`${body.column}`);
  let types = Array<TypeReference>();
  types.push(resultType);
  return pushExpressionNodeWithTypes(
    inout nodes,
    ExpressionKind.rawExpression,
    body.text.copyBytes(0, body.text.byteLength),
    children,
    labels,
    types,
    start
  );
}

function parsePrimaryTree(
  in tokens: Array<Token>,
  inout current: usize,
  end: usize,
  inout nodes: Array<ExpressionNode>,
  inout statementNodes: Array<Statement>
): usize throws ParserError {
  if (current >= end) throw fail(tokens[current], "expected a primary expression");
  const start = snapshot(tokens[current]);
  if (
    start.kind == TokenKind.identifier
    && start.text == "raw"
    && current + 1 < end
    && tokens[current + 1].kind == TokenKind.identifier
    && (tokens[current + 1].text == "c" || tokens[current + 1].text == "cpp" || tokens[current + 1].text == "objc")
  ) return try parseRawExpressionTree(tokens, inout current, inout nodes);
  if (
    start.kind == TokenKind.inKeyword
    || start.kind == TokenKind.outKeyword
    || start.kind == TokenKind.inoutKeyword
  ) {
    current = current + 1;
    const bindingNode = try parsePostfixTree(
      tokens,
      inout current,
      end,
      inout nodes,
      inout statementNodes
    );
    if (
      nodes[bindingNode].kind == ExpressionKind.identifierExpression
    ) nodes[bindingNode].kind = ExpressionKind.argumentBindingExpression;
    let children = Array<usize>();
    children.push(bindingNode);
    return pushExpressionNode(
      inout nodes,
      ExpressionKind.argumentReferenceExpression,
      start.text.copyBytes(0, start.text.byteLength),
      children,
      Array<String>(),
      start
    );
  }
  if (startsExecutorPlacement(tokens, current)) {
    return try parseExecutorPlacementTree(tokens, inout current, end, inout nodes, inout statementNodes);
  }
  if (start.kind == TokenKind.ifKeyword) {
    return try parseIfExpressionTree(tokens, inout current, end, inout nodes, inout statementNodes);
  }
  if (start.kind == TokenKind.unsafeKeyword) {
    return try parseUnsafeExpressionTree(tokens, inout current, inout nodes, inout statementNodes);
  }
  if (start.kind == TokenKind.asyncKeyword && current + 1 < end
    && tokens[current + 1].kind == TokenKind.scopeKeyword) {
    return try parseAsyncScopeExpressionTree(tokens, inout current, inout nodes, inout statementNodes);
  }
  if (start.kind == TokenKind.whileKeyword) {
    return try parseWhileExpressionTree(tokens, inout current, end, inout nodes, inout statementNodes);
  }
  if (start.kind == TokenKind.forKeyword) {
    return try parseForExpressionTree(tokens, inout current, end, inout nodes, inout statementNodes);
  }
  if (start.kind == TokenKind.matchKeyword) {
    return try parseMatchTree(tokens, inout current, end, inout nodes, inout statementNodes);
  }
  // `@thread(main) () => { ... }`: the closure states the thread it runs on,
  // as its function type would (`@thread(main) () => void`).
  if (start.kind == TokenKind.at) {
    const attributes = try parseAttributes(tokens, inout current);
    try rejectNonThreadAttributes(attributes, "a closure");
    try rejectCondition(attributes, "a closure");
    if (!startsClosureExpression(tokens, current, end)) {
      throw fail(attributes.thread.token, "`@thread` in an expression applies to a closure: `@thread(main) () => { ... }`");
    }
    const closure = try parsePrimaryTree(tokens, inout current, end, inout nodes, inout statementNodes);
    nodes[closure].labels.push(`thread.${attributes.thread.value}`);
    return closure;
  }
  if (startsClosureExpression(tokens, current, end)) {
    let asynchronous = false;
    if (tokens[current].kind == TokenKind.asyncKeyword) {
      asynchronous = true;
      current = current + 1;
    }
    let captureMode = "borrow";
    if (tokens[current].kind == TokenKind.identifier && tokens[current].text == "move") {
      captureMode = "move";
      current = current + 1;
    }
    try expectKind(tokens, inout current, TokenKind.leftParen, "`(` starting closure parameters");
    let children = Array<usize>();
    if (tokens[current].kind != TokenKind.rightParen) {
      while (true) {
        let capability = "value";
        if (tokens[current].kind == TokenKind.inKeyword) {
          capability = "in";
          current = current + 1;
        } else if (tokens[current].kind == TokenKind.inoutKeyword) {
          capability = "inout";
          current = current + 1;
        } else if (tokens[current].kind == TokenKind.outKeyword) {
          capability = "out";
          current = current + 1;
        }
        const parameter = try expect(
          tokens,
          inout current,
          TokenKind.identifier,
          "a closure parameter name"
        );
        let parameterType = "";
        let parameterTypes = Array<TypeReference>();
        if (takeIf(tokens, inout current, TokenKind.colon)) {
          let pendingGreater: usize = 0;
          const type = try parseType(tokens, inout current, inout pendingGreater);
          parameterType = type.name.copyBytes(0, type.name.byteLength);
          parameterTypes.push(type);
        }
        let labels = Array<String>();
        labels.push(capability);
        labels.push(parameterType);
        children.push(pushExpressionNodeWithTypes(
          inout nodes,
          ExpressionKind.closureParameterExpression,
          parameter.text.copyBytes(0, parameter.text.byteLength),
          Array<usize>(),
          labels,
          parameterTypes,
          parameter
        ));
        if (!takeIf(tokens, inout current, TokenKind.comma)) break;
        if (tokens[current].kind == TokenKind.rightParen) break;
      }
    }
    try expectKind(tokens, inout current, TokenKind.rightParen, "`)` after closure parameters");
    let signatureTypes = Array<TypeReference>();
    let returnType = "";
    if (takeIf(tokens, inout current, TokenKind.colon)) {
      let pendingGreater: usize = 0;
      const type = try parseType(tokens, inout current, inout pendingGreater);
      returnType = type.name.copyBytes(0, type.name.byteLength);
      signatureTypes.push(type);
    }
    let errorType = "";
    if (takeIf(tokens, inout current, TokenKind.throwsKeyword)) {
      let pendingGreater: usize = 0;
      const type = try parseType(tokens, inout current, inout pendingGreater);
      errorType = type.name.copyBytes(0, type.name.byteLength);
      signatureTypes.push(type);
    }
    try expectKind(tokens, inout current, TokenKind.fatArrow, "`=>` after a closure signature");
    let labels = Array<String>();
    labels.push(returnType);
    labels.push(errorType);
    if (tokens[current].kind == TokenKind.leftBrace) {
      const statements = try parseProjectedBlock(
        tokens,
        inout current,
        "a closure body",
        inout statementNodes
      );
      labels.push("block");
      labels.push(asynchronous ? "async" : "");
      return pushExpressionNodeWithStatementsAndTypes(
        inout nodes,
        ExpressionKind.closureExpression,
        captureMode,
        children,
        statements,
        labels,
        signatureTypes,
        start
      );
    }
    const body = try parseConditionalTree(
      tokens,
      inout current,
      end,
      inout nodes,
      inout statementNodes
    );
    children.push(body);
    labels.push("expression");
    labels.push(asynchronous ? "async" : "");
    return pushExpressionNodeWithTypes(
      inout nodes,
      ExpressionKind.closureExpression,
      captureMode,
      children,
      labels,
      signatureTypes,
      start
    );
  }
  if (start.kind == TokenKind.newKeyword) {
    current = current + 1;
    let pendingGreater: usize = 0;
    const type = try parseType(tokens, inout current, inout pendingGreater);
    try expectKind(tokens, inout current, TokenKind.leftParen, "`(` after a class name");
    let children = Array<usize>();
    let labels = Array<String>();
    if (tokens[current].kind != TokenKind.rightParen) {
      while (true) {
        if (
          current + 1 < end
          && tokens[current].kind == TokenKind.identifier
          && tokens[current + 1].kind == TokenKind.colon
        ) {
          labels.push(tokens[current].text.copyBytes(0, tokens[current].text.byteLength));
          current = current + 2;
        } else labels.push("");
        const argument = try parseConditionalTree(tokens, inout current, end, inout nodes, inout statementNodes);
        children.push(argument);
        if (!takeIf(tokens, inout current, TokenKind.comma)) break;
        if (tokens[current].kind == TokenKind.rightParen) break;
      }
    }
    const newClose = tokens[current].offset;
    try expectKind(tokens, inout current, TokenKind.rightParen, "`)` after a class initializer");
    const typeName = type.name.copyBytes(0, type.name.byteLength);
    let typeReferences = Array<TypeReference>();
    typeReferences.push(type);
    const created = pushExpressionNodeWithTypes(
      inout nodes,
      ExpressionKind.newExpression,
      typeName,
      children,
      labels,
      typeReferences,
      start
    );
    nodes[created].endOffset = newClose + 1;
    return created;
  }
  if (
    start.kind == TokenKind.weakKeyword
    || start.kind == TokenKind.tryKeyword
    || start.kind == TokenKind.attemptKeyword
    || start.kind == TokenKind.awaitKeyword
    || (
      start.kind == TokenKind.identifier
      && start.text == "task"
      && current + 1 < end
      && tokens[current + 1].kind == TokenKind.identifier
    )
  ) {
    current = current + 1;
    // `await copy window.title` reads an ownership-bearing field on
    // thread.main and copies it there.
    let copied = Option<Token>.none;
    if (start.kind == TokenKind.awaitKeyword && current + 1 < end && tokens[current].kind == TokenKind.identifier
      && tokens[current].text == "copy" && tokens[current + 1].kind == TokenKind.identifier) {
      copied = Option.some(snapshot(tokens[current]));
      current = current + 1;
    }
    let operand = try parsePostfixTree(tokens, inout current, end, inout nodes, inout statementNodes);
    match (in copied) {
      some(token) => operand = pushExpressionNode(inout nodes, ExpressionKind.unaryExpression, "copy",
        Array<usize>(operand), Array<String>(), token);
      none => {}
    }
    let children = Array<usize>();
    children.push(operand);
    let expressionKind = ExpressionKind.weakExpression;
    if (start.kind == TokenKind.tryKeyword) expressionKind = ExpressionKind.tryExpression;
    else if (start.kind == TokenKind.attemptKeyword) expressionKind = ExpressionKind.attemptExpression;
    else if (start.kind == TokenKind.awaitKeyword) expressionKind = ExpressionKind.awaitExpression;
    else if (start.kind == TokenKind.identifier && start.text == "task") expressionKind = ExpressionKind.spawnExpression;
    return pushExpressionNode(
      inout nodes,
      expressionKind,
      "",
      children,
      Array<String>(),
      start
    );
  }
  if (start.kind == TokenKind.identifier) {
    let name = start.text.copyBytes(0, start.text.byteLength);
    let genericTypes = Array<TypeReference>();
    let afterName = current + 1;
    if (afterName < end && tokens[afterName].kind == TokenKind.less) {
      let candidate = current;
      let pendingGreater: usize = 0;
      const typeOutcome = attempt parseType(tokens, inout candidate, inout pendingGreater);
      match (typeOutcome) {
        success(type) => {
          if (
            candidate < end
            && (
              tokens[candidate].kind == TokenKind.leftParen
              || tokens[candidate].kind == TokenKind.leftBrace
              || tokens[candidate].kind == TokenKind.dot
            )
          ) {
            name = type.name.copyBytes(0, type.name.byteLength);
            afterName = candidate;
            appendGenericArgumentReference(inout genericTypes, type);
          }
        }
        failure(error) => {}
      }
    }
    let variantDot = Option<usize>.none;
    if (
      afterName + 2 < end
      && tokens[afterName].kind == TokenKind.dot
      && tokens[afterName + 1].kind == TokenKind.identifier
      && (
        tokens[afterName + 2].kind == TokenKind.identifier
        || tokens[afterName + 2].kind == TokenKind.number
        || tokens[afterName + 2].kind == TokenKind.string
        || tokens[afterName + 2].kind == TokenKind.trueKeyword
        || tokens[afterName + 2].kind == TokenKind.falseKeyword
        || tokens[afterName + 2].kind == TokenKind.nullKeyword
      )
    ) variantDot = Option.some(afterName);
    match (variantDot) {
      some(dot) => {
        const variant = snapshot(tokens[dot + 1]);
        current = dot + 2;
        const marker = pushExpressionNode(
          inout nodes,
          ExpressionKind.variantMarkerExpression,
          variant.text.copyBytes(0, variant.text.byteLength),
          Array<usize>(),
          Array<String>(),
          variant
        );
        const payload = try parsePrimaryTree(tokens, inout current, end, inout nodes, inout statementNodes);
        let children = Array<usize>();
        children.push(marker);
        children.push(payload);
        return pushExpressionNodeWithTypes(
          inout nodes,
          ExpressionKind.variantExpression,
          start.text.copyBytes(0, start.text.byteLength),
          children,
          Array<String>(),
          genericTypes,
          start
        );
      }
      none => {}
    }
    current = afterName;
    return pushExpressionNodeWithTypes(
      inout nodes,
      ExpressionKind.identifierExpression,
      name,
      Array<usize>(),
      Array<String>(),
      genericTypes,
      start
    );
  }
  if (start.kind == TokenKind.number) {
    current = current + 1;
    return pushExpressionNode(
      inout nodes,
      ExpressionKind.numberExpression,
      normalizeNumericLiteral(start.text),
      Array<usize>(),
      Array<String>(),
      start
    );
  }
  if (start.kind == TokenKind.string) {
    current = current + 1;
    return pushExpressionNode(
      inout nodes,
      ExpressionKind.stringExpression,
      start.text.copyBytes(0, start.text.byteLength),
      Array<usize>(),
      Array<String>(),
      start
    );
  }
  if (start.kind == TokenKind.trueKeyword || start.kind == TokenKind.falseKeyword) {
    current = current + 1;
    return pushExpressionNode(
      inout nodes,
      ExpressionKind.booleanExpression,
      start.text.copyBytes(0, start.text.byteLength),
      Array<usize>(),
      Array<String>(),
      start
    );
  }
  if (start.kind == TokenKind.nullKeyword) {
    current = current + 1;
    return pushExpressionNode(
      inout nodes,
      ExpressionKind.nullExpression,
      "",
      Array<usize>(),
      Array<String>(),
      start
    );
  }
  if (start.kind == TokenKind.templateStart) {
    current = current + 1;
    let children = Array<usize>();
    while (current < end && tokens[current].kind != TokenKind.templateEnd) {
      if (tokens[current].kind == TokenKind.templateText) {
        const text = snapshot(tokens[current]);
        current = current + 1;
        children.push(pushExpressionNode(
          inout nodes,
          ExpressionKind.templateTextExpression,
          text.text.copyBytes(0, text.text.byteLength),
          Array<usize>(),
          Array<String>(),
          text
        ));
        continue;
      }
      try expectKind(
        tokens,
        inout current,
        TokenKind.templateExpressionStart,
        "`${` starting an interpolated expression"
      );
      const expression = try parseConditionalTree(tokens, inout current, end, inout nodes, inout statementNodes);
      children.push(expression);
      try expectKind(
        tokens,
        inout current,
        TokenKind.templateExpressionEnd,
        "`}` ending an interpolated expression"
      );
    }
    try expectKind(tokens, inout current, TokenKind.templateEnd, "a closing backtick");
    return pushExpressionNode(
      inout nodes,
      ExpressionKind.templateExpression,
      "",
      children,
      Array<String>(),
      start
    );
  }
  if (start.kind == TokenKind.leftParen) {
    current = current + 1;
    const root = try parseConditionalTree(tokens, inout current, end, inout nodes, inout statementNodes);
    try expectKind(tokens, inout current, TokenKind.rightParen, "`)` after a parenthesized expression");
    return root;
  }
  if (start.kind == TokenKind.leftBracket) {
    current = current + 1;
    let children = Array<usize>();
    if (tokens[current].kind != TokenKind.rightBracket) {
      while (true) {
        const element = try parseConditionalTree(tokens, inout current, end, inout nodes, inout statementNodes);
        children.push(element);
        if (!takeIf(tokens, inout current, TokenKind.comma)) break;
        if (tokens[current].kind == TokenKind.rightBracket) break;
      }
    }
    try expectKind(tokens, inout current, TokenKind.rightBracket, "`]` after array elements");
    return pushExpressionNode(
      inout nodes,
      ExpressionKind.arrayExpression,
      "",
      children,
      Array<String>(),
      start
    );
  }
  if (start.kind == TokenKind.leftBrace) {
    current = current + 1;
    let children = Array<usize>();
    let labels = Array<String>();
    while (tokens[current].kind != TokenKind.rightBrace) {
      let spreadMode = "";
      let spreadStart = snapshot(tokens[current]);
      let spreadDots = current;
      if (
        tokens[current].kind == TokenKind.identifier
        && (
          tokens[current].text == "copy"
          || tokens[current].text == "move"
        )
      ) {
        spreadMode = tokens[current].text.copyBytes(
          0,
          tokens[current].text.byteLength
        );
        spreadDots = current + 1;
      }
      const hasSpread = spreadDots < end
        && tokens[spreadDots].kind == TokenKind.ellipsis;
      if (hasSpread) {
        if (children.length > 0) {
          throw fail(
            tokens[spreadDots],
            "a struct spread must be the first object initializer entry"
          );
        }
        current = spreadDots + 1;
        let source = try parseConditionalTree(
          tokens,
          inout current,
          end,
          inout nodes,
          inout statementNodes
        );
        if (spreadMode.byteLength > 0) {
          let spreadChildren = Array<usize>();
          spreadChildren.push(source);
          source = pushExpressionNode(
            inout nodes,
            ExpressionKind.unaryExpression,
            spreadMode,
            spreadChildren,
            Array<String>(),
            spreadStart
          );
        }
        labels.push("...");
        children.push(source);
      } else {
        if (tokens[current].kind == TokenKind.ellipsis) {
          throw fail(
            tokens[current],
            "a struct spread must be the first object initializer entry"
          );
        }
        const field = try expect(
          tokens,
          inout current,
          TokenKind.identifier,
          "an object field name"
        );
        labels.push(field.text.copyBytes(0, field.text.byteLength));
        if (takeIf(tokens, inout current, TokenKind.colon)) {
          const value = try parseConditionalTree(
            tokens,
            inout current,
            end,
            inout nodes,
            inout statementNodes
          );
          children.push(value);
        } else {
          const value = pushExpressionNode(
            inout nodes,
            ExpressionKind.identifierExpression,
            field.text.copyBytes(0, field.text.byteLength),
            Array<usize>(),
            Array<String>(),
            field
          );
          children.push(value);
        }
      }
      if (!takeIf(tokens, inout current, TokenKind.comma)) break;
      if (tokens[current].kind == TokenKind.rightBrace) break;
    }
    try expectKind(tokens, inout current, TokenKind.rightBrace, "`}` after object fields");
    return pushExpressionNode(
      inout nodes,
      ExpressionKind.objectExpression,
      "",
      children,
      labels,
      start
    );
  }
  throw fail(start, `expected an expression, found ${start.text}`);
}

function parsePostfixTree(
  in tokens: Array<Token>,
  inout current: usize,
  end: usize,
  inout nodes: Array<ExpressionNode>,
  inout statementNodes: Array<Statement>
): usize throws ParserError {
  let root = try parsePrimaryTree(tokens, inout current, end, inout nodes, inout statementNodes);
  while (current < end) {
    let optionalAccess = false;
    let memberAccess = takeIf(tokens, inout current, TokenKind.dot);
    if (
      !memberAccess
      && current + 1 < end
      && tokens[current].kind == TokenKind.question
      && tokens[current + 1].kind == TokenKind.dot
    ) {
      current = current + 1;
      try expectKind(
        tokens,
        inout current,
        TokenKind.dot,
        "`.` after `?` in optional member access"
      );
      memberAccess = true;
      optionalAccess = true;
    }
    if (memberAccess) {
      if (!isAsciiMemberName(tokens[current])) throw fail(tokens[current], "expected a member name");
      const property = snapshot(tokens[current]);
      current = current + 1;
      let propertyName = property.text.copyBytes(0, property.text.byteLength);
      let typeReferences = Array<TypeReference>();
      if (current < end && tokens[current].kind == TokenKind.less) {
        let candidate = current - 1;
        let pendingGreater: usize = 0;
        const typeOutcome = attempt parseType(tokens, inout candidate, inout pendingGreater);
        match (typeOutcome) {
          success(type) => {
            if (candidate < end && tokens[candidate].kind == TokenKind.leftParen) {
              propertyName = type.name.copyBytes(0, type.name.byteLength);
              current = candidate;
              appendGenericArgumentReference(inout typeReferences, type);
            }
          }
          failure(error) => {}
        }
      }
      let children = Array<usize>();
      children.push(root);
      root = pushExpressionNodeWithTypes(
        inout nodes,
        ExpressionKind.memberExpression,
        propertyName,
        children,
        Array<String>(),
        typeReferences,
        property
      );
      nodes[root].optionalAccess = optionalAccess;
      continue;
    }
    if (tokens[current].kind == TokenKind.leftParen) {
      const call = snapshot(tokens[current]);
      current = current + 1;
      let children = Array<usize>();
      let labels = Array<String>();
      children.push(root);
      if (tokens[current].kind != TokenKind.rightParen) {
        while (true) {
          if (
            current + 1 < end
            && tokens[current].kind == TokenKind.identifier
            && tokens[current + 1].kind == TokenKind.colon
          ) {
            labels.push(tokens[current].text.copyBytes(0, tokens[current].text.byteLength));
            current = current + 2;
          } else labels.push("");
          const argument = try parseConditionalTree(tokens, inout current, end, inout nodes, inout statementNodes);
          children.push(argument);
          if (!takeIf(tokens, inout current, TokenKind.comma)) break;
          if (tokens[current].kind == TokenKind.rightParen) break;
        }
      }
      const callClose = tokens[current].offset;
      try expectKind(tokens, inout current, TokenKind.rightParen, "`)` after call arguments");
      root = pushExpressionNode(
        inout nodes,
        ExpressionKind.callExpression,
        "",
        children,
        labels,
        call
      );
      nodes[root].endOffset = callClose + 1;
      continue;
    }
    if (tokens[current].kind == TokenKind.leftBracket) {
      const bracket = snapshot(tokens[current]);
      current = current + 1;
      const index = try parseConditionalTree(tokens, inout current, end, inout nodes, inout statementNodes);
      try expectKind(tokens, inout current, TokenKind.rightBracket, "`]` after an index expression");
      let children = Array<usize>();
      children.push(root);
      children.push(index);
      root = pushExpressionNode(
        inout nodes,
        ExpressionKind.indexExpression,
        "",
        children,
        Array<String>(),
        bracket
      );
      continue;
    }
    break;
  }
  return root;
}

function binaryPrecedence(kind: TokenKind): i32 {
  if (kind == TokenKind.orOr) return 1;
  if (kind == TokenKind.andAnd) return 2;
  if (kind == TokenKind.bitOr) return 3;
  if (kind == TokenKind.bitXor) return 4;
  if (kind == TokenKind.bitAnd) return 5;
  if (kind == TokenKind.equalEqual || kind == TokenKind.bangEqual) return 6;
  if (
    kind == TokenKind.less
    || kind == TokenKind.lessEqual
    || kind == TokenKind.greater
    || kind == TokenKind.greaterEqual
    || kind == TokenKind.instanceofKeyword
  ) return 7;
  if (kind == TokenKind.shiftLeft || kind == TokenKind.shiftRight) return 8;
  if (kind == TokenKind.plus || kind == TokenKind.minus) return 10;
  if (kind == TokenKind.star || kind == TokenKind.slash || kind == TokenKind.percent) return 20;
  return -1;
}

function parseUnaryTree(
  in tokens: Array<Token>,
  inout current: usize,
  end: usize,
  inout nodes: Array<ExpressionNode>,
  inout statementNodes: Array<Statement>
): usize throws ParserError {
  const kind = tokens[current].kind;
  if (
    kind == TokenKind.bang
    || kind == TokenKind.plus
    || kind == TokenKind.minus
    || kind == TokenKind.tilde
  ) {
    const operator = snapshot(tokens[current]);
    current = current + 1;
    const operand = try parseUnaryTree(tokens, inout current, end, inout nodes, inout statementNodes);
    let children = Array<usize>();
    children.push(operand);
    return pushExpressionNode(
      inout nodes,
      ExpressionKind.unaryExpression,
      operator.text.copyBytes(0, operator.text.byteLength),
      children,
      Array<String>(),
      operator
    );
  }
  if (
    kind == TokenKind.identifier
    && (
      tokens[current].text == "copy"
      || tokens[current].text == "move"
      || tokens[current].text == "view"
    )
    && current + 1 < end
    && tokens[current + 1].kind == TokenKind.identifier
  ) {
    const operator = snapshot(tokens[current]);
    current = current + 1;
    const operand = try parseUnaryTree(tokens, inout current, end, inout nodes, inout statementNodes);
    let children = Array<usize>();
    children.push(operand);
    return pushExpressionNode(
      inout nodes,
      ExpressionKind.unaryExpression,
      operator.text.copyBytes(0, operator.text.byteLength),
      children,
      Array<String>(),
      operator
    );
  }
  return try parsePostfixTree(tokens, inout current, end, inout nodes, inout statementNodes);
}

function parseBinaryTree(
  in tokens: Array<Token>,
  inout current: usize,
  end: usize,
  minimumPrecedence: i32,
  inout nodes: Array<ExpressionNode>,
  inout statementNodes: Array<Statement>
): usize throws ParserError {
  let left = try parseUnaryTree(tokens, inout current, end, inout nodes, inout statementNodes);
  while (current < end) {
    const precedence = binaryPrecedence(tokens[current].kind);
    if (precedence < minimumPrecedence) break;
    const operator = snapshot(tokens[current]);
    current = current + 1;
    let right: usize = 0;
    if (
      operator.kind == TokenKind.instanceofKeyword
      && current + 1 < end
      && tokens[current].kind == TokenKind.identifier
      && tokens[current + 1].kind == TokenKind.less
    ) {
      // `child instanceof Box<i32>`: a generic type, not `<` comparisons.
      const typeStart = snapshot(tokens[current]);
      let pendingGreater: usize = 0;
      const type = try parseType(tokens, inout current, inout pendingGreater);
      let genericTypes = Array<TypeReference>();
      appendGenericArgumentReference(inout genericTypes, type);
      right = pushExpressionNodeWithTypes(inout nodes, ExpressionKind.identifierExpression,
        type.name.copyBytes(0, type.name.byteLength), Array<usize>(), Array<String>(), genericTypes, typeStart);
    } else {
      right = try parseBinaryTree(tokens, inout current, end, precedence + 1, inout nodes, inout statementNodes);
    }
    let children = Array<usize>();
    children.push(left);
    children.push(right);
    left = pushExpressionNode(
      inout nodes,
      ExpressionKind.binaryExpression,
      operator.text.copyBytes(0, operator.text.byteLength),
      children,
      Array<String>(),
      operator
    );
  }
  return left;
}

function parseConditionalTree(
  in tokens: Array<Token>,
  inout current: usize,
  end: usize,
  inout nodes: Array<ExpressionNode>,
  inout statementNodes: Array<Statement>
): usize throws ParserError {
  const condition = try parseBinaryTree(tokens, inout current, end, 0, inout nodes, inout statementNodes);
  if (!takeIf(tokens, inout current, TokenKind.question)) return condition;
  const thenExpression = try parseConditionalTree(tokens, inout current, end, inout nodes, inout statementNodes);
  try expectKind(tokens, inout current, TokenKind.colon, "`:` in a conditional expression");
  const elseExpression = try parseConditionalTree(tokens, inout current, end, inout nodes, inout statementNodes);
  let children = Array<usize>();
  children.push(condition);
  children.push(thenExpression);
  children.push(elseExpression);
  const offset = nodes[condition].offset;
  const line = nodes[condition].line;
  const column = nodes[condition].column;
  return pushExpressionNodeAt(
    inout nodes,
    ExpressionKind.conditionalExpression,
    "",
    children,
    Array<String>(),
    offset,
    line,
    column
  );
}

function parseExpressionTree(
  in tokens: Array<Token>,
  start: usize,
  end: usize,
  inout statementNodes: Array<Statement>
): ExpressionTree throws ParserError {
  let current = start;
  let nodes = Array<ExpressionNode>();
  const root = try parseConditionalTree(tokens, inout current, end, inout nodes, inout statementNodes);
  if (current != end) throw fail(tokens[current], `expected \`${tokens[end].text}\`, found ${tokens[current].text}`);
  return ExpressionTree({ nodes, root });
}

function projectExpressionRange(
  in tokens: Array<Token>,
  startIndex: usize,
  end: usize,
  inout statementNodes: Array<Statement>
): ExpressionSyntax throws ParserError {
  const start = snapshot(tokens[startIndex]);
  let output = TextBuffer();
  let cursor = startIndex;
  let assignment = false;
  while (cursor < end) {
    const kind = tokens[cursor].kind;
    if (kind == TokenKind.equal) assignment = true;
    output.append(tokenKindName(kind));
    output.append(":");
    output.append(`${tokens[cursor].text.byteLength}`);
    output.append(":");
    output.append(tokens[cursor].text);
    output.append(";");
    cursor = cursor + 1;
  }
  const tree = Option.some(try parseExpressionTree(tokens, startIndex, end, inout statementNodes));
  return ExpressionSyntax({
    tokens: output.finish(),
    assignment,
    tree,
    offset: start.offset,
    line: start.line,
    column: start.column,
  });
}

function scanExpression(
  in tokens: Array<Token>,
  inout current: usize,
  in description: String,
  inout statementNodes: Array<Statement>
): ExpressionSyntax throws ParserError {
  const startIndex = current;
  const start = snapshot(tokens[current]);
  let parentheses: usize = 0;
  let brackets: usize = 0;
  let braces: usize = 0;
  let templates: usize = 0;
  while (true) {
    const kind = tokens[current].kind;
    if (kind == TokenKind.eof) throw fail(start, `unterminated ${description}`);
    if (
      kind == TokenKind.semicolon
      && parentheses == 0
      && brackets == 0
      && braces == 0
      && templates == 0
    ) break;
    if (
      kind == TokenKind.rightBrace
      && parentheses == 0
      && brackets == 0
      && braces == 0
      && templates == 0
    ) throw fail(start, `expected \`;\` after ${description}`);
    if (kind == TokenKind.leftParen) parentheses = parentheses + 1;
    else if (kind == TokenKind.rightParen && parentheses > 0) parentheses = parentheses - 1;
    else if (kind == TokenKind.leftBracket) brackets = brackets + 1;
    else if (kind == TokenKind.rightBracket && brackets > 0) brackets = brackets - 1;
    else if (kind == TokenKind.leftBrace) braces = braces + 1;
    else if (kind == TokenKind.rightBrace && braces > 0) braces = braces - 1;
    else if (kind == TokenKind.templateExpressionStart) templates = templates + 1;
    else if (kind == TokenKind.templateExpressionEnd && templates > 0) templates = templates - 1;
    current = current + 1;
  }
  if (current == startIndex) throw fail(start, `expected ${description}`);
  const expression = try projectExpressionRange(tokens, startIndex, current, inout statementNodes);
  current = current + 1;
  return expression;
}

function skipProjectedStatement(
  in tokens: Array<Token>,
  inout current: usize,
  inout statementNodes: Array<Statement>
): void throws ParserError {
  const kind = tokens[current].kind;
  if (kind == TokenKind.leftBrace) {
    try skipDelimited(tokens, inout current, TokenKind.leftBrace, TokenKind.rightBrace, "a statement block");
    return;
  }
  if (kind == TokenKind.ifKeyword) {
    current = current + 1;
    try skipDelimited(tokens, inout current, TokenKind.leftParen, TokenKind.rightParen, "an if condition");
    try skipProjectedStatement(tokens, inout current, inout statementNodes);
    if (takeIf(tokens, inout current, TokenKind.elseKeyword)) {
      try skipProjectedStatement(tokens, inout current, inout statementNodes);
    }
    return;
  }
  if (kind == TokenKind.whileKeyword || kind == TokenKind.forKeyword) {
    current = current + 1;
    try skipDelimited(tokens, inout current, TokenKind.leftParen, TokenKind.rightParen, "a loop condition");
    try skipProjectedStatement(tokens, inout current, inout statementNodes);
    return;
  }
  if (kind == TokenKind.matchKeyword) {
    current = current + 1;
    try skipDelimited(tokens, inout current, TokenKind.leftParen, TokenKind.rightParen, "a match subject");
    try skipDelimited(tokens, inout current, TokenKind.leftBrace, TokenKind.rightBrace, "match arms");
    return;
  }
  if (kind == TokenKind.asyncKeyword && current + 1 < tokens.length && tokens[current + 1].kind == TokenKind.scopeKeyword) {
    current = current + 2;
    try skipProjectedStatement(tokens, inout current, inout statementNodes);
    return;
  }
  if (kind == TokenKind.unsafeKeyword) {
    current = current + 1;
    try skipProjectedStatement(tokens, inout current, inout statementNodes);
    return;
  }
  const ignored = try scanExpression(tokens, inout current, "a statement", inout statementNodes);
  if (ignored.assignment) return;
}

function startsExecutorPlacement(in tokens: Array<Token>, current: usize): boolean {
  return (
      tokens[current].kind == TokenKind.awaitKeyword
      || (
        tokens[current].kind == TokenKind.identifier
        && tokens[current].text == "task"
      )
    )
    && current + 1 < tokens.length
    && tokens[current + 1].kind == TokenKind.onKeyword;
}

function projectedExecutorPlacementEnd(
  in tokens: Array<Token>,
  startIndex: usize
): usize throws ParserError {
  const start = snapshot(tokens[startIndex]);
  let current = startIndex;
  if (
    tokens[current].kind == TokenKind.awaitKeyword
    || (
      tokens[current].kind == TokenKind.identifier
      && tokens[current].text == "task"
    )
  ) {
    current = current + 1;
  }
  try expectKind(tokens, inout current, TokenKind.onKeyword, "`on` in an executor placement");
  let parentheses: usize = 0;
  let brackets: usize = 0;
  while (true) {
    const kind = tokens[current].kind;
    if (kind == TokenKind.eof) throw fail(start, "unterminated executor placement");
    if (
      kind == TokenKind.semicolon
      && parentheses == 0
      && brackets == 0
    ) return current;
    if (kind == TokenKind.leftBrace && parentheses == 0 && brackets == 0) break;
    if (kind == TokenKind.leftParen) parentheses = parentheses + 1;
    else if (kind == TokenKind.rightParen && parentheses > 0) parentheses = parentheses - 1;
    else if (kind == TokenKind.leftBracket) brackets = brackets + 1;
    else if (kind == TokenKind.rightBracket && brackets > 0) brackets = brackets - 1;
    current = current + 1;
  }
  try skipDelimited(tokens, inout current, TokenKind.leftBrace, TokenKind.rightBrace, "an executor-placement body");
  return current;
}

function parseProjectedBlock(
  in tokens: Array<Token>,
  inout current: usize,
  in description: String,
  inout nodes: Array<Statement>
): Array<usize> throws ParserError {
  const start = snapshot(tokens[current]);
  try expectKind(tokens, inout current, TokenKind.leftBrace, description);
  let statements = Array<usize>();
  while (tokens[current].kind != TokenKind.rightBrace && tokens[current].kind != TokenKind.eof) {
    const statement = try parseProjectedStatement(tokens, inout current, inout nodes);
    match (statement) {
      some(value) => statements.push(value);
      none => {}
    }
  }
  if (tokens[current].kind == TokenKind.eof) throw fail(start, `unterminated ${description}`);
  try expectKind(tokens, inout current, TokenKind.rightBrace, "`}` after a statement block");
  return statements;
}

function topLevelAssignmentIndex(
  in tokens: Array<Token>,
  start: usize
): Option<usize> {
  let current = start;
  let parentheses: usize = 0;
  let brackets: usize = 0;
  let braces: usize = 0;
  let templates: usize = 0;
  while (tokens[current].kind != TokenKind.eof) {
    const kind = tokens[current].kind;
    if (
      kind == TokenKind.semicolon
      && parentheses == 0
      && brackets == 0
      && braces == 0
      && templates == 0
    ) return Option<usize>.none;
    if (
      kind == TokenKind.equal
      && parentheses == 0
      && brackets == 0
      && braces == 0
      && templates == 0
    ) return Option.some(current);
    if (kind == TokenKind.leftParen) parentheses = parentheses + 1;
    else if (kind == TokenKind.rightParen && parentheses > 0) parentheses = parentheses - 1;
    else if (kind == TokenKind.leftBracket) brackets = brackets + 1;
    else if (kind == TokenKind.rightBracket && brackets > 0) brackets = brackets - 1;
    else if (kind == TokenKind.leftBrace) braces = braces + 1;
    else if (kind == TokenKind.rightBrace && braces > 0) braces = braces - 1;
    else if (kind == TokenKind.templateExpressionStart) templates = templates + 1;
    else if (kind == TokenKind.templateExpressionEnd && templates > 0) templates = templates - 1;
    current = current + 1;
  }
  return Option<usize>.none;
}

function parenthesizedExpressionEnd(
  in tokens: Array<Token>,
  start: usize,
  in description: String
): usize throws ParserError {
  let current = start;
  let depth: usize = 1;
  while (tokens[current].kind != TokenKind.eof) {
    if (tokens[current].kind == TokenKind.leftParen) depth = depth + 1;
    else if (tokens[current].kind == TokenKind.rightParen) {
      depth = depth - 1;
      if (depth == 0) return current;
    }
    current = current + 1;
  }
  throw fail(tokens[start], `unterminated ${description}`);
}

function projectedMatchEnd(
  in tokens: Array<Token>,
  start: usize
): usize throws ParserError {
  let current = start + 1;
  try skipDelimited(tokens, inout current, TokenKind.leftParen, TokenKind.rightParen, "a match subject");
  try skipDelimited(tokens, inout current, TokenKind.leftBrace, TokenKind.rightBrace, "match arms");
  return current;
}

function parseObjectBindings(
  in tokens: Array<Token>,
  inout current: usize,
  in fieldDescription: String
): Array<ObjectBinding> throws ParserError {
  let bindings = Array<ObjectBinding>();
  if (tokens[current].kind != TokenKind.rightBrace) {
    while (true) {
      const field = try expect(tokens, inout current, TokenKind.identifier, fieldDescription);
      let binding = snapshot(field);
      if (takeIf(tokens, inout current, TokenKind.colon)) {
        binding = try expect(tokens, inout current, TokenKind.identifier, "a pattern binding name");
      }
      bindings.push(ObjectBinding({
        fieldName: field.text.copyBytes(0, field.text.byteLength),
        bindingName: binding.text.copyBytes(0, binding.text.byteLength),
        fieldOffset: field.offset,
        fieldLine: field.line,
        fieldColumn: field.column,
        bindingOffset: binding.offset,
        bindingLine: binding.line,
        bindingColumn: binding.column,
      }));
      if (!takeIf(tokens, inout current, TokenKind.comma)) break;
      if (tokens[current].kind == TokenKind.rightBrace) break;
    }
  }
  try expectKind(tokens, inout current, TokenKind.rightBrace, "`}` ending an object pattern");
  return bindings;
}

function parseArrayBindings(
  in tokens: Array<Token>,
  inout current: usize
): Array<ArrayBinding> throws ParserError {
  let bindings = Array<ArrayBinding>();
  if (tokens[current].kind == TokenKind.rightBracket) {
    throw fail(tokens[current], "array destructuring requires at least one binding");
  }
  while (
    tokens[current].kind != TokenKind.rightBracket
    && tokens[current].kind != TokenKind.eof
  ) {
    if (takeIf(tokens, inout current, TokenKind.ellipsis)) {
      const spread = snapshot(tokens[current - 1]);
      const binding = try expect(
        tokens,
        inout current,
        TokenKind.identifier,
        "a rest binding name"
      );
      if (binding.text == "_") {
        throw fail(binding, "array rest requires a named binding");
      }
      bindings.push(ArrayBinding({
        kind: ArrayBindingKind.rest,
        bindingName: binding.text.copyBytes(0, binding.text.byteLength),
        offset: spread.offset,
        line: spread.line,
        column: spread.column,
        bindingOffset: binding.offset,
        bindingLine: binding.line,
        bindingColumn: binding.column,
      }));
      if (tokens[current].kind != TokenKind.rightBracket) {
        throw fail(tokens[current], "array rest must be the final binding");
      }
      break;
    }
    const binding = try expect(
      tokens,
      inout current,
      TokenKind.identifier,
      "an array binding name or `_`"
    );
    const discard = binding.text == "_";
    bindings.push(ArrayBinding({
      kind: discard ? ArrayBindingKind.discard : ArrayBindingKind.binding,
      bindingName: discard
        ? ""
        : binding.text.copyBytes(0, binding.text.byteLength),
      offset: binding.offset,
      line: binding.line,
      column: binding.column,
      bindingOffset: binding.offset,
      bindingLine: binding.line,
      bindingColumn: binding.column,
    }));
    if (!takeIf(tokens, inout current, TokenKind.comma)) break;
    if (tokens[current].kind == TokenKind.rightBracket) {
      throw fail(
        tokens[current],
        "array destructuring uses `_` instead of an empty or trailing position"
      );
    }
  }
  try expectKind(
    tokens,
    inout current,
    TokenKind.rightBracket,
    "`]` ending an array pattern"
  );
  return bindings;
}

function pushProjectedBlock(
  inout nodes: Array<Statement>,
  children: Array<usize>,
  in start: Token
): usize {
  return pushProjectedBlockAt(
    inout nodes,
    children,
    start.offset,
    start.line,
    start.column
  );
}

function pushProjectedBlockAt(
  inout nodes: Array<Statement>,
  children: Array<usize>,
  offset: usize,
  line: usize,
  column: usize
): usize {
  const index = nodes.length;
  nodes.push(Statement({
    kind: StatementKind.blockStatement,
    mutableBinding: false,
    name: "",
    nameOffset: 0,
    nameLine: 0,
    nameColumn: 0,
    typeAnnotation: Option<TypeReference>.none,
    expression: Option<ExpressionSyntax>.none,
    secondExpression: Option<ExpressionSyntax>.none,
    objectBindings: Array<ObjectBinding>(),
    children,
    offset,
    line,
    column,
  }));
  return index;
}

function parseProjectedBranch(
  in tokens: Array<Token>,
  inout current: usize,
  inout nodes: Array<Statement>
): usize throws ParserError {
  const start = snapshot(tokens[current]);
  let children = Array<usize>();
  if (tokens[current].kind == TokenKind.leftBrace) {
    children = try parseProjectedBlock(tokens, inout current, "a statement block", inout nodes);
  } else {
    const statement = try parseProjectedStatement(tokens, inout current, inout nodes);
    match (statement) {
      some(index) => {
        children.push(index);
        let offset = nodes[index].offset;
        let line = nodes[index].line;
        let column = nodes[index].column;
        if (
          nodes[index].kind == StatementKind.expressionStatement
          || nodes[index].kind == StatementKind.assignmentStatement
        ) {
          match (in nodes[index].expression) {
            some(expression) => {
              match (in expression.tree) {
                some(tree) => {
                  offset = tree.nodes[tree.root].offset;
                  line = tree.nodes[tree.root].line;
                  column = tree.nodes[tree.root].column;
                }
                none => {
                  offset = expression.offset;
                  line = expression.line;
                  column = expression.column;
                }
              }
            }
            none => {}
          }
        }
        return pushProjectedBlockAt(inout nodes, children, offset, line, column);
      }
      none => {}
    }
  }
  return pushProjectedBlock(inout nodes, children, start);
}

function parseProjectedStatement(
  in tokens: Array<Token>,
  inout current: usize,
  inout nodes: Array<Statement>
): Option<usize> throws ParserError {
  const kind = tokens[current].kind;
  // `dispatch` is a keyword only directly before a statement `while`.
  if (
    kind == TokenKind.identifier
    && tokens[current].text == "dispatch"
    && current + 1 < tokens.length
    && tokens[current + 1].kind == TokenKind.whileKeyword
  ) {
    const mark = snapshot(tokens[current]);
    current = current + 1;
    const parsed = try parseProjectedStatement(tokens, inout current, inout nodes);
    match (parsed) {
      some(index) => {
        nodes[index].dispatchLine = mark.line;
        nodes[index].dispatchColumn = mark.column;
      }
      none => {}
    }
    return parsed;
  }
  if (startsExecutorPlacement(tokens, current)) {
    const startIndex = current;
    const start = snapshot(tokens[current]);
    const end = try projectedExecutorPlacementEnd(tokens, current);
    const expression = try projectExpressionRange(tokens, startIndex, end, inout nodes);
    current = end;
    takeIf(tokens, inout current, TokenKind.semicolon);
    const index = nodes.length;
    nodes.push(Statement({
      kind: StatementKind.expressionStatement,
      mutableBinding: false,
      name: "",
      nameOffset: 0,
      nameLine: 0,
      nameColumn: 0,
      typeAnnotation: Option<TypeReference>.none,
      expression: Option.some(expression),
      secondExpression: Option<ExpressionSyntax>.none,
      objectBindings: Array<ObjectBinding>(),
      children: Array<usize>(),
      offset: start.offset,
      line: start.line,
      column: start.column,
    }));
    return Option.some(index);
  }
  if (kind == TokenKind.leftBrace) {
    const start = snapshot(tokens[current]);
    const statements = try parseProjectedBlock(tokens, inout current, "a statement block", inout nodes);
    return Option.some(pushProjectedBlock(inout nodes, statements, start));
  }
  if (kind == TokenKind.unsafeKeyword) {
    const start = snapshot(tokens[current]);
    current = current + 1;
    const bodyStart = snapshot(tokens[current]);
    const bodyStatements = try parseProjectedBlock(tokens, inout current, "an `unsafe` body", inout nodes);
    let children = Array<usize>();
    children.push(pushProjectedBlock(inout nodes, bodyStatements, bodyStart));
    const index = nodes.length;
    nodes.push(Statement({
      kind: StatementKind.unsafeStatement,
      mutableBinding: false,
      name: "",
      nameOffset: 0,
      nameLine: 0,
      nameColumn: 0,
      typeAnnotation: Option<TypeReference>.none,
      expression: Option<ExpressionSyntax>.none,
      secondExpression: Option<ExpressionSyntax>.none,
      objectBindings: Array<ObjectBinding>(),
      children,
      offset: start.offset,
      line: start.line,
      column: start.column,
    }));
    return Option.some(index);
  }
  if (kind == TokenKind.asyncKeyword) {
    const start = snapshot(tokens[current]);
    current = current + 1;
    try expectKind(tokens, inout current, TokenKind.scopeKeyword, "`scope` after `async`");
    let scopeName = "";
    let scopeNameOffset: usize = 0;
    let scopeNameLine: usize = 0;
    let scopeNameColumn: usize = 0;
    if (tokens[current].kind == TokenKind.identifier) {
      scopeName = copy tokens[current].text;
      scopeNameOffset = tokens[current].offset;
      scopeNameLine = tokens[current].line;
      scopeNameColumn = tokens[current].column;
      current = current + 1;
    }
    const bodyStart = snapshot(tokens[current]);
    const bodyStatements = try parseProjectedBlock(tokens, inout current, "an `async scope` body", inout nodes);
    let children = Array<usize>();
    children.push(pushProjectedBlock(inout nodes, bodyStatements, bodyStart));
    const index = nodes.length;
    nodes.push(Statement({
      kind: StatementKind.asyncScopeStatement,
      mutableBinding: false,
      name: scopeName,
      nameOffset: scopeNameOffset,
      nameLine: scopeNameLine,
      nameColumn: scopeNameColumn,
      typeAnnotation: Option<TypeReference>.none,
      expression: Option<ExpressionSyntax>.none,
      secondExpression: Option<ExpressionSyntax>.none,
      objectBindings: Array<ObjectBinding>(),
      children,
      offset: start.offset,
      line: start.line,
      column: start.column,
    }));
    return Option.some(index);
  }
  if (kind == TokenKind.ifKeyword) {
    const start = snapshot(tokens[current]);
    current = current + 1;
    const compileTime = takeIf(tokens, inout current, TokenKind.comptimeKeyword);
    const opening = compileTime ? "`(` after `if comptime`" : "`(` after `if`";
    try expectKind(tokens, inout current, TokenKind.leftParen, opening);
    const conditionStart = current;
    const conditionEnd = try parenthesizedExpressionEnd(tokens, current, "an if condition");
    const condition = try projectExpressionRange(tokens, conditionStart, conditionEnd, inout nodes);
    current = conditionEnd + 1;
    let children = Array<usize>();
    const thenBranch = try parseProjectedBranch(tokens, inout current, inout nodes);
    children.push(thenBranch);
    if (takeIf(tokens, inout current, TokenKind.elseKeyword)) {
      if (tokens[current].kind == TokenKind.ifKeyword) {
        if (compileTime && tokens[current + 1].kind != TokenKind.comptimeKeyword) {
          throw fail(tokens[current], "an `if comptime` chain continues with `else if comptime (...)`; to choose at run time, put the `if` inside a plain `else { ... }`");
        }
        const elseStatement = try parseProjectedStatement(tokens, inout current, inout nodes);
        match (elseStatement) {
          some(index) => children.push(index);
          none => {}
        }
      } else {
        const elseBranch = try parseProjectedBranch(tokens, inout current, inout nodes);
        children.push(elseBranch);
      }
    }
    const index = nodes.length;
    nodes.push(Statement({
      kind: StatementKind.ifStatement,
      mutableBinding: false,
      name: "",
      nameOffset: 0,
      nameLine: 0,
      nameColumn: 0,
      typeAnnotation: Option<TypeReference>.none,
      expression: Option.some(condition),
      secondExpression: Option<ExpressionSyntax>.none,
      objectBindings: Array<ObjectBinding>(),
      children,
      offset: start.offset,
      line: start.line,
      column: start.column,
      compileTime,
    }));
    return Option.some(index);
  }
  if (kind == TokenKind.matchKeyword) {
    const startIndex = current;
    const start = snapshot(tokens[current]);
    const end = try projectedMatchEnd(tokens, current);
    const expression = try projectExpressionRange(tokens, startIndex, end, inout nodes);
    current = end;
    const index = nodes.length;
    nodes.push(Statement({
      kind: StatementKind.matchStatement,
      mutableBinding: false,
      name: "",
      nameOffset: 0,
      nameLine: 0,
      nameColumn: 0,
      typeAnnotation: Option<TypeReference>.none,
      expression: Option.some(expression),
      secondExpression: Option<ExpressionSyntax>.none,
      objectBindings: Array<ObjectBinding>(),
      children: Array<usize>(),
      offset: start.offset,
      line: start.line,
      column: start.column,
    }));
    return Option.some(index);
  }
  if (kind == TokenKind.whileKeyword) {
    const start = snapshot(tokens[current]);
    current = current + 1;
    try expectKind(tokens, inout current, TokenKind.leftParen, "`(` after `while`");
    const conditionStart = current;
    const conditionEnd = try parenthesizedExpressionEnd(tokens, current, "a while condition");
    const condition = try projectExpressionRange(tokens, conditionStart, conditionEnd, inout nodes);
    current = conditionEnd + 1;
    const bodyStart = snapshot(tokens[current]);
    const bodyStatements = try parseProjectedBlock(tokens, inout current, "a `while` body", inout nodes);
    let children = Array<usize>();
    children.push(pushProjectedBlock(inout nodes, bodyStatements, bodyStart));
    const index = nodes.length;
    nodes.push(Statement({
      kind: StatementKind.whileStatement,
      mutableBinding: false,
      name: "",
      nameOffset: 0,
      nameLine: 0,
      nameColumn: 0,
      typeAnnotation: Option<TypeReference>.none,
      expression: Option.some(condition),
      secondExpression: Option<ExpressionSyntax>.none,
      objectBindings: Array<ObjectBinding>(),
      children,
      offset: start.offset,
      line: start.line,
      column: start.column,
    }));
    return Option.some(index);
  }
  if (
    kind == TokenKind.forKeyword
    || (
      kind == TokenKind.tryKeyword
      && tokens[current + 1].kind == TokenKind.forKeyword
    )
  ) {
    const start = snapshot(tokens[current]);
    const propagating = kind == TokenKind.tryKeyword;
    if (propagating) {
      current = current + 1;
      try expectKind(tokens, inout current, TokenKind.forKeyword, "`for` after `try`");
    } else {
      current = current + 1;
    }
    let asynchronous = takeIf(tokens, inout current, TokenKind.awaitKeyword);
    if (propagating && !asynchronous) {
      try expectKind(tokens, inout current, TokenKind.awaitKeyword, "`await` after `try for`");
      asynchronous = true;
    }
    try expectKind(tokens, inout current, TokenKind.leftParen, "`(` after `for`");
    try expectKind(tokens, inout current, TokenKind.constKeyword, "`const` in a read-only `for...of` binding");
    let bindingName = "";
    let bindingOffset: usize = 0;
    let bindingLine: usize = 0;
    let bindingColumn: usize = 0;
    let objectBindings = Array<ObjectBinding>();
    if (takeIf(tokens, inout current, TokenKind.leftBrace)) {
      objectBindings = try parseObjectBindings(tokens, inout current, "an iteration field name");
    } else {
      const binding = try expect(tokens, inout current, TokenKind.identifier, "an iteration binding");
      bindingName = binding.text.copyBytes(0, binding.text.byteLength);
      bindingOffset = binding.offset;
      bindingLine = binding.line;
      bindingColumn = binding.column;
    }
    try expectKind(tokens, inout current, TokenKind.ofKeyword, "`of` after an iteration binding");
    const mutableIterator = takeIf(tokens, inout current, TokenKind.inoutKeyword);
    const iterableStart = current;
    const iterableEnd = try parenthesizedExpressionEnd(tokens, current, "a for-of iterable");
    const iterable = try projectExpressionRange(tokens, iterableStart, iterableEnd, inout nodes);
    current = iterableEnd + 1;
    const bodyStart = snapshot(tokens[current]);
    const bodyStatements = try parseProjectedBlock(tokens, inout current, "a `for...of` body", inout nodes);
    let children = Array<usize>();
    children.push(pushProjectedBlock(inout nodes, bodyStatements, bodyStart));
    let statementKind = StatementKind.forStatement;
    if (asynchronous) statementKind = StatementKind.forAwaitStatement;
    if (propagating) statementKind = StatementKind.forTryAwaitStatement;
    const index = nodes.length;
    nodes.push(Statement({
      kind: statementKind,
      mutableBinding: mutableIterator,
      name: bindingName,
      nameOffset: bindingOffset,
      nameLine: bindingLine,
      nameColumn: bindingColumn,
      typeAnnotation: Option<TypeReference>.none,
      expression: Option.some(iterable),
      secondExpression: Option<ExpressionSyntax>.none,
      objectBindings,
      children,
      offset: start.offset,
      line: start.line,
      column: start.column,
    }));
    return Option.some(index);
  }
  if (kind == TokenKind.constKeyword || kind == TokenKind.letKeyword) {
    const start = snapshot(tokens[current]);
    const mutableBinding = kind == TokenKind.letKeyword;
    current = current + 1;
    let name = "";
    let nameOffset: usize = 0;
    let nameLine: usize = 0;
    let nameColumn: usize = 0;
    let objectBindings = Array<ObjectBinding>();
    let arrayBindings = Array<ArrayBinding>();
    let objectPattern = false;
    let arrayPattern = false;
    if (takeIf(tokens, inout current, TokenKind.leftBrace)) {
      objectPattern = true;
      objectBindings = try parseObjectBindings(tokens, inout current, "an object field name");
    } else if (takeIf(tokens, inout current, TokenKind.leftBracket)) {
      arrayPattern = true;
      arrayBindings = try parseArrayBindings(tokens, inout current);
    } else {
      const binding = try expect(tokens, inout current, TokenKind.identifier, "a variable name");
      name = binding.text.copyBytes(0, binding.text.byteLength);
      nameOffset = binding.offset;
      nameLine = binding.line;
      nameColumn = binding.column;
    }
    let typeAnnotation = Option<TypeReference>.none;
    if (takeIf(tokens, inout current, TokenKind.colon)) {
      let pendingGreater: usize = 0;
      const parsedType = try parseType(tokens, inout current, inout pendingGreater);
      typeAnnotation = Option.some(parsedType);
    }
    let expression = Option<ExpressionSyntax>.none;
    if (takeIf(tokens, inout current, TokenKind.semicolon)) {
      if (objectPattern || arrayPattern) {
        throw fail(start, "destructuring requires an initializer");
      }
      if (!mutableBinding) throw fail(start, "const declarations require an initializer");
    } else {
      try expectKind(tokens, inout current, TokenKind.equal, "`=` in a variable declaration");
      const scanned = try scanExpression(tokens, inout current, "a variable initializer", inout nodes);
      expression = Option.some(scanned);
    }
    const index = nodes.length;
    nodes.push(Statement({
      kind: objectPattern
        || arrayPattern
        ? StatementKind.destructureStatement
        : StatementKind.variableStatement,
      mutableBinding,
      name,
      nameOffset,
      nameLine,
      nameColumn,
      typeAnnotation,
      expression,
      secondExpression: Option<ExpressionSyntax>.none,
      objectBindings,
      arrayBindings,
      children: Array<usize>(),
      offset: start.offset,
      line: start.line,
      column: start.column,
    }));
    return Option.some(index);
  }
  if (kind == TokenKind.returnKeyword) {
    const start = snapshot(tokens[current]);
    current = current + 1;
    let expression = Option<ExpressionSyntax>.none;
    if (!takeIf(tokens, inout current, TokenKind.semicolon)) {
      const scanned = try scanExpression(tokens, inout current, "a return value", inout nodes);
      expression = Option.some(scanned);
    }
    const index = nodes.length;
    nodes.push(Statement({
      kind: StatementKind.returnStatement,
      mutableBinding: false,
      name: "",
      nameOffset: 0,
      nameLine: 0,
      nameColumn: 0,
      typeAnnotation: Option<TypeReference>.none,
      expression,
      secondExpression: Option<ExpressionSyntax>.none,
      objectBindings: Array<ObjectBinding>(),
      children: Array<usize>(),
      offset: start.offset,
      line: start.line,
      column: start.column,
    }));
    return Option.some(index);
  }
  if (
    kind == TokenKind.throwKeyword
    || kind == TokenKind.yieldKeyword
    || kind == TokenKind.selectKeyword
  ) {
    const start = snapshot(tokens[current]);
    current = current + 1;
    const description = kind == TokenKind.throwKeyword
      ? "a thrown value"
      : kind == TokenKind.yieldKeyword ? "a yielded value" : "a selected value";
    const expression = try scanExpression(
      tokens,
      inout current,
      description,
      inout nodes
    );
    const index = nodes.length;
    nodes.push(Statement({
      kind: kind == TokenKind.throwKeyword
        ? StatementKind.throwStatement
        : kind == TokenKind.yieldKeyword
          ? StatementKind.yieldStatement
          : StatementKind.selectStatement,
      mutableBinding: false,
      name: "",
      nameOffset: 0,
      nameLine: 0,
      nameColumn: 0,
      typeAnnotation: Option<TypeReference>.none,
      expression: Option.some(expression),
      secondExpression: Option<ExpressionSyntax>.none,
      objectBindings: Array<ObjectBinding>(),
      children: Array<usize>(),
      offset: start.offset,
      line: start.line,
      column: start.column,
    }));
    return Option.some(index);
  }
  if (kind == TokenKind.breakKeyword || kind == TokenKind.continueKeyword) {
    const start = snapshot(tokens[current]);
    current = current + 1;
    try expectKind(tokens, inout current, TokenKind.semicolon, "`;` after loop control");
    const index = nodes.length;
    nodes.push(Statement({
      kind: kind == TokenKind.breakKeyword
        ? StatementKind.breakStatement
        : StatementKind.continueStatement,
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
      offset: start.offset,
      line: start.line,
      column: start.column,
    }));
    return Option.some(index);
  }
  const start = snapshot(tokens[current]);
  const assignment = topLevelAssignmentIndex(tokens, current);
  match (assignment) {
    some(equalIndex) => {
      const target = try projectExpressionRange(tokens, current, equalIndex, inout nodes);
      current = equalIndex + 1;
      const value = try scanExpression(tokens, inout current, "an assignment value", inout nodes);
      const index = nodes.length;
      nodes.push(Statement({
        kind: StatementKind.assignmentStatement,
        mutableBinding: false,
        name: "",
        nameOffset: 0,
        nameLine: 0,
        nameColumn: 0,
        typeAnnotation: Option<TypeReference>.none,
        expression: Option.some(target),
        secondExpression: Option.some(value),
        objectBindings: Array<ObjectBinding>(),
        children: Array<usize>(),
        offset: start.offset,
        line: start.line,
        column: start.column,
      }));
      return Option.some(index);
    }
    none => {}
  }
  const scanned = try scanExpression(tokens, inout current, "an expression statement", inout nodes);
  const index = nodes.length;
  nodes.push(Statement({
    kind: StatementKind.expressionStatement,
    mutableBinding: false,
    name: "",
    nameOffset: 0,
    nameLine: 0,
    nameColumn: 0,
    typeAnnotation: Option<TypeReference>.none,
    expression: Option.some(scanned),
    secondExpression: Option<ExpressionSyntax>.none,
    objectBindings: Array<ObjectBinding>(),
    children: Array<usize>(),
    offset: start.offset,
    line: start.line,
    column: start.column,
  }));
  return Option.some(index);
}

function parseImport(
  in tokens: Array<Token>,
  inout current: usize,
  inout selectiveImportCounter: usize
): ImportDeclaration throws ParserError {
  const start = try expect(tokens, inout current, TokenKind.importKeyword, "an import declaration");
  let moduleName = "";
  let bindings = Array<ImportBinding>();
  let selective = false;
  if (takeIf(tokens, inout current, TokenKind.leftBrace)) {
    selective = true;
    moduleName = `__z_selective_import_${selectiveImportCounter}`;
    selectiveImportCounter = selectiveImportCounter + 1;
    if (tokens[current].kind == TokenKind.rightBrace) {
      throw fail(tokens[current], "a selective import requires at least one imported name");
    }
    while (true) {
      const imported = try expect(tokens, inout current, TokenKind.identifier, "an imported name");
      let localName = imported.text.copyBytes(0, imported.text.byteLength);
      if (takeIf(tokens, inout current, TokenKind.asKeyword)) {
        const local = try expect(tokens, inout current, TokenKind.identifier, "a local import alias");
        localName = local.text.copyBytes(0, local.text.byteLength);
      }
      bindings.push(ImportBinding({
        importedName: imported.text.copyBytes(0, imported.text.byteLength),
        localName,
        offset: imported.offset,
        line: imported.line,
        column: imported.column,
      }));
      if (!takeIf(tokens, inout current, TokenKind.comma)) break;
      if (tokens[current].kind == TokenKind.rightBrace) break;
    }
    try expectKind(tokens, inout current, TokenKind.rightBrace, "`}` after selective imports");
  } else {
    const module = try expect(tokens, inout current, TokenKind.identifier, "an import name");
    moduleName = module.text.copyBytes(0, module.text.byteLength);
  }
  try expectKind(tokens, inout current, TokenKind.fromKeyword, "`from`");
  const header = try expect(tokens, inout current, TokenKind.string, "a module path");
  try expectKind(tokens, inout current, TokenKind.semicolon, "`;` after an import declaration");
  return ImportDeclaration({
    moduleName,
    bindings,
    selective,
    header: header.text.copyBytes(0, header.text.byteLength),
    offset: start.offset,
    line: start.line,
    column: start.column,
  });
}

// `export { name, other as alias } from "module";` after `export`.
function parseReexport(
  in tokens: Array<Token>,
  inout current: usize,
  inout reexportCounter: usize,
  startOffset: usize,
  startLine: usize,
  startColumn: usize
): ImportDeclaration throws ParserError {
  try expectKind(tokens, inout current, TokenKind.leftBrace, "`{` after `export`");
  if (tokens[current].kind == TokenKind.rightBrace) {
    throw fail(tokens[current], "a re-export requires at least one name");
  }
  let bindings = Array<ImportBinding>();
  while (true) {
    const exported = try expect(tokens, inout current, TokenKind.identifier, "a re-exported name");
    let localName = exported.text.copyBytes(0, exported.text.byteLength);
    if (takeIf(tokens, inout current, TokenKind.asKeyword)) {
      const alias = try expect(tokens, inout current, TokenKind.identifier, "a re-export alias");
      localName = alias.text.copyBytes(0, alias.text.byteLength);
    }
    bindings.push(ImportBinding({
      importedName: exported.text.copyBytes(0, exported.text.byteLength),
      localName,
      offset: exported.offset,
      line: exported.line,
      column: exported.column,
    }));
    if (!takeIf(tokens, inout current, TokenKind.comma)) break;
    if (tokens[current].kind == TokenKind.rightBrace) break;
  }
  try expectKind(tokens, inout current, TokenKind.rightBrace, "`}` after re-exported names");
  if (tokens[current].kind != TokenKind.fromKeyword) {
    throw fail(tokens[current], "a re-export names its module: `export { name } from \"./module.zs\";`");
  }
  current = current + 1;
  const header = try expect(tokens, inout current, TokenKind.string, "a module path");
  try expectKind(tokens, inout current, TokenKind.semicolon, "`;` after a re-export");
  const moduleName = `__z_reexport_${reexportCounter}`;
  reexportCounter = reexportCounter + 1;
  return ImportDeclaration({
    reexport: true,
    moduleName,
    bindings,
    selective: true,
    header: header.text.copyBytes(0, header.text.byteLength),
    offset: startOffset,
    line: startLine,
    column: startColumn,
  });
}

function parseFunctionDeclaration(
  in tokens: Array<Token>,
  inout current: usize,
  nativeCExport: boolean,
  asynchronous: boolean,
  isStatic: boolean,
  visibility: Visibility,
  signatureOnly: boolean
): FunctionDeclaration throws ParserError {
  let pendingGreater: usize = 0;
  const start = try expect(tokens, inout current, TokenKind.functionKeyword, "a function declaration");
  const name = try expect(tokens, inout current, TokenKind.identifier, "a function name");
  const typeParameters = try parseTypeParameters(tokens, inout current, inout pendingGreater);
  try expectKind(tokens, inout current, TokenKind.leftParen, "`(` after a function name");

  let receiverMode = ReceiverMode.none;
  if (current + 1 < tokens.length && tokens[current + 1].kind == TokenKind.identifier && tokens[current + 1].text == "this") {
    if (tokens[current].kind == TokenKind.inoutKeyword) {
      receiverMode = ReceiverMode.inputOutput;
      current = current + 2;
    } else if (tokens[current].kind == TokenKind.identifier && tokens[current].text == "move") {
      receiverMode = ReceiverMode.move;
      current = current + 2;
    }
    if (receiverMode != ReceiverMode.none && tokens[current].kind != TokenKind.rightParen) {
      try expectKind(tokens, inout current, TokenKind.comma, "`,` after a receiver capability");
    }
  }

  const parameters = try parseParameters(tokens, inout current, inout pendingGreater);
  try expectKind(tokens, inout current, TokenKind.rightParen, "`)` after function parameters");
  try expectKind(tokens, inout current, TokenKind.colon, "`:` before a function return type");
  const returnType = try parseType(tokens, inout current, inout pendingGreater);
  let errorType = Option<TypeReference>.none;
  if (takeIf(tokens, inout current, TokenKind.throwsKeyword)) {
    const error = try parseType(tokens, inout current, inout pendingGreater);
    errorType = Option.some(error);
  }
  let executorAffinity = "";
  let threadContract = "";
  if (takeIf(tokens, inout current, TokenKind.onKeyword)) {
    const executor = try expect(tokens, inout current, TokenKind.identifier, "an executor name after `on`");
    try expectKind(tokens, inout current, TokenKind.dot, "`.` in an executor name");
    const member = try expect(tokens, inout current, TokenKind.identifier, "an executor member after `.`");
    if (member.text == "any") threadContract = `${executor.text}.${member.text}`;
    else executorAffinity = `${executor.text}.${member.text}`;
  }
  // Keep the selector as source evidence for native protocol and subclass checks.
  let objectiveCSelector = "";
  if (takeIf(tokens, inout current, TokenKind.asKeyword)) {
    const selector = try expect(
      tokens,
      inout current,
      TokenKind.string,
      "an Objective-C selector string after `as`"
    );
    objectiveCSelector = selector.text.copyBytes(0, selector.text.byteLength);
  }
  let body = StatementArena({ nodes: Array<Statement>(), roots: Array<usize>() });
  let rawLanguage = "";
  let rawSource = "";
  let rawLine: usize = 0;
  let rawColumn: usize = 0;
  if (signatureOnly) {
    try expectKind(tokens, inout current, TokenKind.semicolon, "`;` after a function signature");
  } else if (takeIf(tokens, inout current, TokenKind.equal)) {
    const raw = try expect(tokens, inout current, TokenKind.identifier, "`raw` after `=`");
    if (raw.text != "raw") {
      throw fail(raw, "a native function body must use `= raw c`, `= raw cpp`, or `= raw objc`");
    }
    const language = try expect(
      tokens,
      inout current,
      TokenKind.identifier,
      "`c`, `cpp`, or `objc` after `raw`"
    );
    if (
      language.text != "c"
      && language.text != "cpp"
      && language.text != "objc"
    ) throw fail(language, "raw native language must be `c`, `cpp`, or `objc`");
    rawLanguage = language.text.copyBytes(0, language.text.byteLength);
    try expectKind(tokens, inout current, TokenKind.leftBrace, "`{` starting a raw native body");
    const rawBody = try expect(tokens, inout current, TokenKind.rawBody, "raw native source");
    rawSource = rawBody.text.copyBytes(0, rawBody.text.byteLength);
    rawLine = rawBody.line;
    rawColumn = rawBody.column;
    try expectKind(tokens, inout current, TokenKind.rightBrace, "`}` ending a raw native body");
  } else if (
    tokens[current].kind == TokenKind.leftBrace
    && current + 1 < tokens.length
    && tokens[current + 1].kind == TokenKind.rawBody
  ) {
    // After `@raw(...)`; the caller records the language.
    current = current + 1;
    const rawBody = snapshot(tokens[current]);
    current = current + 1;
    rawSource = rawBody.text.copyBytes(0, rawBody.text.byteLength);
    rawLine = rawBody.line;
    rawColumn = rawBody.column;
    try expectKind(tokens, inout current, TokenKind.rightBrace, "`}` ending a raw native body");
  } else {
    let bodyNodes = Array<Statement>();
    const bodyRoots = try parseProjectedBlock(
      tokens,
      inout current,
      `the body of ${name.text}`,
      inout bodyNodes
    );
    body = StatementArena({ nodes: bodyNodes, roots: bodyRoots });
  }
  return FunctionDeclaration({
    name: name.text.copyBytes(0, name.text.byteLength),
    testDeclaration: false,
    testName: "",
    nativeCExport,
    asynchronous,
    staticMethod: isStatic,
    visibility,
    typeParameters,
    receiverMode,
    parameters,
    returnType,
    errorType,
    executorAffinity,
    threadContract,
    objectiveCSelector,
    rawLanguage,
    rawSource,
    rawLine,
    rawColumn,
    body,
    offset: start.offset,
    line: start.line,
    column: start.column,
  });
}

function parseTestDeclaration(
  in tokens: Array<Token>,
  inout current: usize
): FunctionDeclaration throws ParserError {
  const start = try expect(tokens, inout current, TokenKind.identifier, "`test`");
  if (start.text != "test") throw fail(start, "expected a test declaration");
  const displayName = try expect(tokens, inout current, TokenKind.string, "a test name string after `test`");
  if (displayName.text.byteLength == 0) throw fail(displayName, "a test name cannot be empty");
  // `on thread.main` lets the body call main-thread code; the runner already
  // calls every test on the process main thread.
  let executorAffinity = "";
  if (takeIf(tokens, inout current, TokenKind.onKeyword)) {
    const executor = try expect(tokens, inout current, TokenKind.identifier, "`thread` after `on`");
    try expectKind(tokens, inout current, TokenKind.dot, "`.` in an executor name");
    const member = try expect(tokens, inout current, TokenKind.identifier, "`main` after `thread.`");
    if (executor.text != "thread" || member.text != "main") {
      throw fail(executor, "a test can only run `on thread.main`");
    }
    executorAffinity = "thread.main";
  }
  let bodyNodes = Array<Statement>();
  const bodyRoots = try parseProjectedBlock(
    tokens,
    inout current,
    "a test body",
    inout bodyNodes
  );
  return FunctionDeclaration({
    name: `__z_test_${start.offset}`,
    testDeclaration: true,
    testName: displayName.text.copyBytes(0, displayName.text.byteLength),
    nativeCExport: false,
    asynchronous: false,
    staticMethod: false,
    visibility: Visibility.privateVisibility,
    typeParameters: Array<TypeParameter>(),
    receiverMode: ReceiverMode.none,
    parameters: Array<Parameter>(),
    returnType: TypeReference({
      name: "void",
      references: Array<TypeNameReference>(),
      offset: start.offset,
      line: start.line,
      column: start.column,
    }),
    errorType: Option.some(TypeReference({
      name: "String",
      references: Array<TypeNameReference>(),
      offset: start.offset,
      line: start.line,
      column: start.column,
    })),
    executorAffinity,
    threadContract: "",
    body: StatementArena({ nodes: bodyNodes, roots: bodyRoots }),
    offset: start.offset,
    line: start.line,
    column: start.column,
  });
}

function parseConstructor(
  in tokens: Array<Token>,
  inout current: usize,
  in ownerName: String,
  visibility: Visibility
): ConstructorDeclaration throws ParserError {
  let pendingGreater: usize = 0;
  const start = try expect(tokens, inout current, TokenKind.constructorKeyword, "a constructor declaration");
  try expectKind(tokens, inout current, TokenKind.leftParen, "`(` after `constructor`");
  const parameters = try parseParameters(tokens, inout current, inout pendingGreater);
  try expectKind(tokens, inout current, TokenKind.rightParen, "`)` after constructor parameters");
  let errorType = Option<TypeReference>.none;
  if (takeIf(tokens, inout current, TokenKind.throwsKeyword)) {
    const error = try parseType(tokens, inout current, inout pendingGreater);
    errorType = Option.some(error);
  }
  let bodyNodes = Array<Statement>();
  const bodyRoots = try parseProjectedBlock(
    tokens,
    inout current,
    `the constructor body of ${ownerName}`,
    inout bodyNodes
  );
  const body = StatementArena({ nodes: bodyNodes, roots: bodyRoots });
  return ConstructorDeclaration({
    visibility,
    parameters,
    errorType,
    body,
    offset: start.offset,
    line: start.line,
    column: start.column,
  });
}

function parseAggregateDeclaration(
  in tokens: Array<Token>,
  inout current: usize,
  keyword: TokenKind,
  kind: DeclarationKind,
  nativeCLayout: boolean,
  aggregateReadonly: boolean,
  in description: String
): AggregateDeclaration throws ParserError {
  let pendingGreater: usize = 0;
  const start = try expect(tokens, inout current, keyword, description);
  const name = try expect(tokens, inout current, TokenKind.identifier, `a name after ${start.text}`);
  const typeParameters = try parseTypeParameters(tokens, inout current, inout pendingGreater);
  let nativeBase = Option<TypeReference>.none;
  if (tokens[current].kind == TokenKind.identifier && tokens[current].text == "extends") {
    current = current + 1;
    nativeBase = Option.some(try parseType(tokens, inout current, inout pendingGreater));
  }
  let executorAffinity = "";
  if (takeIf(tokens, inout current, TokenKind.onKeyword)) {
    const executor = try expect(tokens, inout current, TokenKind.identifier, "an executor name after `on`");
    try expectKind(tokens, inout current, TokenKind.dot, "`.` in an executor name");
    const member = try expect(tokens, inout current, TokenKind.identifier, "an executor member after `.`");
    executorAffinity = `${executor.text}.${member.text}`;
  }
  let implementedTraits = Array<TypeReference>();
  if (takeIf(tokens, inout current, TokenKind.implementsKeyword)) {
    while (true) {
      const implemented = try parseType(tokens, inout current, inout pendingGreater);
      implementedTraits.push(implemented);
      if (!takeIf(tokens, inout current, TokenKind.comma)) break;
    }
  }
  try expectKind(tokens, inout current, TokenKind.leftBrace, `the body of ${name.text}`);

  let fields = Array<FieldDeclaration>();
  let methods = Array<FunctionDeclaration>();
  let initializer = Option<ConstructorDeclaration>.none;
  let deinitializer = Option<DeinitDeclaration>.none;
  let hasConstructor = false;
  let hasDeinitializer = false;
  while (tokens[current].kind != TokenKind.rightBrace && tokens[current].kind != TokenKind.eof) {
    const memberAttributes = try parseAttributes(tokens, inout current);
    try rejectNonThreadAttributes(memberAttributes, "a class, struct, or trait member");
    let visibility = Visibility.publicVisibility;
    let visibilitySpecified = false;
    let visibilityText = "";
    if (takeIf(tokens, inout current, TokenKind.publicKeyword)) {
      visibility = Visibility.publicVisibility;
      visibilitySpecified = true;
      visibilityText = "public";
    }
    else if (takeIf(tokens, inout current, TokenKind.internalKeyword)) {
      visibility = Visibility.internalVisibility;
      visibilitySpecified = true;
      visibilityText = "internal";
    }
    else if (takeIf(tokens, inout current, TokenKind.privateKeyword)) {
      visibility = Visibility.privateVisibility;
      visibilitySpecified = true;
      visibilityText = "private";
    }
    if (tokens[current].kind == TokenKind.constructorKeyword) {
      try rejectThreadAttribute(memberAttributes.thread, "a constructor; the type's attribute decides where it runs");
      try rejectCondition(memberAttributes, "a constructor; choose platform code inside it with `if comptime`");
      if (hasConstructor) throw fail(tokens[current], `${name.text} cannot declare more than one constructor`);
      const parsed = try parseConstructor(tokens, inout current, name.text, visibility);
      initializer = Option.some(parsed);
      hasConstructor = true;
      continue;
    }
    if (tokens[current].kind == TokenKind.deinitKeyword) {
      if (visibilitySpecified) {
        throw fail(tokens[current], `\`${visibilityText}\` cannot modify a deinit block`);
      }
      if (hasDeinitializer) throw fail(tokens[current], `${name.text} cannot declare more than one deinit block`);
      try rejectCondition(memberAttributes, "a deinit block; choose platform code inside it with `if comptime`");
      const cleanupToken = try expect(tokens, inout current, TokenKind.deinitKeyword, "a deinit declaration");
      let cleanupThreadContract = "";
      if (takeIf(tokens, inout current, TokenKind.onKeyword)) {
        const executor = try expect(tokens, inout current, TokenKind.identifier, "thread in a deinit contract");
        try expectKind(tokens, inout current, TokenKind.dot, "`.` in a deinit contract");
        const member = try expect(tokens, inout current, TokenKind.identifier, "any in a deinit contract");
        if (member.text != "any") throw fail(member,
          "a deinit execution contract must be `on thread.any`; use aggregate affinity for thread.main cleanup");
        cleanupThreadContract = `${executor.text}.${member.text}`;
      }
      if (memberAttributes.thread.value.byteLength > 0) {
        if (cleanupThreadContract.byteLength > 0) throw duplicateThread(memberAttributes.thread);
        if (memberAttributes.thread.value != "any") throw fail(memberAttributes.thread.token,
          "a deinit runs anywhere only as `@thread(any) deinit`; mark the type `@thread(main)` for main-thread cleanup");
        cleanupThreadContract = "thread.any";
      }
      let bodyNodes = Array<Statement>();
      const bodyRoots = try parseProjectedBlock(
        tokens,
        inout current,
        `the deinit body of ${name.text}`,
        inout bodyNodes
      );
      const body = StatementArena({ nodes: bodyNodes, roots: bodyRoots });
      deinitializer = Option.some(DeinitDeclaration({
        threadContract: move cleanupThreadContract,
        body,
        offset: cleanupToken.offset,
        line: cleanupToken.line,
        column: cleanupToken.column,
      }));
      hasDeinitializer = true;
      continue;
    }

    const fieldReadonly = takeIf(tokens, inout current, TokenKind.readonlyKeyword);
    let isOverride = false;
    if (tokens[current].kind == TokenKind.identifier && tokens[current].text == "override"
      && tokens[current + 1].kind != TokenKind.colon) {
      current = current + 1;
      isOverride = true;
    }
    const isStatic = takeIf(tokens, inout current, TokenKind.staticKeyword);
    const optimization = try takeOptimizationMark(tokens, inout current);
    const asynchronous = takeIf(tokens, inout current, TokenKind.asyncKeyword);
    if (tokens[current].kind == TokenKind.functionKeyword) {
      if (fieldReadonly) throw fail(tokens[current], "`readonly` applies to stored fields, not methods");
      let method = try parseFunctionDeclaration(tokens, inout current, false, asynchronous, isStatic, visibility, false);
      try applyFunctionThread(inout method, memberAttributes.thread, false);
      method.condition = copy memberAttributes.conditionExpression;
      method.overrideMethod = isOverride;
      applyOptimizationMark(inout method, optimization);
      methods.push(method);
      continue;
    }
    if (isOverride) throw fail(tokens[current], "`override` must precede a function declaration");
    if (asynchronous) throw fail(tokens[current], "`async` must precede a function declaration");
    if (isStatic) throw fail(tokens[current], "static fields are not implemented");
    const field = try expect(tokens, inout current, TokenKind.identifier, "a field or method declaration");
    const optionalField = takeIf(tokens, inout current, TokenKind.question);
    if (optionalField && kind != DeclarationKind.structDeclaration) {
      throw fail(field, "optional stored fields are currently supported only on value structs");
    }
    try expectKind(tokens, inout current, TokenKind.colon, "`:` after a field name");
    const declaredType = try parseType(tokens, inout current, inout pendingGreater);
    let fieldExecutorAffinity = "";
    if (takeIf(tokens, inout current, TokenKind.onKeyword)) {
      const executor = try expect(tokens, inout current, TokenKind.identifier, "an executor name after `on`");
      try expectKind(tokens, inout current, TokenKind.dot, "`.` in an executor name");
      const member = try expect(tokens, inout current, TokenKind.identifier, "an executor member after `.`");
      fieldExecutorAffinity = `${executor.text}.${member.text}`;
    }
    if (memberAttributes.thread.value.byteLength > 0) {
      if (fieldExecutorAffinity.byteLength > 0) throw duplicateThread(memberAttributes.thread);
      fieldExecutorAffinity = `thread.${memberAttributes.thread.value}`;
    }
    if (optionalField && tokens[current].kind == TokenKind.equal) {
      throw fail(
        tokens[current],
        `optional field "${field.text}" already defaults to Option.none; remove the default or declare "${field.text}: ${declaredType.name} = ..." when a concrete default is intended`
      );
    }
    let typeReferences = Array<TypeNameReference>();
    appendTypeNameReferences(inout typeReferences, declaredType.references);
    let type = TypeReference({
      name: declaredType.name.copyBytes(0, declaredType.name.byteLength),
      references: typeReferences,
      offset: declaredType.offset,
      line: declaredType.line,
      column: declaredType.column,
    });
    if (optionalField) {
      let references = Array<TypeNameReference>();
      references.push(TypeNameReference({
        name: "Option",
        offset: field.offset,
        line: field.line,
        column: field.column,
      }));
      appendTypeNameReferences(inout references, declaredType.references);
      type = TypeReference({
        name: `Option<${declaredType.name}>`,
        references,
        offset: declaredType.offset,
        line: declaredType.line,
        column: declaredType.column,
      });
    }
    let defaultValue = Option<ExpressionSyntax>.none;
    let defaultNodes = Array<Statement>();
    const hasDefault = takeIf(tokens, inout current, TokenKind.equal);
    if (hasDefault) {
      const value = try scanExpression(
        tokens,
        inout current,
        "a field default value",
        inout defaultNodes
      );
      defaultValue = Option.some(value);
    } else {
      try expectKind(tokens, inout current, TokenKind.semicolon, "`;` after a field declaration");
    }
    fields.push(FieldDeclaration({
      name: field.text.copyBytes(0, field.text.byteLength),
      type,
      executorAffinity: fieldExecutorAffinity,
      optionalField,
      defaultValue,
      defaultStatements: StatementArena({
        nodes: defaultNodes,
        roots: Array<usize>(),
      }),
      visibility,
      readonlyField: aggregateReadonly || fieldReadonly,
      condition: copy memberAttributes.conditionExpression,
      offset: field.offset,
      line: field.line,
      column: field.column,
    }));
  }
  try expectKind(tokens, inout current, TokenKind.rightBrace, "`}` after an aggregate declaration");
  return AggregateDeclaration({
    kind,
    name: name.text.copyBytes(0, name.text.byteLength),
    nativeCLayout,
    nativeBase,
    typeParameters,
    executorAffinity,
    implementedTraits,
    fields,
    constructorDeclaration: initializer,
    methods,
    deinitializer,
    offset: start.offset,
    line: start.line,
    column: start.column,
  });
}

function parseTraitDeclaration(
  in tokens: Array<Token>,
  inout current: usize
): TraitDeclaration throws ParserError {
  let pendingGreater: usize = 0;
  const start = try expect(tokens, inout current, TokenKind.traitKeyword, "a trait declaration");
  const name = try expect(tokens, inout current, TokenKind.identifier, "a trait name");
  const typeParameters = try parseTypeParameters(tokens, inout current, inout pendingGreater);
  let executorAffinity = "";
  if (takeIf(tokens, inout current, TokenKind.onKeyword)) {
    const executor = try expect(tokens, inout current, TokenKind.identifier, "an executor name after `on`");
    try expectKind(tokens, inout current, TokenKind.dot, "`.` in an executor name");
    const member = try expect(tokens, inout current, TokenKind.identifier, "an executor member after `.`");
    executorAffinity = `${executor.text}.${member.text}`;
  }
  try expectKind(tokens, inout current, TokenKind.leftBrace, `the body of ${name.text}`);
  let methods = Array<FunctionDeclaration>();
  while (tokens[current].kind != TokenKind.rightBrace && tokens[current].kind != TokenKind.eof) {
    const methodAttributes = try parseAttributes(tokens, inout current);
    try rejectNonThreadAttributes(methodAttributes, "a class, struct, or trait member");
    try rejectCondition(methodAttributes, "a trait requirement; every implementor must provide it");
    const asynchronous = takeIf(tokens, inout current, TokenKind.asyncKeyword);
    let method = try parseFunctionDeclaration(
      tokens,
      inout current,
      false,
      asynchronous,
      false,
      Visibility.publicVisibility,
      true
    );
    try applyFunctionThread(inout method, methodAttributes.thread, false);
    methods.push(method);
  }
  try expectKind(tokens, inout current, TokenKind.rightBrace, "`}` after a trait declaration");
  return TraitDeclaration({
    name: name.text.copyBytes(0, name.text.byteLength),
    typeParameters,
    executorAffinity,
    methods,
    offset: start.offset,
    line: start.line,
    column: start.column,
  });
}

function parseTypeAliasDeclaration(
  in tokens: Array<Token>,
  inout current: usize
): TypeAliasDeclaration throws ParserError {
  let pendingGreater: usize = 0;
  const start = try expect(tokens, inout current, TokenKind.identifier, "`type`");
  const name = try expect(tokens, inout current, TokenKind.identifier, "a type alias name");
  try expectKind(tokens, inout current, TokenKind.equal, "`=` after a type alias name");
  const target = try parseType(tokens, inout current, inout pendingGreater);
  try expectKind(tokens, inout current, TokenKind.semicolon, "`;` after a type alias");
  return TypeAliasDeclaration({
    name: name.text.copyBytes(0, name.text.byteLength),
    target,
    offset: start.offset,
    line: start.line,
    column: start.column,
  });
}

function parseEnumDeclaration(
  in tokens: Array<Token>,
  inout current: usize,
  nativeCLayout: boolean
): EnumDeclaration throws ParserError {
  let pendingGreater: usize = 0;
  const start = try expect(tokens, inout current, TokenKind.enumKeyword, "an enum declaration");
  const name = try expect(tokens, inout current, TokenKind.identifier, "an enum name");
  let underlyingType = Option<TypeReference>.none;
  if (nativeCLayout) {
    try expectKind(tokens, inout current, TokenKind.colon, "`:` before a C enum representation type");
    const representation = try parseType(tokens, inout current, inout pendingGreater);
    underlyingType = Option.some(representation);
  }
  try expectKind(tokens, inout current, TokenKind.leftBrace, `the body of ${name.text}`);
  let variants = Array<EnumVariant>();
  while (tokens[current].kind != TokenKind.rightBrace && tokens[current].kind != TokenKind.eof) {
    const variant = try expectEnumVariantName(tokens, inout current);
    let payload = Option<TypeReference>.none;
    if (tokens[current].kind == TokenKind.identifier) {
      const parsed = try parseType(tokens, inout current, inout pendingGreater);
      payload = Option.some(parsed);
    }
    variants.push(EnumVariant({
      name: variant.text.copyBytes(0, variant.text.byteLength),
      payload,
      offset: variant.offset,
      line: variant.line,
      column: variant.column,
    }));
    if (!takeIf(tokens, inout current, TokenKind.comma)) break;
  }
  try expectKind(tokens, inout current, TokenKind.rightBrace, "`}` after an enum declaration");
  return EnumDeclaration({
    name: name.text.copyBytes(0, name.text.byteLength),
    nativeCLayout,
    underlyingType,
    variants,
    offset: start.offset,
    line: start.line,
    column: start.column,
  });
}

function programMark(
  in declarations: Array<Declaration>,
  in imports: Array<ImportDeclaration>,
  in reexports: Array<ImportDeclaration>,
  in constants: Array<ModuleConstantDeclaration>,
  in typeAliases: Array<TypeAliasDeclaration>,
  in functions: Array<FunctionDeclaration>,
  in aggregates: Array<AggregateDeclaration>,
  in traits: Array<TraitDeclaration>,
  in enums: Array<EnumDeclaration>
): ProgramMark {
  return ProgramMark({
    declarations: declarations.length,
    imports: imports.length,
    reexports: reexports.length,
    constants: constants.length,
    typeAliases: typeAliases.length,
    functions: functions.length,
    aggregates: aggregates.length,
    traits: traits.length,
    enums: enums.length,
  });
}

// Ends the one-branch chain an `@if(...)` opened around the declaration
// parsed since.
function closeConditionBranch(
  inout conditionals: Array<ModuleConditional>,
  in frame: ModuleBlockFrame,
  in end: ProgramMark
): void {
  let conditional = copy conditionals[frame.conditional];
  conditional.branches.push(ModuleBranch({
    condition: copy frame.condition,
    start: copy frame.start,
    end: copy end,
  }));
  conditionals[frame.conditional] = conditional;
}

function parseModuleCondition(in tokens: Array<Token>, inout current: usize): ExpressionSyntax throws ParserError {
  try expectKind(tokens, inout current, TokenKind.leftParen, "`(` after `if comptime`");
  const conditionStart = current;
  const conditionEnd = try parenthesizedExpressionEnd(tokens, current, "an if condition");
  let nodes = Array<Statement>();
  const condition = try projectExpressionRange(tokens, conditionStart, conditionEnd, inout nodes);
  current = conditionEnd + 1;
  try expectKind(tokens, inout current, TokenKind.leftBrace, "`{` after a module-level `if comptime` condition");
  return condition;
}

export function parseProgram(in tokens: Array<Token>): Program throws ParserError {
  let declarations = Array<Declaration>();
  let imports = Array<ImportDeclaration>();
  let reexports = Array<ImportDeclaration>();
  let constants = Array<ModuleConstantDeclaration>();
  let typeAliases = Array<TypeAliasDeclaration>();
  let functions = Array<FunctionDeclaration>();
  let aggregates = Array<AggregateDeclaration>();
  let traits = Array<TraitDeclaration>();
  let enums = Array<EnumDeclaration>();
  let current: usize = 0;
  let selectiveImportCounter: usize = 0;
  let reexportCounter: usize = 0;
  let conditionals = Array<ModuleConditional>();
  let openBlocks = Array<ModuleBlockFrame>();
  // `@thread(main);` at the top of the file: the default thread of its
  // functions, tests, classes, structs, and traits.
  let fileThread = "";
  let threadAttributes = false;
  // The one-branch chain an `@if(...)` opened, closed after its declaration.
  let pendingCondition = Option<ModuleBlockFrame>.none;
  for (const token of tokens) {
    if (token.kind == TokenKind.at) threadAttributes = true;
  }
  while (tokens[current].kind != TokenKind.eof) {
    const here = programMark(declarations, imports, reexports, constants, typeAliases, functions, aggregates, traits, enums);
    match (in pendingCondition) {
      some(frame) => closeConditionBranch(inout conditionals, frame, here);
      none => {}
    }
    pendingCondition = Option<ModuleBlockFrame>.none;
    const attributes = try parseAttributes(tokens, inout current);
    if (tokens[current].kind == TokenKind.semicolon) {
      try rejectNonThreadAttributes(attributes, "a file; a file can only be marked `@thread(main);`");
      try rejectCondition(attributes, "a file; a file can only be marked `@thread(main);`");
    }
    if (attributes.thread.value.byteLength > 0 && tokens[current].kind == TokenKind.semicolon) {
      if (declarations.length > 0 || openBlocks.length > 0 || fileThread.byteLength > 0) {
        throw fail(attributes.thread.token, "a file attribute such as `@thread(main);` goes once, at the top of the file, before imports and declarations");
      }
      if (attributes.thread.value != "main") throw fail(attributes.thread.token, "a file can only be marked `@thread(main);`");
      current = current + 1;
      fileThread = "main";
      continue;
    }
    const fileDefault = fileThread.byteLength > 0;
    if (
      tokens[current].kind == TokenKind.ifKeyword
      || (tokens[current].kind == TokenKind.rightBrace && openBlocks.length > 0)
    ) {
      try rejectThreadAttribute(attributes.thread, "an `if comptime` block; mark the declarations inside it");
      try rejectNonThreadAttributes(attributes, "an `if comptime` block; mark the declarations inside it");
      try rejectCondition(attributes, "an `if comptime` block; mark the declarations inside it");
    }
    if (tokens[current].kind == TokenKind.ifKeyword) {
      const opening = snapshot(tokens[current]);
      current = current + 1;
      if (tokens[current].kind != TokenKind.comptimeKeyword) {
        throw fail(opening, "module scope holds declarations, not statements: choose declarations with `if comptime (...)`, or move a run-time `if` into a function");
      }
      current = current + 1;
      const condition = try parseModuleCondition(tokens, inout current);
      let parent = Option<usize>.none;
      let parentBranch: usize = 0;
      if (openBlocks.length > 0) {
        const enclosing = openBlocks[openBlocks.length - 1].conditional;
        parent = Option.some(enclosing);
        parentBranch = conditionals[enclosing].branches.length;
      }
      conditionals.push(ModuleConditional({
        branches: Array<ModuleBranch>(),
        parent,
        parentBranch,
      }));
      openBlocks.push(ModuleBlockFrame({
        conditional: conditionals.length - 1,
        condition: Option.some(condition),
        start: programMark(declarations, imports, reexports, constants, typeAliases, functions, aggregates, traits, enums),
        opening,
      }));
      continue;
    }
    if (tokens[current].kind == TokenKind.rightBrace && openBlocks.length > 0) {
      const closing = snapshot(tokens[current]);
      current = current + 1;
      const frame = match (openBlocks.pop()) {
        some(frame) => frame;
        none => throw fail(closing, "unexpected `}`");
      };
      let conditional = copy conditionals[frame.conditional];
      conditional.branches.push(ModuleBranch({
        condition: copy frame.condition,
        start: copy frame.start,
        end: programMark(declarations, imports, reexports, constants, typeAliases, functions, aggregates, traits, enums),
      }));
      conditionals[frame.conditional] = conditional;
      const elseBranch = match (in frame.condition) {
        some(_) => false;
        none => true;
      };
      if (!elseBranch && tokens[current].kind == TokenKind.elseKeyword) {
        const elseToken = snapshot(tokens[current]);
        current = current + 1;
        let next = Option<ExpressionSyntax>.none;
        if (tokens[current].kind == TokenKind.ifKeyword) {
          if (tokens[current + 1].kind != TokenKind.comptimeKeyword) {
            throw fail(tokens[current], "a module-level `if comptime` chain continues with `else if comptime (...)` or `else`");
          }
          current = current + 2;
          const condition = try parseModuleCondition(tokens, inout current);
          next = Option.some(condition);
        } else {
          try expectKind(tokens, inout current, TokenKind.leftBrace, "`{` after `else`");
        }
        openBlocks.push(ModuleBlockFrame({
          conditional: frame.conditional,
          condition: next,
          start: programMark(declarations, imports, reexports, constants, typeAliases, functions, aggregates, traits, enums),
          opening: elseToken,
        }));
      }
      continue;
    }
    match (in attributes.conditionExpression) {
      some(condition) => {
        let parent = Option<usize>.none;
        let parentBranch: usize = 0;
        if (openBlocks.length > 0) {
          const enclosing = openBlocks[openBlocks.length - 1].conditional;
          parent = Option.some(enclosing);
          parentBranch = conditionals[enclosing].branches.length;
        }
        conditionals.push(ModuleConditional({
          branches: Array<ModuleBranch>(),
          parent,
          parentBranch,
          attribute: true,
        }));
        pendingCondition = Option.some(ModuleBlockFrame({
          conditional: conditionals.length - 1,
          condition: Option.some(copy condition),
          start: programMark(declarations, imports, reexports, constants, typeAliases, functions, aggregates, traits, enums),
          opening: copy attributes.condition.token,
        }));
      }
      none => {}
    }
    let exported = false;
    if (tokens[current].kind == TokenKind.exportKeyword) {
      exported = true;
      current = current + 1;
      if (tokens[current].kind == TokenKind.leftBrace) {
        try rejectThreadAttribute(attributes.thread, "a re-export");
        try rejectNonThreadAttributes(attributes, "a re-export");
        const startOffset = tokens[current - 1].offset;
        const startLine = tokens[current - 1].line;
        const startColumn = tokens[current - 1].column;
        const reexport = try parseReexport(
          tokens, inout current, inout reexportCounter, startOffset, startLine, startColumn
        );
        reexports.push(reexport);
        continue;
      }
    }
    let packageVisible = false;
    if (tokens[current].kind == TokenKind.internalKeyword) {
      packageVisible = true;
      current = current + 1;
    }
    if (exported && packageVisible) {
      throw fail(tokens[current], "a declaration cannot be both `export` and `internal`");
    }
    if ((exported || packageVisible) && tokens[current].kind == TokenKind.ifKeyword) {
      throw fail(tokens[current], "mark the declarations inside a module-level `if comptime` block, not the block");
    }
    let nativeCModifier = false;
    if (tokens[current].kind == TokenKind.identifier && tokens[current].text == "c") {
      if (attributes.abi.value.byteLength > 0) {
        throw fail(tokens[current], "write the ABI once: keep `@abi(c)` and remove the `c` modifier");
      }
      nativeCModifier = true;
      current = current + 1;
    }

    let aggregateReadonly = false;
    if (tokens[current].kind == TokenKind.readonlyKeyword) {
      aggregateReadonly = true;
      current = current + 1;
    }

    const optimization = try takeOptimizationMark(tokens, inout current);
    let asynchronous = false;
    if (tokens[current].kind == TokenKind.asyncKeyword) {
      asynchronous = true;
      current = current + 1;
    }

    const kind = tokens[current].kind;
    const functionKind = kind == TokenKind.functionKeyword || kind == TokenKind.asyncKeyword;
    if (attributes.abi.value.byteLength > 0) {
      if (!functionKind && kind != TokenKind.structKeyword && kind != TokenKind.enumKeyword) {
        throw fail(attributes.abi.token, "`@abi(c)` applies to a function, struct, or enum declaration");
      }
      nativeCModifier = true;
    }
    if (attributes.raw.value.byteLength > 0 && !functionKind) {
      throw fail(attributes.raw.token, "`@raw` applies to a function declaration");
    }
    // `@abi(c)` alone gives a function a C entry point; `export` alone decides Z visibility.
    const nativeCExport = nativeCModifier && (exported || attributes.abi.value.byteLength > 0);
    if (
      nativeCModifier
      && kind != TokenKind.functionKeyword
      && kind != TokenKind.asyncKeyword
      && kind != TokenKind.structKeyword
      && kind != TokenKind.enumKeyword
    ) {
      throw fail(tokens[current], "`c` can only modify a function, struct, or enum declaration");
    }
    if (nativeCModifier && packageVisible) throw fail(tokens[current], "a C ABI declaration cannot be internal");
    if (nativeCModifier && !nativeCExport && (kind == TokenKind.functionKeyword || kind == TokenKind.asyncKeyword)) {
      throw fail(tokens[current], "a C ABI function must use `export c function`");
    }
    if (kind == TokenKind.importKeyword) {
      try rejectThreadAttribute(attributes.thread, "an import");
      if (aggregateReadonly) throw fail(tokens[current], "`readonly` can only modify a struct or class declaration");
      if (exported) throw fail(tokens[current], "imports cannot be exported");
      if (packageVisible) throw fail(tokens[current], "imports cannot be internal");
      if (asynchronous) throw fail(tokens[current], "imports cannot be async");
      const importDeclaration = try parseImport(
        tokens,
        inout current,
        inout selectiveImportCounter
      );
      const declaration = Declaration({
        kind: DeclarationKind.importDeclaration,
        name: importDeclaration.header.copyBytes(0, importDeclaration.header.byteLength),
        exported: false,
        packageVisible: false,
        asynchronous: false,
        offset: importDeclaration.offset,
        line: importDeclaration.line,
        column: importDeclaration.column,
      });
      declarations.push(declaration);
      imports.push(importDeclaration);
    } else if (kind == TokenKind.constKeyword) {
      try rejectThreadAttribute(attributes.thread, "a module constant");
      if (nativeCModifier) throw fail(tokens[current], "`c` cannot modify a module constant");
      if (aggregateReadonly) throw fail(tokens[current], "`readonly` cannot modify a module constant");
      if (asynchronous) throw fail(tokens[current], "a module constant cannot be async");
      const start = try expect(tokens, inout current, TokenKind.constKeyword, "a module constant");
      const name = try expect(tokens, inout current, TokenKind.identifier, "a module constant name");
      let typeAnnotation = Option<TypeReference>.none;
      if (takeIf(tokens, inout current, TokenKind.colon)) {
        let pendingGreater: usize = 0;
        const parsedType = try parseType(tokens, inout current, inout pendingGreater);
        typeAnnotation = Option.some(parsedType);
      } else if (exported || packageVisible) {
        if (exported) {
          throw fail(name, `exported module constant ${name.text} requires an explicit type`);
        }
        throw fail(name, `internal module constant ${name.text} requires an explicit type`);
      }
      try expectKind(tokens, inout current, TokenKind.equal, "`=` after a module constant");
      let statementNodes = Array<Statement>();
      const initializer = try scanExpression(
        tokens,
        inout current,
        "a module constant initializer",
        inout statementNodes
      );
      declarations.push(Declaration({
        kind: DeclarationKind.constantDeclaration,
        name: name.text.copyBytes(0, name.text.byteLength),
        exported,
        packageVisible,
        asynchronous: false,
        offset: start.offset,
        line: start.line,
        column: start.column,
      }));
      constants.push(ModuleConstantDeclaration({
        name: name.text.copyBytes(0, name.text.byteLength),
        typeAnnotation,
        initializer,
        offset: start.offset,
        line: start.line,
        column: start.column,
      }));
    } else if (kind == TokenKind.identifier && tokens[current].text == "type") {
      try rejectThreadAttribute(attributes.thread, "a type alias; put it on the function type: `type Refresh = @thread(main) () => void;`");
      if (aggregateReadonly) throw fail(tokens[current], "`readonly` can only modify a struct or class declaration");
      if (asynchronous) throw fail(tokens[current], "a type alias cannot be async");
      const alias = try parseTypeAliasDeclaration(tokens, inout current);
      declarations.push(Declaration({
        kind: DeclarationKind.typeAliasDeclaration,
        name: alias.name.copyBytes(0, alias.name.byteLength),
        exported,
        packageVisible,
        asynchronous: false,
        offset: alias.offset,
        line: alias.line,
        column: alias.column,
      }));
      typeAliases.push(alias);
    } else if (kind == TokenKind.identifier && tokens[current].text == "test") {
      if (exported) throw fail(tokens[current], "tests cannot be exported");
      if (packageVisible) throw fail(tokens[current], "tests cannot be internal");
      if (nativeCModifier) throw fail(tokens[current], "`c` cannot modify a test declaration");
      if (aggregateReadonly) throw fail(tokens[current], "`readonly` cannot modify a test declaration");
      if (asynchronous) throw fail(tokens[current], "async tests are not implemented yet");
      let functionDeclaration = try parseTestDeclaration(tokens, inout current);
      if (attributes.thread.value == "any") throw fail(attributes.thread.token, "a test can only run on the main thread: `@thread(main)`");
      try applyFunctionThread(inout functionDeclaration, attributes.thread, fileDefault);
      declarations.push(Declaration({
        kind: DeclarationKind.functionDeclaration,
        name: functionDeclaration.name.copyBytes(0, functionDeclaration.name.byteLength),
        exported: false,
        packageVisible: false,
        asynchronous: false,
        offset: functionDeclaration.offset,
        line: functionDeclaration.line,
        column: functionDeclaration.column,
      }));
      functions.push(functionDeclaration);
    } else if (kind == TokenKind.functionKeyword) {
      if (aggregateReadonly) throw fail(tokens[current], "`readonly` can only modify a struct or class declaration");
      let functionDeclaration = try parseFunctionDeclaration(
        tokens,
        inout current,
        nativeCExport,
        asynchronous,
        false,
        Visibility.publicVisibility,
        false
      );
      applyOptimizationMark(inout functionDeclaration, optimization);
      try applyFunctionThread(inout functionDeclaration, attributes.thread, fileDefault && !nativeCExport);
      if (attributes.raw.value.byteLength > 0) {
        if (functionDeclaration.rawLanguage.byteLength > 0) {
          throw fail(attributes.raw.token, "write the language once: keep `@raw(...)` and remove `= raw ...`");
        }
        functionDeclaration.rawLanguage = attributes.raw.value.copyBytes(0, attributes.raw.value.byteLength);
      }
      functionDeclaration.nativeCName = copy attributes.abi.cName;
      const declaration = Declaration({
        kind: DeclarationKind.functionDeclaration,
        name: functionDeclaration.name.copyBytes(0, functionDeclaration.name.byteLength),
        exported,
        packageVisible,
        asynchronous,
        offset: functionDeclaration.offset,
        line: functionDeclaration.line,
        column: functionDeclaration.column,
      });
      declarations.push(declaration);
      functions.push(functionDeclaration);
    } else if (kind == TokenKind.structKeyword) {
      if (asynchronous) throw fail(tokens[current], "a struct declaration cannot be async");
      let aggregate = try parseAggregateDeclaration(
        tokens,
        inout current,
        TokenKind.structKeyword,
        DeclarationKind.structDeclaration,
        nativeCModifier,
        aggregateReadonly,
        "a struct declaration"
      );
      aggregate.executorAffinity = try attributedTypeAffinity(aggregate.executorAffinity, attributes.thread, fileDefault && !nativeCModifier);
      aggregate.nativeCName = copy attributes.abi.cName;
      const declaration = Declaration({
        kind: DeclarationKind.structDeclaration,
        name: aggregate.name.copyBytes(0, aggregate.name.byteLength),
        exported,
        packageVisible,
        asynchronous: false,
        offset: aggregate.offset,
        line: aggregate.line,
        column: aggregate.column,
      });
      declarations.push(declaration);
      aggregates.push(aggregate);
    } else if (kind == TokenKind.classKeyword) {
      if (nativeCModifier) throw fail(tokens[current], "`c class` is not supported; use a C-layout struct or an opaque exported handle");
      if (asynchronous) throw fail(tokens[current], "a class declaration cannot be async");
      let aggregate = try parseAggregateDeclaration(
        tokens,
        inout current,
        TokenKind.classKeyword,
        DeclarationKind.classDeclaration,
        false,
        aggregateReadonly,
        "a class declaration"
      );
      aggregate.executorAffinity = try attributedTypeAffinity(aggregate.executorAffinity, attributes.thread, fileDefault);
      const declaration = Declaration({
        kind: DeclarationKind.classDeclaration,
        name: aggregate.name.copyBytes(0, aggregate.name.byteLength),
        exported,
        packageVisible,
        asynchronous: false,
        offset: aggregate.offset,
        line: aggregate.line,
        column: aggregate.column,
      });
      declarations.push(declaration);
      aggregates.push(aggregate);
    } else if (kind == TokenKind.traitKeyword) {
      if (aggregateReadonly) throw fail(tokens[current], "`readonly` can only modify a struct or class declaration");
      if (asynchronous) throw fail(tokens[current], "a trait declaration cannot be async");
      let traitDeclaration = try parseTraitDeclaration(tokens, inout current);
      traitDeclaration.executorAffinity = try attributedTypeAffinity(traitDeclaration.executorAffinity, attributes.thread, fileDefault);
      const declaration = Declaration({
        kind: DeclarationKind.traitDeclaration,
        name: traitDeclaration.name.copyBytes(0, traitDeclaration.name.byteLength),
        exported,
        packageVisible,
        asynchronous: false,
        offset: traitDeclaration.offset,
        line: traitDeclaration.line,
        column: traitDeclaration.column,
      });
      declarations.push(declaration);
      traits.push(traitDeclaration);
    } else if (kind == TokenKind.enumKeyword) {
      if (aggregateReadonly) throw fail(tokens[current], "`readonly` can only modify a struct or class declaration");
      if (asynchronous) throw fail(tokens[current], "an enum declaration cannot be async");
      try rejectThreadAttribute(attributes.thread, "an enum");
      let enumDeclaration = try parseEnumDeclaration(tokens, inout current, nativeCModifier);
      enumDeclaration.nativeCName = copy attributes.abi.cName;
      const declaration = Declaration({
        kind: DeclarationKind.enumDeclaration,
        name: enumDeclaration.name.copyBytes(0, enumDeclaration.name.byteLength),
        exported,
        packageVisible,
        asynchronous: false,
        offset: enumDeclaration.offset,
        line: enumDeclaration.line,
        column: enumDeclaration.column,
      });
      declarations.push(declaration);
      enums.push(enumDeclaration);
    } else {
      if (aggregateReadonly) throw fail(tokens[current], "`readonly` can only modify a struct or class declaration");
      throw fail(tokens[current], "expected an import, export, internal, const, type, function, struct, class, trait, enum, or test declaration");
    }
  }
  const end = programMark(declarations, imports, reexports, constants, typeAliases, functions, aggregates, traits, enums);
  match (in pendingCondition) {
    some(frame) => closeConditionBranch(inout conditionals, frame, end);
    none => {}
  }
  match (openBlocks.pop()) {
    some(frame) => throw fail(frame.opening, "this module-level `if comptime` block is missing its closing `}`");
    none => {}
  }
  return Program({
    declarations, imports, reexports, constants, typeAliases, functions, aggregates, traits, enums, conditionals,
    threadAttributes,
  });
}

// The decimal a label holds, such as a raw expression's source line.
export function decimalLabelValue(in text: String): usize {
  let value: usize = 0;
  let index: usize = 0;
  while (index < text.byteLength) {
    value = value * 10 + usize(text.byteAt(index)) - 48;
    index = index + 1;
  }
  return value;
}

// A raw expression's native source, where it starts, and its language.
export struct RawExpressionSource {
  language: String;
  source: String;
  line: usize;
  column: usize;
}

// The raw expressions in a body; its closures' statements share its arena.
export function appendRawExpressionSources(
  in body: StatementArena,
  inout sources: Array<RawExpressionSource>
): void {
  for (const statement of body.nodes) {
    appendSyntaxRawExpressionSources(statement.expression, inout sources);
    appendSyntaxRawExpressionSources(statement.secondExpression, inout sources);
  }
}

function appendSyntaxRawExpressionSources(
  in syntax: Option<ExpressionSyntax>,
  inout sources: Array<RawExpressionSource>
): void {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        for (const node of tree.nodes) {
          if (node.kind != ExpressionKind.rawExpression) continue;
          sources.push(RawExpressionSource({
            language: copy node.labels[0],
            source: copy node.value,
            line: decimalLabelValue(node.labels[1]),
            column: decimalLabelValue(node.labels[2]),
          }));
        }
      }
      none => {}
    }
    none => {}
  }
}

export function expressionKindName(kind: ExpressionKind): String {
  return match (kind) {
    identifierExpression => "identifier";
    numberExpression => "number";
    stringExpression => "string";
    booleanExpression => "boolean";
    nullExpression => "null";
    templateTextExpression => "templateText";
    templateExpression => "template";
    closureParameterExpression => "closureParameter";
    closureExpression => "closure";
    arrayExpression => "arrayExpression";
    objectExpression => "objectExpression";
    memberExpression => "member";
    callExpression => "call";
    indexExpression => "index";
    unaryExpression => "unary";
    binaryExpression => "binary";
    conditionalExpression => "conditional";
    newExpression => "new";
    variantMarkerExpression => "variantMarker";
    variantExpression => "variant";
    argumentBindingExpression => "argumentBinding";
    argumentReferenceExpression => "argumentReference";
    weakExpression => "weak";
    tryExpression => "try";
    attemptExpression => "attempt";
    awaitExpression => "await";
    spawnExpression => "spawn";
    matchExpression => "match";
    matchArmExpression => "matchArm";
    matchBindingExpression => "matchBinding";
    matchObjectFieldExpression => "matchObjectField";
    ifExpression => "ifExpression";
    unsafeExpression => "unsafeExpression";
    whileExpression => "whileExpression";
    forExpression => "forExpression";
    forBindingExpression => "forBinding";
    valueBlockExpression => "valueBlock";
    executorPlacementExpression => "executorPlacement";
    executorOnExpression => "executorOn";
    executorCaptureExpression => "executorCapture";
    rawExpression => "raw";
    asyncScopeExpression => "asyncScope";
    defaultArgumentExpression => "defaultArgument";
  };
}

export function statementKindName(kind: StatementKind): String {
  return match (kind) {
    variableStatement => "variable";
    destructureStatement => "destructure";
    assignmentStatement => "assignment";
    returnStatement => "return";
    throwStatement => "throw";
    yieldStatement => "yield";
    selectStatement => "select";
    expressionStatement => "expression";
    blockStatement => "block";
    ifStatement => "if";
    whileStatement => "while";
    forStatement => "for";
    forAwaitStatement => "for await";
    forTryAwaitStatement => "try for await";
    matchStatement => "match";
    unsafeStatement => "unsafe";
    asyncScopeStatement => "async scope";
    breakStatement => "break";
    continueStatement => "continue";
  };
}

function expressionTreeText(in tree: ExpressionTree, in arena: StatementArena): String {
  let output = TextBuffer();
  output.append(`root:${tree.root};`);
  for (const node of tree.nodes) {
    output.append(expressionKindName(node.kind));
    if (node.optionalAccess) output.append("?");
    output.append("@");
    output.append(`${node.offset},${node.line},${node.column}`);
    output.append(":");
    output.append(`${node.value.byteLength}`);
    output.append(":");
    output.append(node.value);
    output.append("[");
    let firstChild = true;
    for (const child of node.children) {
      if (!firstChild) output.append(",");
      firstChild = false;
      output.append(`${child}`);
    }
    output.append("]{");
    let firstLabel = true;
    for (const label of node.labels) {
      if (!firstLabel) output.append(",");
      firstLabel = false;
      output.append(`${label.byteLength}:`);
      output.append(label);
    }
    output.append("}");
    let hasStatementBody = node.statements.length > 0;
    if (
      node.kind == ExpressionKind.closureExpression
      && node.labels.length > 2
      && node.labels[2] == "block"
    ) hasStatementBody = true;
    if (
      node.kind == ExpressionKind.executorPlacementExpression
      && node.labels.length > 2
      && node.labels[2] != "call"
    ) hasStatementBody = true;
    if (
      node.kind == ExpressionKind.valueBlockExpression
      || node.kind == ExpressionKind.unsafeExpression
      || node.kind == ExpressionKind.asyncScopeExpression
    ) hasStatementBody = true;
    if (hasStatementBody) {
      output.append("body{");
      for (const statement of node.statements) {
        const rendered = statementText(arena, statement);
        output.append(rendered);
      }
      output.append("}");
    }
    output.append(";");
  }
  return output.finish();
}

function statementText(in arena: StatementArena, index: usize): String {
  return renderStatementText(arena, arena.nodes[index]);
}

function expressionSyntaxText(
  in expression: ExpressionSyntax,
  in arena: StatementArena
): String {
  let output = TextBuffer();
  output.append(`${expression.offset},${expression.line},${expression.column}`);
  output.append(":");
  output.append(expression.tokens);
  output.append("#");
  match (in expression.tree) {
    some(tree) => {
      const renderedTree = expressionTreeText(tree, arena);
      output.append(renderedTree);
    }
    none => output.append("opaque");
  }
  return output.finish();
}

function objectBindingsText(in bindings: Array<ObjectBinding>): String {
  let output = TextBuffer();
  output.append("{");
  let first = true;
  for (const binding of bindings) {
    if (!first) output.append(",");
    first = false;
    output.append(binding.fieldName);
    output.append("@");
    output.append(`${binding.fieldOffset},${binding.fieldLine},${binding.fieldColumn}`);
    output.append(":");
    output.append(binding.bindingName);
    output.append("@");
    output.append(`${binding.bindingOffset},${binding.bindingLine},${binding.bindingColumn}`);
  }
  output.append("}");
  return output.finish();
}

function arrayBindingsText(in bindings: Array<ArrayBinding>): String {
  let output = TextBuffer();
  output.append("[");
  let first = true;
  for (const binding of bindings) {
    if (!first) output.append(",");
    first = false;
    if (binding.kind == ArrayBindingKind.discard) {
      output.append("_@");
      output.append(`${binding.offset},${binding.line},${binding.column}`);
    } else {
      if (binding.kind == ArrayBindingKind.rest) {
        output.append("...@");
        output.append(`${binding.offset},${binding.line},${binding.column}`);
      }
      output.append(binding.bindingName);
      output.append("@");
      output.append(
        `${binding.bindingOffset},${binding.bindingLine},${binding.bindingColumn}`
      );
    }
  }
  output.append("]");
  return output.finish();
}

function renderStatementText(in arena: StatementArena, in statement: Statement): String {
  let output = TextBuffer();
  if (statement.kind == StatementKind.variableStatement) output.append("variable@");
  else if (statement.kind == StatementKind.destructureStatement) output.append("destructure@");
  else if (statement.kind == StatementKind.assignmentStatement) output.append("assignment@");
  else if (statement.kind == StatementKind.returnStatement) output.append("return@");
  else if (statement.kind == StatementKind.throwStatement) output.append("throw@");
  else if (statement.kind == StatementKind.yieldStatement) output.append("yield@");
  else if (statement.kind == StatementKind.selectStatement) output.append("select@");
  else if (statement.kind == StatementKind.expressionStatement) output.append("expression@");
  else if (statement.kind == StatementKind.ifStatement) output.append("if@");
  else if (statement.kind == StatementKind.whileStatement) output.append("while@");
  else if (statement.kind == StatementKind.forAwaitStatement) output.append("for-await@");
  else if (statement.kind == StatementKind.forTryAwaitStatement) output.append("try-for-await@");
  else if (statement.kind == StatementKind.forStatement) output.append("for@");
  else if (statement.kind == StatementKind.matchStatement) output.append("match@");
  else if (statement.kind == StatementKind.unsafeStatement) output.append("unsafe@");
  else if (statement.kind == StatementKind.asyncScopeStatement) output.append("asyncScope@");
  else if (statement.kind == StatementKind.breakStatement) output.append("break@");
  else if (statement.kind == StatementKind.continueStatement) output.append("continue@");
  else output.append("block@");
  output.append(`${statement.offset},${statement.line},${statement.column}`);
  output.append("(");
  if (statement.kind == StatementKind.variableStatement) {
    if (statement.mutableBinding) output.append("let:");
    else output.append("const:");
    output.append(statement.name);
    output.append("@");
    output.append(`${statement.nameOffset},${statement.nameLine},${statement.nameColumn}`);
    match (in statement.typeAnnotation) {
      some(typeAnnotation) => {
        output.append(":");
        output.append(typeAnnotation.name);
        output.append("@");
        output.append(`${typeAnnotation.offset},${typeAnnotation.line},${typeAnnotation.column}`);
      }
      none => {}
    }
  } else if (statement.kind == StatementKind.destructureStatement) {
    if (statement.mutableBinding) output.append("let:");
    else output.append("const:");
    const pattern = statement.arrayBindings.length > 0
      ? arrayBindingsText(statement.arrayBindings)
      : objectBindingsText(statement.objectBindings);
    output.append(pattern);
    match (in statement.typeAnnotation) {
      some(typeAnnotation) => {
        output.append(":");
        output.append(typeAnnotation.name);
        output.append("@");
        output.append(`${typeAnnotation.offset},${typeAnnotation.line},${typeAnnotation.column}`);
      }
      none => {}
    }
  }
  if (statement.kind == StatementKind.asyncScopeStatement && !statement.name.isEmpty) {
    output.append("name=");
    output.append(statement.name);
    output.append("@");
    output.append(`${statement.nameOffset},${statement.nameLine},${statement.nameColumn},`);
  }
  if (statement.kind == StatementKind.assignmentStatement) {
    match (in statement.expression) {
      some(expression) => {
        output.append("target=");
        const rendered = expressionSyntaxText(expression, arena);
        output.append(rendered);
      }
      none => {}
    }
    match (in statement.secondExpression) {
      some(expression) => {
        output.append("value=");
        const rendered = expressionSyntaxText(expression, arena);
        output.append(rendered);
      }
      none => {}
    }
  } else if (
    statement.kind == StatementKind.forStatement
    || statement.kind == StatementKind.forAwaitStatement
    || statement.kind == StatementKind.forTryAwaitStatement
  ) {
    output.append("const:");
    if (statement.name.byteLength > 0) {
      output.append(statement.name);
      output.append("@");
      output.append(`${statement.nameOffset},${statement.nameLine},${statement.nameColumn}`);
    } else {
      const pattern = objectBindingsText(statement.objectBindings);
      output.append(pattern);
    }
    if (statement.mutableBinding) output.append("inout:");
    match (in statement.expression) {
      some(expression) => {
        output.append("iterable=");
        const rendered = expressionSyntaxText(expression, arena);
        output.append(rendered);
      }
      none => {}
    }
  } else {
    match (in statement.expression) {
      some(expression) => {
        output.append("=");
        const rendered = expressionSyntaxText(expression, arena);
        output.append(rendered);
      }
      none => {}
    }
  }
  if (statement.kind == StatementKind.ifStatement) {
    if (statement.children.length > 0) {
      output.append("then=");
      const branch = statementText(arena, statement.children[0]);
      output.append(branch);
    }
    if (statement.children.length > 1) {
      output.append("else=");
      const branch = statementText(arena, statement.children[1]);
      output.append(branch);
    }
  } else if (
    statement.kind == StatementKind.whileStatement
    || statement.kind == StatementKind.forStatement
    || statement.kind == StatementKind.forAwaitStatement
    || statement.kind == StatementKind.forTryAwaitStatement
    || statement.kind == StatementKind.unsafeStatement
    || statement.kind == StatementKind.asyncScopeStatement
  ) {
    if (statement.children.length > 0) {
      output.append("body=");
      const body = statementText(arena, statement.children[0]);
      output.append(body);
    }
  } else {
    for (const child of statement.children) {
      const childText = statementText(arena, child);
      output.append(childText);
    }
  }
  output.append(")");
  return output.finish();
}

export function functionBodyText(in declaration: FunctionDeclaration): String {
  let output = TextBuffer();
  output.append("{");
  for (const root of declaration.body.roots) {
    const rendered = statementText(declaration.body, root);
    output.append(rendered);
  }
  output.append("}");
  return output.finish();
}

export function functionSignatureText(in declaration: FunctionDeclaration): String {
  let output = TextBuffer();
  if (declaration.asynchronous) output.append("async ");
  output.append("function ");
  output.append(declaration.name);
  if (declaration.typeParameters.length > 0) {
    output.append("<");
    let firstTypeParameter = true;
    for (const typeParameter of declaration.typeParameters) {
      if (!firstTypeParameter) output.append(", ");
      firstTypeParameter = false;
      output.append(typeParameter.name);
      if (typeParameter.constraints.length > 0) {
        output.append(": ");
        let firstConstraint = true;
        for (const constraint of typeParameter.constraints) {
          if (!firstConstraint) output.append(" & ");
          firstConstraint = false;
          output.append(constraint.name);
        }
      }
    }
    output.append(">");
  }
  output.append("(");
  let firstParameter = true;
  if (declaration.receiverMode == ReceiverMode.inputOutput) {
    output.append("inout this");
    firstParameter = false;
  } else if (declaration.receiverMode == ReceiverMode.move) {
    output.append("move this");
    firstParameter = false;
  }
  for (const parameter of declaration.parameters) {
    if (!firstParameter) output.append(", ");
    firstParameter = false;
    output.append(parameterModeName(parameter.mode));
    output.append(parameter.name);
    output.append(": ");
    output.append(parameter.type.name);
  }
  output.append("): ");
  output.append(declaration.returnType.name);
  match (in declaration.errorType) {
    some(error) => {
      output.append(" throws ");
      output.append(error.name);
    }
    none => {}
  }
  if (!declaration.executorAffinity.isEmpty) {
    output.append(" on ");
    output.append(declaration.executorAffinity);
  }
  if (!declaration.threadContract.isEmpty) {
    output.append(" on ");
    output.append(declaration.threadContract);
  }
  return output.finish();
}

function visibilityName(visibility: Visibility): String {
  return match (visibility) {
    publicVisibility => "public ";
    internalVisibility => "internal ";
    privateVisibility => "private ";
  };
}

export function aggregateShapeText(in declaration: AggregateDeclaration): String {
  let output = TextBuffer();
  if (declaration.kind == DeclarationKind.structDeclaration) output.append("struct ");
  else output.append("class ");
  output.append(declaration.name);
  if (declaration.typeParameters.length > 0) {
    output.append("<");
    let firstTypeParameter = true;
    for (const typeParameter of declaration.typeParameters) {
      if (!firstTypeParameter) output.append(", ");
      firstTypeParameter = false;
      output.append(typeParameter.name);
      if (typeParameter.constraints.length > 0) {
        output.append(": ");
        let firstConstraint = true;
        for (const constraint of typeParameter.constraints) {
          if (!firstConstraint) output.append(" & ");
          firstConstraint = false;
          output.append(constraint.name);
        }
      }
    }
    output.append(">");
  }
  match (in declaration.nativeBase) {
    some(base) => { output.append(" extends "); output.append(base.name); }
    none => {}
  }
  if (!declaration.executorAffinity.isEmpty) {
    output.append(" on ");
    output.append(declaration.executorAffinity);
  }
  if (declaration.implementedTraits.length > 0) {
    output.append(" implements ");
    let firstImplemented = true;
    for (const implemented of declaration.implementedTraits) {
      if (!firstImplemented) output.append(", ");
      firstImplemented = false;
      output.append(implemented.name);
    }
  }
  output.append(" {");
  for (const field of declaration.fields) {
    output.append(" ");
    output.append(visibilityName(field.visibility));
    if (field.readonlyField) output.append("readonly ");
    output.append(field.name);
    output.append(": ");
    output.append(field.type.name);
    if (!field.executorAffinity.isEmpty) {
      output.append(" on ");
      output.append(field.executorAffinity);
    }
    output.append(";");
  }
  match (in declaration.constructorDeclaration) {
    some(initializer) => {
      output.append(" ");
      output.append(visibilityName(initializer.visibility));
      output.append("constructor(");
      let firstParameter = true;
      for (const parameter of initializer.parameters) {
        if (!firstParameter) output.append(", ");
        firstParameter = false;
        output.append(parameterModeName(parameter.mode));
        output.append(parameter.name);
        output.append(": ");
        output.append(parameter.type.name);
      }
      output.append(")");
      match (in initializer.errorType) {
        some(error) => {
          output.append(" throws ");
          output.append(error.name);
        }
        none => {}
      }
      output.append(";");
    }
    none => {}
  }
  for (const method of declaration.methods) {
    output.append(" ");
    output.append(visibilityName(method.visibility));
    if (method.overrideMethod) output.append("override ");
    if (method.staticMethod) output.append("static ");
    const signature = functionSignatureText(method);
    output.append(signature);
    if (method.overrideMethod && !method.objectiveCSelector.isEmpty) {
      output.append(" as \"");
      output.append(method.objectiveCSelector);
      output.append("\"");
    }
    output.append(";");
  }
  match (in declaration.deinitializer) {
    some(deinitializer) => {
      output.append(" deinit@");
      const offset = `${deinitializer.offset}`;
      output.append(offset);
      if (deinitializer.threadContract.byteLength > 0) {
        output.append(" on ");
        output.append(deinitializer.threadContract);
      }
      output.append(";");
    }
    none => {}
  }
  output.append(" }");
  return output.finish();
}

export function traitShapeText(in declaration: TraitDeclaration): String {
  let output = TextBuffer();
  output.append("trait ");
  output.append(declaration.name);
  if (declaration.typeParameters.length > 0) {
    output.append("<");
    let firstTypeParameter = true;
    for (const typeParameter of declaration.typeParameters) {
      if (!firstTypeParameter) output.append(", ");
      firstTypeParameter = false;
      output.append(typeParameter.name);
      if (typeParameter.constraints.length > 0) {
        output.append(": ");
        let firstConstraint = true;
        for (const constraint of typeParameter.constraints) {
          if (!firstConstraint) output.append(" & ");
          firstConstraint = false;
          output.append(constraint.name);
        }
      }
    }
    output.append(">");
  }
  output.append(" {");
  for (const method of declaration.methods) {
    output.append(" ");
    const signature = functionSignatureText(method);
    output.append(signature);
    output.append(";");
  }
  output.append(" }");
  return output.finish();
}

export function enumShapeText(in declaration: EnumDeclaration): String {
  let output = TextBuffer();
  output.append("enum ");
  output.append(declaration.name);
  output.append(" {");
  for (const variant of declaration.variants) {
    output.append(" ");
    output.append(variant.name);
    match (in variant.payload) {
      some(payload) => {
        output.append(" ");
        output.append(payload.name);
      }
      none => {}
    }
    output.append(";");
  }
  output.append(" }");
  return output.finish();
}

export function declarationKindName(kind: DeclarationKind): String {
  return match (kind) {
    importDeclaration => "import";
    constantDeclaration => "const";
    functionDeclaration => "function";
    structDeclaration => "struct";
    classDeclaration => "class";
    traitDeclaration => "trait";
    typeAliasDeclaration => "type";
    enumDeclaration => "enum";
  };
}

export function typeAliasShapeText(in declaration: TypeAliasDeclaration): String {
  return `type ${declaration.name} = ${declaration.target.name}`;
}

export function importShapeText(in declaration: ImportDeclaration): String {
  let output = TextBuffer();
  output.append("import ");
  if (declaration.selective) {
    output.append("{");
    let first = true;
    for (const binding of declaration.bindings) {
      if (!first) output.append(", ");
      first = false;
      output.append(binding.importedName);
      output.append(`@${binding.offset},${binding.line},${binding.column}`);
      if (binding.localName != binding.importedName) {
        output.append(" as ");
        output.append(binding.localName);
      }
    }
    output.append("}");
  } else output.append(declaration.moduleName);
  output.append(" from \"");
  output.append(declaration.header);
  output.append("\";");
  return output.finish();
}
