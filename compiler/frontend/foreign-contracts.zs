import {
  RawForeignCxxMember,
  RawForeignModuleDeclarations,
  RawForeignObjCAvailability,
  RawForeignObjCMethod,
  RawForeignObjCParameter,
  RawForeignObjCProperty,
  RawForeignObjCPropertyAvailability,
  RawForeignOverload,
  RawForeignParameter,
  RawForeignType,
} from "./foreign-declaration-protocol.zs";
import {
  Token,
  TokenKind,
  keywordKind,
  tokenize,
} from "./lexer.zs";
import {
  ModuleComCall,
  ModuleComHandler,
  ModuleLeftOutMethod,
  ModuleComOutput,
  ModuleFunctionSignature,
  ModuleTypeParameterConstraint,
  ModuleObjCSelectorCallbackSignature,
  comRelease,
  comShare,
} from "./semantic-model.zs";
import {
  isNullableTypeName,
  nativeFunctionSignature,
  nativeFunctionTypeName,
  nativeObjCObjectTypeName,
  nullableTargetType,
  stringEndsWith,
  stringStartsWith,
  typeIdFunction,
} from "./semantic-type-shapes.zs";
import { Map, Set } from "std/collections";
import { TextBuffer } from "std/text";

// Native .zd slice: inferred scalar/record, value-resource, opaque-handle,
// integer-status, and first retained C-callback functions.
//
// The model is intentionally separate from raw producer declarations. A
// contract must match Clang evidence before it can produce these normalized
// callable shapes.

export struct RawForeignContractParameter {
  name: String;
  capability: String;
  nullable: boolean;
  nullOnly: boolean;
  fixedValue: String;
  release: String;
  line: usize;
  column: usize;
  // A string argument that chooses this declaration of the function.
  literal: String = "";
  // A handle type for a `void *` parameter (`in instance: Button`).
  handleType: String = "";
  // `owned` or `borrowed`: who releases an object that C hands back here.
  ownership: String = "";
}

// `project input: Slice<u8> { data bytes; length count; }`: a pointer and its
// length are one Z argument.
export struct RawForeignBufferProjection {
  name: String;
  mutable: boolean;
  data: String;
  length: String;
  line: usize;
  column: usize;
}

export struct RawForeignFunctionContract {
  name: String;
  parameters: Array<RawForeignContractParameter>;
  callbacks: Array<RawForeignCallbackContract>;
  buffers: Array<RawForeignBufferProjection> = Array<RawForeignBufferProjection>();
  asyncCallback: String = "";
  asyncBindings: Array<String> = Array<String>();
  asyncReturnBinding: String = "";
  asyncThrowBinding: String = "";
  returnKind: String;
  // The narrower handle type the result is (`: GtkButton`), or "" for `_`.
  returnTypeName: String = "";
  returnNullable: boolean;
  successValues: Array<String>;
  resultOwnership: String;
  resultBorrowedFrom: String;
  invalidates: Array<String>;
  resultRelease: String;
  // `@thread(main)` above the function: it runs only on main.
  executorAffinity: String = "";
  line: usize;
  column: usize;
}

export struct RawForeignCallbackContract {
  target: String = "";
  selectorSignature: Option<ModuleFunctionSignature> = Option<ModuleFunctionSignature>.none;
  // A C callback's `type (...) => R;` line and its parameter names: it
  // refines a header signature's handle nullability, or states the signature
  // a header erases (`void (*)(void)`).
  typeLine: Option<ModuleFunctionSignature> = Option<ModuleFunctionSignature>.none;
  typeLineNames: Array<String> = Array<String>();
  parameter: String;
  context: String;
  release: String;
  thread: String;
  cardinality: String;
  line: usize;
  column: usize;
}

export struct RawForeignTypeContract {
  name: String;
  executorAffinity: String;
  movable: boolean;
  release: String;
  // `copy;`, `deinit;` (with or without a release function), and the
  // type's `thread { ... }` facts, as Stage 0's ForeignValueContract.
  copyable: boolean = false;
  deinitDeclared: boolean = false;
  threadTransfer: boolean = false;
  threadShare: boolean = false;
  threadDeinit: boolean = false;
  discriminantMember: String;
  variants: Array<RawForeignUnionVariant>;
  fallback: String;
  fieldProjections: Array<RawForeignFieldProjection>;
  line: usize;
  column: usize;
  // A reference-counted handle (`share g_object_ref;`): the function that
  // takes another reference, and the one that takes a new object nobody owns
  // yet (`claim g_object_ref_sink;`). Empty for every other type.
  share: String = "";
  claim: String = "";
  // `extends GtkWidget`: the handle type this one is a kind of, and the
  // `when` test that asks an object whether it is one. Empty when not written.
  parent: String = "";
  test: Array<RawForeignTypeTestTerm> = Array<RawForeignTypeTestTerm>();
  // `size cbSize;`: the field that holds the struct's own size. `zero;`: a
  // field that a program leaves out is zero.
  sizeField: String = "";
  zero: boolean = false;
}

// One term of `when f(this, g()) == LIMIT;`, before its operands: `==` has
// two, a call has `operands`, and `this` and a constant have none.
export struct RawForeignTypeTestTerm {
  kind: String;
  name: String;
  operands: usize;
  line: usize;
  column: usize;
}

export struct RawForeignFieldProjection {
  name: String;
  typeName: String;
  lifetime: String;
}

export struct RawForeignUnionVariant {
  name: String;
  member: String;
  values: Array<String>;
}

// The declaration a contract check was at when it failed, in the `.zd`. Line 0
// means the failure isn't about one declaration.
export struct ContractPlace {
  line: usize = 0;
  column: usize = 0;
}

export struct RawForeignContractSet {
  moduleSpecifier: String;
  lifetimes: Array<String>;
  types: Array<RawForeignTypeContract>;
  functions: Array<RawForeignFunctionContract>;
}

export struct NativeForeignParameterContract {
  name: String;
  capability: String;
  abiMode: String;
  typeName: String;
  nullOnly: boolean;
  fixedValue: String;
  // The string argument a call must pass to choose this declaration.
  literal: String = "";
  // What a call casts this argument to: the C++ integer type of
  // exactCxxInteger, or the C type of an object (bridgedArgumentType).
  cxxType: String = "";
  // For a byte buffer's pointer and length: the C type each is passed as, and
  // for the length, the pointer's position.
  bufferType: String = "";
  bufferIndex: usize = 0;
  // For a pointer to one of C's `long` types: that type (distinctPointeeType).
  pointeeType: String = "";
  // An output that starts at the length of the buffer at `bufferIndex`.
  startsAtLength: boolean = false;
  // UTF-16 text: C gets a converted copy of Z's (isWideText).
  wideText: boolean = false;
}

export struct NativeForeignFunctionContract {
  name: String;
  nativeName: String;
  returnType: String;
  errorType: Option<String>;
  successValues: Array<String>;
  parameters: Array<NativeForeignParameterContract>;
  callbacks: Array<NativeForeignCallbackContract>;
  borrowedFromParameter: Option<usize>;
  invalidatesParameters: Array<usize>;
  invalidatesLifetimes: Array<String>;
  // A C variadic function: arguments past `parameters` follow C default promotion.
  variadic: boolean = false;
  // One member of a C++ overload set sharing `name`; calls select by arguments.
  overloaded: boolean = false;
  nativeSignature: String = "";
  // How Z takes its own reference to a result of a shared handle type it was
  // not given one with: "share" for `borrowed;`, "claim" for `unclaimed;`. For
  // a C type that is an object: the cast that ARC takes it with.
  resultAcquire: String = "";
  comCall: ModuleComCall = ModuleComCall({});
  // "thread.main" when the header or `.zd` contract says it runs only on main.
  executorAffinity: String = "";
  // The systems the header says it exists on.
  availability: Array<NativeForeignObjCAvailabilityContract> = Array<NativeForeignObjCAvailabilityContract>();
}

export struct NativeForeignCallbackContract {
  parameterIndex: usize;
  contextIndex: usize;
  releaseIndex: Option<usize>;
  functionType: String;
  lifetime: String;
  thread: String;
  cardinality: String;
  // The C signature the generated adapter takes: the return spelling, then
  // `;kind:spelling` per native parameter, where kind is `c` (the context),
  // `v` (a value), `p` (a nullable handle), or `n` (a non-null handle).
  adapter: String = "";
  // A release callback's C signature when it takes more than the context,
  // as GClosureNotify does: `void;c:spelling` then `;x:spelling` per
  // parameter the release ignores. Empty for `void (*)(void *)`.
  releaseAdapter: String = "";
}

export struct NativeForeignTypeContract {
  kind: String;
  name: String;
  nativeName: String;
  canonicalNativeName: String = "";
  underlyingType: String;
  flags: boolean = false;
  layout: String;
  resourceRelease: String;
  fields: Array<NativeForeignFieldContract>;
  viewOnly: boolean;
  discriminantMember: String;
  variants: Array<NativeForeignUnionVariant>;
  fallback: String;
  executorAffinity: String = "";
  // A C++ value type (`kind == "value"`): C++ copy/move/destruction facts and
  // its callable members. Its values live inline; C++ runs its lifecycle.
  lifecycleCopy: boolean = false;
  lifecycleMove: boolean = false;
  threadTransfer: boolean = false;
  threadShare: boolean = false;
  threadDeinit: boolean = false;
  members: Array<NativeForeignCxxMemberContract> = Array<NativeForeignCxxMemberContract>();
  // What the release takes after the handle, as C text: `, 0`.
  releaseArguments: String = "";
  // A shared handle (`share`, optionally `claim`): a copy and a borrowed
  // result take a reference with resourceShare; an unclaimed result is taken
  // with resourceClaim.
  resourceShare: String = "";
  resourceClaim: String = "";
  // A handle that points to plain `char`, in whatever spelling: C text.
  text: boolean = false;
  // `extends`: the handle type this one is a kind of, and the C expression
  // over `z_value` that asks an object whether it is one, or "" when nothing can.
  parent: String = "";
  test: String = "";
  // A C struct that a program may fill in part: the field that Z sets to the
  // struct's size, and whether every other field may be left out, as zero.
  sizeField: String = "";
  zero: boolean = false;
  // A COM interface's methods, and those Z cannot call.
  methods: Array<NativeForeignFunctionContract> = Array<NativeForeignFunctionContract>();
  leftOutMethods: Array<ModuleLeftOutMethod> = Array<ModuleLeftOutMethod>();
  // The kind (ModuleComHandler) that a line for a handler's Invoke gives each
  // argument that C can leave out, and "" for the others.
  handlerArguments: Array<String> = Array<String>();
}

// One representable constructor, static method, or method overload.
export struct NativeForeignCxxMemberContract {
  role: String;
  name: String;
  nativeName: String;
  returnType: String;
  parameters: Array<NativeForeignParameterContract>;
  receiverAccess: String;
  executorAffinity: String;
  // Another member shares this role and name; calls select by arguments.
  overloaded: boolean = false;
}

export struct NativeForeignUnionVariant {
  name: String;
  member: String;
  payloadType: String;
  values: Array<String>;
}

export struct NativeForeignFieldContract {
  name: String;
  typeName: String;
  lifetime: String;
}

export struct NativeForeignConstantContract {
  name: String;
  nativeName: String;
  typeName: String;
  // The header or a library stores it: it isn't a macro or an enum's name.
  stored: boolean = false;
}

export struct NativeForeignObjCAvailabilityContract {
  platform: Option<String>;
  introduced: Option<String>;
  deprecated: boolean;
  deprecatedVersion: Option<String>;
  obsoleted: Option<String>;
  unavailable: boolean;
  message: Option<String>;
}

export struct NativeForeignObjCParameterContract {
  name: String;
  capability: String;
  typeName: String;
  nativeType: String;
  protocols: Array<String>;
  consumed: boolean;
  // What the contract says of a block: the threads that call it, "caller" or
  // "any", or "" where it says nothing; and whether it is called only once.
  blockThread: String = "";
  blockOnce: boolean = false;
}

export struct NativeForeignObjCMethodContract {
  selectorCallbacks: Array<ModuleObjCSelectorCallbackSignature> = Array<ModuleObjCSelectorCallbackSignature>();
  name: String;
  selector: String;
  instance: boolean;
  returnsInstanceType: boolean;
  designatedInitializer: boolean;
  requiresSuper: boolean;
  direct: boolean;
  consumesSelf: boolean;
  variadic: boolean;
  // With an `errorType`, the method takes an `NSError **` after `parameters`.
  returnType: String;
  errorType: String = "";
  nativeReturnType: String;
  nativeResultType: String;
  required: boolean;
  executorAffinity: String;
  parameters: Array<NativeForeignObjCParameterContract>;
  availability: Array<NativeForeignObjCAvailabilityContract>;
  asyncCallbackParameter: Option<usize>;
  asyncResultParameter: Option<usize>;
  asyncErrorParameter: Option<usize>;
  representable: boolean;
}

// `CFStringRef`, a header's other name for the class `NSString`, or for any
// object when the class is `id`.
export struct NativeForeignObjCAliasContract {
  name: String;
  className: String;
}

export struct NativeForeignObjCInterfaceContract {
  name: String;
  nativeName: String;
  superName: String;
  subclassingRestricted: boolean;
  // Only another framework's headers declare it.
  undeclared: boolean;
  // Whether a header has `CGColorGetTypeID` for the C type `CGColorRef`.
  hasTypeId: boolean;
  availability: Array<NativeForeignObjCAvailabilityContract>;
  executorAffinity: String;
  // Several threads may use one object at once.
  threadShare: boolean;
  methods: Array<NativeForeignObjCMethodContract>;
  properties: Array<NativeForeignObjCPropertyContract>;
}

export struct NativeForeignObjCPropertyContract {
  name: String;
  getter: String;
  setter: String;
  instance: boolean;
  readonlyProperty: boolean;
  ownership: String;
  typeName: String;
  nativeType: String;
  protocols: Array<String>;
  executorAffinity: String;
  availability: Array<NativeForeignObjCAvailabilityContract>;
  representable: boolean;
}

export struct NativeForeignObjCProtocolContract {
  name: String;
  nativeName: String;
  inherited: Array<String>;
  executorAffinity: String;
  methods: Array<NativeForeignObjCMethodContract>;
}

export readonly class NativeForeignContractSet {
  moduleSpecifier: String;
  // The framework that provides this header, linked when the header is imported.
  framework: String;
  // A C++ header: the program is compiled as C++, as in Stage 0.
  cPlusPlus: boolean;
  types: Array<NativeForeignTypeContract>;
  constants: Array<NativeForeignConstantContract>;
  functions: Array<NativeForeignFunctionContract>;
  // Functions a program can't call, each with the whole message that says why.
  leftOutFunctions: Array<ModuleLeftOutMethod>;
  objectiveCInterfaces: Array<NativeForeignObjCInterfaceContract>;
  objectiveCAliases: Array<NativeForeignObjCAliasContract>;
  objectiveCProtocols: Array<NativeForeignObjCProtocolContract>;
}

struct ForeignContractCursor {
  path: String;
  tokens: Array<Token>;
  index: usize;
}

function contractError(
  in cursor: ForeignContractCursor,
  in message: String
): String {
  return `${cursor.path}:${cursor.tokens[cursor.index].line}:${cursor.tokens[cursor.index].column}: error[Z0801]: ${message}`;
}

function contractErrorAt(
  in cursor: ForeignContractCursor,
  line: usize,
  column: usize,
  in message: String
): String {
  return `${cursor.path}:${line}:${column}: error[Z0801]: ${message}`;
}

function atText(in cursor: ForeignContractCursor, in text: String): boolean {
  return cursor.tokens[cursor.index].text == text;
}

function expectText(
  inout cursor: ForeignContractCursor,
  in text: String
): void throws String {
  if (!atText(cursor, text)) {
    throw contractError(
      cursor,
      `expected "${text}" in Z declaration file, found "${cursor.tokens[cursor.index].text}"`
    );
  }
  cursor.index = cursor.index + 1;
}

// The next word of a block that is not at its `}`. A file that ends there is
// an error.
function takeFact(inout cursor: ForeignContractCursor): String throws String {
  if (cursor.tokens[cursor.index].kind == TokenKind.eof) {
    throw contractError(cursor, "expected \"}\" before the end of the Z declaration file");
  }
  const fact = copy cursor.tokens[cursor.index].text;
  cursor.index = cursor.index + 1;
  return fact;
}

function expectIdentifier(
  inout cursor: ForeignContractCursor,
  in description: String
): String throws String {
  if (cursor.tokens[cursor.index].kind != TokenKind.identifier) {
    throw contractError(cursor, `expected ${description} in Z declaration file`);
  }
  const value = cursor.tokens[cursor.index].text.copyBytes(
    0,
    cursor.tokens[cursor.index].text.byteLength
  );
  cursor.index = cursor.index + 1;
  return value;
}

// A native name is a C, C++, or Objective-C identifier, so it may be spelled
// like a Z keyword (`scope`, `select`). It never becomes a Z binding.
function expectNativeName(
  inout cursor: ForeignContractCursor,
  in description: String
): String throws String {
  const kind = cursor.tokens[cursor.index].kind;
  const keyword = match (keywordKind(cursor.tokens[cursor.index].text)) {
    some(keywordTokenKind) => keywordTokenKind == kind;
    none => false;
  };
  if (kind != TokenKind.identifier && !keyword) {
    throw contractError(cursor, `expected ${description} in Z declaration file`);
  }
  const value = cursor.tokens[cursor.index].text.copyBytes(
    0,
    cursor.tokens[cursor.index].text.byteLength
  );
  cursor.index = cursor.index + 1;
  return value;
}

function parseQualifiedName(
  inout cursor: ForeignContractCursor
): String throws String {
  let name = try expectNativeName(
    inout cursor,
    "a native declaration name"
  );
  while (atText(cursor, ".")) {
    cursor.index = cursor.index + 1;
    const member = try expectNativeName(
      inout cursor,
      "a native declaration name after `.`"
    );
    name = `${name}.${member}`;
  }
  return name;
}

// The `.zd` contract's affinity, else the header's (Clang `swift_attr("@UIActor")`
// facts arrive as "main").
function foreignAffinity(in declared: String, in header: Option<String>): String {
  if (declared.byteLength > 0) return copy declared;
  return match (in header) {
    some(affinity) => affinity == "main" || affinity == "thread.main" ? "thread.main" : "";
    none => "";
  };
}

// `@thread(main)` above `export type` or `export function`, or in front of a
// selector callback's function type: the native code runs only on main.
function parseThreadAttribute(inout cursor: ForeignContractCursor): String throws String {
  if (!atText(cursor, "@")) return "";
  cursor.index = cursor.index + 1;
  try expectText(inout cursor, "thread");
  try expectText(inout cursor, "(");
  if (!atText(cursor, "main")) throw contractError(cursor, "a native declaration can only be marked `@thread(main)`");
  cursor.index = cursor.index + 1;
  try expectText(inout cursor, ")");
  return "thread.main";
}

function parseInferredType(
  inout cursor: ForeignContractCursor
): boolean throws String {
  const placeholder = try expectIdentifier(
    inout cursor,
    "`_` as the header-derived type"
  );
  if (placeholder != "_") {
    throw contractError(
      cursor,
      "the first native Z declaration slice requires `_` for a header-derived type"
    );
  }
  if (!atText(cursor, "|")) return false;
  cursor.index = cursor.index + 1;
  try expectText(inout cursor, "null");
  return true;
}

function parseReturnType(
  inout cursor: ForeignContractCursor,
  inout returnKind: String,
  inout returnTypeName: String
): boolean throws String {
  if (!atText(cursor, "view")) {
    if (atText(cursor, "_")) return try parseInferredType(inout cursor);
    returnTypeName = try expectNativeName(
      inout cursor,
      "`_` as the header-derived type, or the name of a type that extends it"
    );
    if (!atText(cursor, "|")) return false;
    cursor.index = cursor.index + 1;
    try expectText(inout cursor, "null");
    return true;
  }
  cursor.index = cursor.index + 1;
  const target = try expectIdentifier(
    inout cursor,
    "`cstring` after `view`"
  );
  if (target != "cstring") {
    throw contractError(
      cursor,
      "foreign borrowed text results currently require `view cstring`"
    );
  }
  returnKind = "view-cstring";
  if (!atText(cursor, "|")) return false;
  cursor.index = cursor.index + 1;
  try expectText(inout cursor, "null");
  return true;
}

function parseParameter(
  inout cursor: ForeignContractCursor
): RawForeignContractParameter throws String {
  let capability = "value";
  // `in: _` declares a native parameter named `in`; a mode is followed by the name.
  const mode = cursor.tokens[cursor.index].text.copyBytes(
    0,
    cursor.tokens[cursor.index].text.byteLength
  );
  if (
    (mode == "in" || mode == "inout" || mode == "out" || mode == "move")
    && cursor.index + 1 < cursor.tokens.length
    && cursor.tokens[cursor.index + 1].text != ":"
  ) {
    capability = move mode;
    cursor.index = cursor.index + 1;
  }
  const line = cursor.tokens[cursor.index].line;
  const column = cursor.tokens[cursor.index].column;
  const name = try expectNativeName(inout cursor, "a native parameter name");
  try expectText(inout cursor, ":");
  let nullOnly = false;
  let nullable = false;
  let literal = "";
  let handleType = "";
  if (atText(cursor, "null")) {
    nullOnly = true;
    nullable = true;
    cursor.index = cursor.index + 1;
  } else if (cursor.tokens[cursor.index].kind == TokenKind.string) {
    literal = cursor.tokens[cursor.index].text.copyBytes(
      0,
      cursor.tokens[cursor.index].text.byteLength
    );
    cursor.index = cursor.index + 1;
  } else if (capability == "in" && !atText(cursor, "_")) {
    handleType = try expectIdentifier(inout cursor, "`_` or a handle type name");
    if (atText(cursor, "|")) {
      cursor.index = cursor.index + 1;
      try expectText(inout cursor, "null");
      nullable = true;
    }
  } else {
    nullable = try parseInferredType(inout cursor);
  }
  let fixedValue = "";
  let release = "";
  let ownership = "";
  if (atText(cursor, "{")) {
    cursor.index = cursor.index + 1;
    while (!atText(cursor, "}")) {
      const fact = try takeFact(inout cursor);
      if (fact == "fixed") {
        if (fixedValue.byteLength > 0) {
          throw contractError(
            cursor,
            `foreign parameter "${name}" cannot declare fixed more than once`
          );
        }
        fixedValue = try parseStatusValue(inout cursor);
        try expectText(inout cursor, ";");
        continue;
      }
      if (fact == "owned" || fact == "borrowed") {
        if (ownership.byteLength > 0) {
          throw contractError(cursor, `foreign parameter "${name}" is already ${ownership}`);
        }
        if (capability != "out") {
          throw contractError(cursor, `only an output is owned or borrowed; write out ${name}`);
        }
        ownership = copy fact;
        try expectText(inout cursor, ";");
        continue;
      }
      if (fact != "deinit") {
        throw contractError(
          cursor,
          `native parameter fact must be "fixed", "deinit", "owned", or "borrowed", found "${fact}"`
        );
      }
      if (release.byteLength > 0) {
        throw contractError(
          cursor,
          `foreign parameter "${name}" cannot declare deinit more than once`
        );
      }
      release = try parseQualifiedName(inout cursor);
      try expectText(inout cursor, ";");
    }
    try expectText(inout cursor, "}");
  }
  if (nullOnly && capability != "value") {
    throw contractErrorAt(
      cursor,
      line,
      column,
      `null-only foreign parameter "${name}" cannot declare a capability`
    );
  }
  if (literal.byteLength > 0 && capability != "value") {
    throw contractErrorAt(
      cursor,
      line,
      column,
      `string-literal parameter "${name}" cannot declare in, inout, out, or move`
    );
  }
  if (
    (literal.byteLength > 0 || handleType.byteLength > 0)
    && (fixedValue.byteLength > 0 || release.byteLength > 0)
  ) {
    throw contractErrorAt(
      cursor,
      line,
      column,
      `foreign parameter "${name}" cannot declare fixed or deinit with a string literal or handle type`
    );
  }
  if (nullOnly && release.byteLength > 0) {
    throw contractErrorAt(
      cursor,
      line,
      column,
      `null-only foreign parameter "${name}" cannot declare deinit`
    );
  }
  if (fixedValue.byteLength > 0) {
    if (capability != "value" || nullOnly || nullable) {
      throw contractErrorAt(
        cursor,
        line,
        column,
        `fixed foreign parameter "${name}" cannot declare a capability or nullable type`
      );
    }
    if (release.byteLength > 0) {
      throw contractErrorAt(
        cursor,
        line,
        column,
        `fixed foreign parameter "${name}" cannot declare deinit`
      );
    }
  }
  return RawForeignContractParameter({
    name,
    capability,
    nullable,
    nullOnly,
    fixedValue,
    release,
    ownership,
    line,
    column,
    literal,
    handleType,
  });
}

function parseStatusValue(
  inout cursor: ForeignContractCursor
): String throws String {
  let negative = false;
  if (atText(cursor, "-")) {
    negative = true;
    cursor.index = cursor.index + 1;
  }
  if (
    !negative
    && cursor.tokens[cursor.index].kind == TokenKind.identifier
  ) {
    return try parseQualifiedName(inout cursor);
  }
  if (cursor.tokens[cursor.index].kind != TokenKind.number) {
    throw contractError(
      cursor,
      "expected an integer or header constant"
    );
  }
  const token = cursor.tokens[cursor.index].text.copyBytes(
    0,
    cursor.tokens[cursor.index].text.byteLength
  );
  let index: usize = 0;
  while (index < token.byteLength) {
    const byte = token.byteAt(index);
    if (byte < 48 || byte > 57) {
      throw contractError(
        cursor,
        "expected a decimal integer"
      );
    }
    index = index + 1;
  }
  cursor.index = cursor.index + 1;
  if (negative) return `-${token}`;
  return token;
}

function isDecimalStatusValue(in value: String): boolean {
  let index: usize = 0;
  if (value.byteLength > 0 && value.byteAt(0) == 45) index = 1;
  if (index >= value.byteLength) return false;
  while (index < value.byteLength) {
    const byte = value.byteAt(index);
    if (byte < 48 || byte > 57) return false;
    index = index + 1;
  }
  return true;
}

function findRawConstant(
  in declarations: RawForeignModuleDeclarations,
  in name: String
): usize throws String {
  let index: usize = 0;
  while (index < declarations.constants.length) {
    if (declarations.constants[index].name == name) return index;
    index = index + 1;
  }
  throw `Z declaration names unknown foreign constant "${name}"`;
}

function parseSelectorCallbackSignature(
  inout cursor: ForeignContractCursor
): ModuleFunctionSignature throws String {
  const affinity = try parseThreadAttribute(inout cursor);
  try expectText(inout cursor, "(");
  let names = Array<String>();
  let modes = Array<String>();
  let types = Array<String>();
  while (!atText(cursor, ")")) {
    let mode = "value";
    if (atText(cursor, "in")) { cursor.index = cursor.index + 1; mode = "in"; }
    else if (atText(cursor, "inout") || atText(cursor, "out") || atText(cursor, "move")) {
      throw contractError(cursor, "selector callback parameters support value or in capabilities only");
    }
    const name = try expectNativeName(inout cursor, "a selector callback parameter name");
    for (const existing of names) {
      if (existing == name) throw contractError(cursor, `duplicate selector callback parameter "${name}"`);
    }
    names.push(name);
    try expectText(inout cursor, ":");
    const typeName = try expectIdentifier(inout cursor, "an explicit selector callback type");
    if (typeName == "_") throw contractError(cursor, "a selector callback type must be explicit because SEL erases its signature");
    modes.push(mode);
    types.push(typeName);
    if (!atText(cursor, ",")) break;
    cursor.index = cursor.index + 1;
  }
  try expectText(inout cursor, ")");
  try expectText(inout cursor, "=>");
  const returnType = try expectIdentifier(inout cursor, "an explicit selector callback return type");
  if (affinity != "thread.main") {
    throw contractError(cursor, `a selector callback runs on main: write \`type @thread(main) (...) => ${returnType};\``);
  }
  return ModuleFunctionSignature({
    asynchronous: false, executorAffinity: affinity, threadContract: "",
    typeParameters: Array<String>(), typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
    parameterModes: modes, parameterTypes: types,
    viewParameter: Option<usize>.none, invalidatesParameters: Array<usize>(), invalidatesLifetimes: Array<String>(),
    returnType, errorType: "",
  });
}

// A C callback's `type (in widget: _, data: _ | null) => void;`: each type
// is `_`, `_ | null`, or a type name, optionally `| null`.
function parseCCallbackTypeLine(
  inout cursor: ForeignContractCursor,
  inout names: Array<String>
): ModuleFunctionSignature throws String {
  try expectText(inout cursor, "(");
  let modes = Array<String>();
  let types = Array<String>();
  while (!atText(cursor, ")")) {
    let mode = "value";
    if (atText(cursor, "in")) { cursor.index = cursor.index + 1; mode = "in"; }
    else if (atText(cursor, "inout") || atText(cursor, "out") || atText(cursor, "move")) {
      throw contractError(cursor, "C callback parameters take value or in capabilities only");
    }
    const name = try expectNativeName(inout cursor, "a callback parameter name");
    for (const existing of names) {
      if (existing == name) throw contractError(cursor, `duplicate callback parameter "${name}"`);
    }
    names.push(name);
    try expectText(inout cursor, ":");
    let typeName = try expectIdentifier(inout cursor, "a callback parameter type");
    if (atText(cursor, "|")) {
      cursor.index = cursor.index + 1;
      try expectText(inout cursor, "null");
      typeName = `${typeName} | null`;
    }
    modes.push(mode);
    types.push(typeName);
    if (!atText(cursor, ",")) break;
    cursor.index = cursor.index + 1;
  }
  try expectText(inout cursor, ")");
  try expectText(inout cursor, "=>");
  const returnType = try expectIdentifier(inout cursor, "a callback return type");
  return ModuleFunctionSignature({
    asynchronous: false, executorAffinity: "", threadContract: "",
    typeParameters: Array<String>(), typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
    parameterModes: modes, parameterTypes: types,
    viewParameter: Option<usize>.none, invalidatesParameters: Array<usize>(), invalidatesLifetimes: Array<String>(),
    returnType, errorType: "",
  });
}

// `[inout] name: Slice<u8> { data pointer; length count; }`, after `project`.
function parseBufferProjection(
  inout cursor: ForeignContractCursor,
  in functionName: String,
  in earlier: Array<RawForeignBufferProjection>
): RawForeignBufferProjection throws String {
  const line = cursor.tokens[cursor.index].line;
  const column = cursor.tokens[cursor.index].column;
  if (atText(cursor, "in")) {
    throw contractError(cursor, "a Slice is already borrowed; omit `in`");
  }
  const mutable = atText(cursor, "inout");
  if (mutable) cursor.index = cursor.index + 1;
  const name = try expectIdentifier(inout cursor, "the name callers see for the byte buffer");
  for (const buffer of earlier) {
    if (buffer.name == name) {
      throw contractError(cursor, `foreign function "${functionName}" cannot declare byte buffer "${name}" more than once`);
    }
  }
  try expectText(inout cursor, ":");
  try expectText(inout cursor, "Slice");
  try expectText(inout cursor, "<");
  if (!atText(cursor, "u8")) {
    throw contractError(cursor, "a native byte buffer is a `Slice<u8>`; other element types are not supported");
  }
  cursor.index = cursor.index + 1;
  try expectText(inout cursor, ">");
  try expectText(inout cursor, "{");
  let data = "";
  let length = "";
  while (!atText(cursor, "}")) {
    const fact = try takeFact(inout cursor);
    if (fact == "data") {
      if (data.byteLength > 0) throw contractError(cursor, `byte buffer "${name}" cannot declare data more than once`);
      data = try expectNativeName(inout cursor, "a native pointer parameter name after data");
    } else if (fact == "length") {
      if (length.byteLength > 0) throw contractError(cursor, `byte buffer "${name}" cannot declare length more than once`);
      length = try expectNativeName(inout cursor, "a native length parameter name after length");
    } else {
      throw contractError(cursor, `expected "data" or "length" in byte buffer "${name}", found "${fact}"`);
    }
    try expectText(inout cursor, ";");
  }
  try expectText(inout cursor, "}");
  if (data.byteLength == 0 || length.byteLength == 0) {
    throw contractErrorAt(cursor, line, column,
      `byte buffer "${name}" requires both \`data <parameter>;\` and \`length <parameter>;\``);
  }
  return RawForeignBufferProjection({ name, mutable, data, length, line, column });
}

function checkBufferProjections(
  in cursor: ForeignContractCursor,
  in functionName: String,
  in parameters: Array<RawForeignContractParameter>,
  in buffers: Array<RawForeignBufferProjection>
): void throws String {
  let used = Set<String>();
  for (const buffer of buffers) {
    let dataFound = false;
    let lengthFound = false;
    for (const parameter of parameters) {
      const isData = parameter.name == buffer.data;
      const isLength = parameter.name == buffer.length;
      if (!isData && !isLength) {
        if (parameter.name == buffer.name) {
          throw contractErrorAt(cursor, buffer.line, buffer.column,
            `byte buffer "${buffer.name}" on "${functionName}" has the name of another parameter`);
        }
        continue;
      }
      if ((isData && isLength) || used.has(parameter.name)) {
        throw contractErrorAt(cursor, buffer.line, buffer.column,
          `parameter "${parameter.name}" of "${functionName}" can be only one part of one byte buffer`);
      }
      used.add(copy parameter.name);
      let capability = "value";
      if (isData) {
        dataFound = true;
        capability = buffer.mutable ? "inout" : "in";
      } else {
        lengthFound = true;
        // C reads the room and writes another number back. Only a buffer that
        // C fills has one.
        if (buffer.mutable && parameter.capability == "out") capability = "out";
      }
      if (
        parameter.capability != capability
        || parameter.nullable
        || parameter.nullOnly
        || parameter.fixedValue.byteLength > 0
        || parameter.release.byteLength > 0
        || parameter.literal.byteLength > 0
        || parameter.handleType.byteLength > 0
      ) {
        const written = capability == "value" ? `${parameter.name}: _` : `${capability} ${parameter.name}: _`;
        throw contractErrorAt(cursor, parameter.line, parameter.column,
          `byte buffer "${buffer.name}" requires its parameter to be written \`${written}\``);
      }
    }
    if (!dataFound || !lengthFound) {
      const missing = dataFound ? copy buffer.length : copy buffer.data;
      throw contractErrorAt(cursor, buffer.line, buffer.column,
        `byte buffer "${buffer.name}" names unknown parameter "${missing}" of "${functionName}"`);
    }
  }
}

const missingSuccess: String = "a native status contract requires at least one success value";

function parseFunction(
  inout cursor: ForeignContractCursor,
  in lifetimes: Array<String>,
  in executorAffinity: String
): RawForeignFunctionContract throws String {
  try expectText(inout cursor, "export");
  try expectText(inout cursor, "function");
  const line = cursor.tokens[cursor.index].line;
  const column = cursor.tokens[cursor.index].column;
  const name = try parseQualifiedName(inout cursor);
  try expectText(inout cursor, "(");
  let parameters = Array<RawForeignContractParameter>();
  if (!atText(cursor, ")")) {
    while (true) {
      const parameter = try parseParameter(inout cursor);
      parameters.push(parameter);
      if (!atText(cursor, ",")) break;
      cursor.index = cursor.index + 1;
    }
  }
  try expectText(inout cursor, ")");
  try expectText(inout cursor, ":");
  let returnKind = "inferred";
  let returnTypeName = "";
  let returnNullable = false;
  let successValues = Array<String>();
  let resultOwnership = "";
  let resultBorrowedFrom = "";
  let invalidates = Array<String>();
  let resultRelease = "";
  let callbacks = Array<RawForeignCallbackContract>();
  let buffers = Array<RawForeignBufferProjection>();
  let asyncCallback = "";
  let asyncBindings = Array<String>();
  let asyncReturnBinding = "";
  let asyncThrowBinding = "";
  if (atText(cursor, "void")) {
    returnKind = "status";
    cursor.index = cursor.index + 1;
    try expectText(inout cursor, "throws");
    const errorNullable = try parseInferredType(inout cursor);
    if (errorNullable) {
      throw contractError(cursor, "a native status error cannot be nullable");
    }
    // Without a block, COM's rule says which codes fail (isComLine).
    const listsSuccess = !atText(cursor, ";");
    if (listsSuccess) try expectText(inout cursor, "{");
    while (listsSuccess && !atText(cursor, "}")) {
      if (atText(cursor, "invalidates")) {
        cursor.index = cursor.index + 1;
        const owner = try parseQualifiedName(inout cursor);
        for (const existing of invalidates) {
          if (existing == owner) {
            throw contractError(cursor, `foreign function "${name}" cannot invalidate parameter "${owner}" more than once`);
          }
        }
        invalidates.push(owner);
        try expectText(inout cursor, ";");
        continue;
      }
      if (atText(cursor, "project")) {
        cursor.index = cursor.index + 1;
        const buffer = try parseBufferProjection(inout cursor, name, buffers);
        buffers.push(buffer);
        continue;
      }
      if (!atText(cursor, "success")) {
        throw contractError(
          cursor,
          "a native status contract takes only success, project, and invalidates facts"
        );
      }
      cursor.index = cursor.index + 1;
      const successValue = try parseStatusValue(inout cursor);
      for (const earlier of successValues) {
        if (earlier == successValue) {
          throw contractError(cursor, `foreign function "${name}" cannot declare success status ${successValue} more than once`);
        }
      }
      successValues.push(successValue);
      try expectText(inout cursor, ";");
    }
    cursor.index = cursor.index + 1;
    if (listsSuccess && successValues.length == 0) {
      throw contractErrorAt(cursor, line, column, missingSuccess);
    }
  } else {
    returnNullable = try parseReturnType(inout cursor, inout returnKind, inout returnTypeName);
    if (atText(cursor, "{")) {
      cursor.index = cursor.index + 1;
      while (!atText(cursor, "}")) {
        const fact = try takeFact(inout cursor);
        if (fact == "async") {
          if (asyncCallback.byteLength > 0) {
            throw contractError(
              cursor,
              `foreign function "${name}" cannot declare more than one async callback`
            );
          }
          asyncCallback = try expectNativeName(
            inout cursor,
            "a terminal callback parameter name after async"
          );
          if (atText(cursor, ";")) {
            cursor.index = cursor.index + 1;
            continue;
          }
          try expectText(inout cursor, "(");
          if (!atText(cursor, ")")) {
            asyncBindings.push(try expectIdentifier(
              inout cursor,
              "an async callback value binding"
            ));
            while (atText(cursor, ",")) {
              cursor.index = cursor.index + 1;
              const binding = try expectIdentifier(
                inout cursor,
                "an async callback value binding"
              );
              for (const existing of asyncBindings) {
                if (existing == binding) {
                  throw contractError(
                    cursor,
                    `async callback binding "${binding}" cannot be declared more than once`
                  );
                }
              }
              asyncBindings.push(binding);
            }
          }
          try expectText(inout cursor, ")");
          try expectText(inout cursor, "{");
          while (!atText(cursor, "}")) {
            const projection = try takeFact(inout cursor);
            if (projection == "return") {
              if (asyncReturnBinding.byteLength > 0) {
                throw contractError(
                  cursor,
                  "an async callback projection cannot declare more than one return binding"
                );
              }
              asyncReturnBinding = try expectIdentifier(
                inout cursor,
                "an async callback binding after return"
              );
            } else if (projection == "throw") {
              if (asyncThrowBinding.byteLength > 0) {
                throw contractError(
                  cursor,
                  "an async callback projection cannot declare more than one throw binding"
                );
              }
              asyncThrowBinding = try expectIdentifier(
                inout cursor,
                "an async callback binding after throw"
              );
            } else {
              throw contractError(
                cursor,
                `expected "return" or "throw" in async callback projection, found "${projection}"`
              );
            }
            try expectText(inout cursor, ";");
          }
          try expectText(inout cursor, "}");
          if (asyncThrowBinding.byteLength == 0) {
            throw contractError(
              cursor,
              "an expanded async callback projection requires throw <binding>; use async <callback>; for an infallible callback"
            );
          }
          continue;
        }
        if (fact == "callback") {
          const callbackLine = cursor.tokens[cursor.index].line;
          const callbackColumn = cursor.tokens[cursor.index].column;
          const callbackParameter = try parseQualifiedName(inout cursor);
          for (const existing of callbacks) {
            if (existing.parameter == callbackParameter) {
              throw contractError(
                cursor,
                `foreign function "${name}" cannot declare callback "${callbackParameter}" more than once`
              );
            }
          }
          try expectText(inout cursor, "{");
          let context = "";
          let release = "";
          let thread = "";
          let cardinality = "";
          let target = "";
          let selectorSignature = Option<ModuleFunctionSignature>.none;
          let typeLine = Option<ModuleFunctionSignature>.none;
          let typeLineNames = Array<String>();
          let methodContract = false;
          let methodByte: usize = 0;
          while (methodByte < name.byteLength) {
            if (name.byteAt(methodByte) == 46) methodContract = true;
            methodByte = methodByte + 1;
          }
          while (!atText(cursor, "}")) {
            const callbackFact = try takeFact(inout cursor);
            if (callbackFact == "target") {
              if (target.byteLength > 0) throw contractError(cursor, `callback "${callbackParameter}" cannot declare target more than once`);
              target = try expectNativeName(inout cursor, "a native object parameter name after target");
            } else if (callbackFact == "type") {
              match (in selectorSignature) {
                some(_) => throw contractError(cursor, `callback "${callbackParameter}" cannot declare more than one native type`);
                none => {}
              }
              match (in typeLine) {
                some(_) => throw contractError(cursor, `callback "${callbackParameter}" cannot declare more than one native type`);
                none => {}
              }
              if (methodContract) {
                selectorSignature = Option.some(try parseSelectorCallbackSignature(inout cursor));
              } else {
                typeLine = Option.some(try parseCCallbackTypeLine(inout cursor, inout typeLineNames));
              }
            } else if (callbackFact == "context") {
              if (context.byteLength > 0) {
                throw contractError(cursor, `callback "${callbackParameter}" cannot declare context more than once`);
              }
              context = try parseQualifiedName(inout cursor);
            } else if (callbackFact == "deinit") {
              if (release.byteLength > 0) {
                throw contractError(cursor, `callback "${callbackParameter}" cannot declare deinit more than once`);
              }
              release = try parseQualifiedName(inout cursor);
            } else if (callbackFact == "thread") {
              if (thread.byteLength > 0) {
                throw contractError(cursor, `callback "${callbackParameter}" cannot declare thread more than once`);
              }
              thread = try parseQualifiedName(inout cursor);
              if (thread != "caller" && thread != "any") {
                throw contractError(cursor, `callback threading must be "caller" or "any", found "${thread}"`);
              }
            } else if (callbackFact == "invoked") {
              if (cardinality.byteLength > 0) {
                throw contractError(cursor, `callback "${callbackParameter}" cannot declare invocation cardinality more than once`);
              }
              cardinality = try parseQualifiedName(inout cursor);
              if (cardinality != "once" && cardinality != "repeatedly") {
                throw contractError(cursor, `callback invocation cardinality must be "once" or "repeatedly", found "${cardinality}"`);
              }
            } else {
              throw contractError(
                cursor,
                `the first native callback tier supports target, type, context, deinit, thread, and invoked facts, found "${callbackFact}"`
              );
            }
            try expectText(inout cursor, ";");
          }
          try expectText(inout cursor, "}");
          if (cardinality.byteLength == 0) {
            throw contractError(cursor, `callback "${callbackParameter}" requires explicit invocation cardinality`);
          }
          callbacks.push(RawForeignCallbackContract({
            target, selectorSignature, typeLine, typeLineNames,
            parameter: callbackParameter,
            context,
            release,
            thread,
            cardinality,
            line: callbackLine,
            column: callbackColumn,
          }));
          continue;
        }
        if (fact == "deinit") {
          if (resultRelease.byteLength > 0) {
            throw contractError(
              cursor,
              `foreign function "${name}" cannot declare deinit more than once`
            );
          }
          resultRelease = try parseQualifiedName(inout cursor);
          try expectText(inout cursor, ";");
          continue;
        }
        if (fact == "invalidates") {
          const owner = try parseQualifiedName(inout cursor);
          for (const existing of invalidates) {
            if (existing == owner) {
              throw contractError(cursor, `foreign function "${name}" cannot invalidate parameter "${owner}" more than once`);
            }
          }
          invalidates.push(owner);
          try expectText(inout cursor, ";");
          continue;
        }
        if (fact == "project") {
          const buffer = try parseBufferProjection(inout cursor, name, buffers);
          buffers.push(buffer);
          continue;
        }
        if (fact != "owned" && fact != "borrowed" && fact != "unclaimed") {
          throw contractError(
            cursor,
            `native result fact must be "owned", "borrowed", "unclaimed", "project", "invalidates", or "deinit", found "${fact}"`
          );
        }
        if (resultOwnership.byteLength > 0) {
          throw contractError(
            cursor,
            `foreign function "${name}" cannot declare more than one result ownership fact`
          );
        }
        resultOwnership = move fact;
        if (resultOwnership == "borrowed" && atText(cursor, "from")) {
          cursor.index = cursor.index + 1;
          resultBorrowedFrom = try parseQualifiedName(inout cursor);
        }
        try expectText(inout cursor, ";");
      }
      try expectText(inout cursor, "}");
      // A method's callback is an Objective-C block, which carries its own
      // captured state: only a C function's callback needs a context.
      let method = false;
      let nameByte: usize = 0;
      while (nameByte < name.byteLength) {
        if (name.byteAt(nameByte) == 46) method = true;
        nameByte = nameByte + 1;
      }
      for (const callback of callbacks) {
        if (
          !method
          && callback.context.byteLength == 0
          && callback.parameter != asyncCallback
          && callback.target.byteLength == 0
        ) {
          throw contractErrorAt(
            cursor,
            callback.line,
            callback.column,
            `C callback "${callback.parameter}" requires a named native context parameter`
          );
        }
      }
      if (asyncCallback.byteLength > 0) {
        let declared = false;
        for (const callback of callbacks) {
          if (callback.parameter == asyncCallback) declared = true;
        }
        if (!declared) {
          throw contractErrorAt(
            cursor,
            line,
            column,
            `async callback "${asyncCallback}" must name a declared Objective-C block callback`
          );
        }
        if (asyncReturnBinding.byteLength > 0) {
          let found = false;
          for (const binding of asyncBindings) {
            if (binding == asyncReturnBinding) found = true;
          }
          if (!found) {
            throw contractErrorAt(
              cursor,
              line,
              column,
              `return names unknown async callback binding "${asyncReturnBinding}"`
            );
          }
        }
        if (asyncThrowBinding.byteLength > 0) {
          let found = false;
          for (const binding of asyncBindings) {
            if (binding == asyncThrowBinding) found = true;
          }
          if (!found) {
            throw contractErrorAt(
              cursor,
              line,
              column,
              `throw names unknown async callback binding "${asyncThrowBinding}"`
            );
          }
        }
      }
      if (
        resultOwnership.byteLength == 0
        && resultRelease.byteLength == 0
        && invalidates.length == 0
        && callbacks.length == 0
        && buffers.length == 0
      ) {
        throw contractErrorAt(
          cursor,
          line,
          column,
          "a native resource result block requires `owned;`, `borrowed;`, `unclaimed;`, or `deinit <release>;`"
        );
      }
      if (
        resultOwnership.byteLength > 0
        && resultRelease.byteLength > 0
      ) {
        throw contractErrorAt(
          cursor,
          line,
          column,
          `foreign function "${name}" cannot combine value-resource ownership with pointer deinit ownership`
        );
      }
    } else {
      try expectText(inout cursor, ";");
    }
  }
  if (resultBorrowedFrom.byteLength > 0) {
    let ownerIndex = parameters.length;
    let parameterIndex: usize = 0;
    while (parameterIndex < parameters.length) {
      if (parameters[parameterIndex].name == resultBorrowedFrom) {
        ownerIndex = parameterIndex;
        break;
      }
      parameterIndex = parameterIndex + 1;
    }
    if (ownerIndex == parameters.length) {
      throw contractErrorAt(
        cursor,
        line,
        column,
        `borrowed result from "${name}" names unknown owner parameter "${resultBorrowedFrom}"`
      );
    }
    if (parameters[ownerIndex].capability != "in") {
      throw contractErrorAt(
        cursor,
        parameters[ownerIndex].line,
        parameters[ownerIndex].column,
        `borrowed result owner "${resultBorrowedFrom}" must be an immutable in parameter`
      );
    }
    if (parameters[ownerIndex].nullable) {
      throw contractErrorAt(
        cursor,
        parameters[ownerIndex].line,
        parameters[ownerIndex].column,
        `borrowed result owner "${resultBorrowedFrom}" must be non-null`
      );
    }
  }
  for (const invalidatedOwner of invalidates) {
    let ownerIndex = parameters.length;
    let parameterIndex: usize = 0;
    while (parameterIndex < parameters.length) {
      if (parameters[parameterIndex].name == invalidatedOwner) {
        ownerIndex = parameterIndex;
        break;
      }
      parameterIndex = parameterIndex + 1;
    }
    if (ownerIndex == parameters.length) {
      let knownLifetime = false;
      for (const lifetime of lifetimes) {
        if (lifetime == invalidatedOwner) {
          knownLifetime = true;
          break;
        }
      }
      if (!knownLifetime) {
        throw contractErrorAt(
          cursor,
          line,
          column,
          `invalidation on "${name}" names unknown owner parameter or foreign lifetime "${invalidatedOwner}"`
        );
      }
      continue;
    }
    if (parameters[ownerIndex].capability != "in") {
      throw contractErrorAt(
        cursor,
        parameters[ownerIndex].line,
        parameters[ownerIndex].column,
        `invalidated owner "${invalidatedOwner}" must be an immutable in parameter`
      );
    }
    if (parameters[ownerIndex].nullable) {
      throw contractErrorAt(
        cursor,
        parameters[ownerIndex].line,
        parameters[ownerIndex].column,
        `invalidated owner "${invalidatedOwner}" must be non-null`
      );
    }
  }
  try checkBufferProjections(cursor, name, parameters, buffers);
  return RawForeignFunctionContract({
    name,
    parameters,
    callbacks,
    buffers,
    asyncCallback,
    asyncBindings,
    asyncReturnBinding,
    asyncThrowBinding,
    returnKind,
    returnTypeName,
    returnNullable,
    successValues,
    resultOwnership,
    resultBorrowedFrom,
    invalidates,
    resultRelease,
    executorAffinity: copy executorAffinity,
    line,
    column,
  });
}

function foreignUnionVariantNameExists(
  in variants: Array<RawForeignUnionVariant>,
  in name: String
): boolean {
  for (const variant of variants) {
    if (variant.name == name) return true;
  }
  return false;
}

function foreignUnionValueExists(
  in variants: Array<RawForeignUnionVariant>,
  in value: String
): boolean {
  for (const variant of variants) {
    for (const known of variant.values) {
      if (known == value) return true;
    }
  }
  return false;
}

function foreignStringArrayContains(
  in values: Array<String>,
  in value: String
): boolean {
  for (const known of values) {
    if (known == value) return true;
  }
  return false;
}

function parseUnionDiscriminant(
  inout cursor: ForeignContractCursor,
  in typeName: String,
  inout discriminantMember: String,
  inout variants: Array<RawForeignUnionVariant>,
  inout fallback: String
): void throws String {
  try expectText(inout cursor, "discriminant");
  discriminantMember = try expectNativeName(
    inout cursor,
    "a native union discriminator member"
  );
  try expectText(inout cursor, "{");
  while (!atText(cursor, "}")) {
    if (atText(cursor, "fallback")) {
      cursor.index = cursor.index + 1;
      if (fallback.byteLength > 0) {
        throw contractError(
          cursor,
          `foreign discriminated union "${typeName}" cannot declare more than one fallback`
        );
      }
      fallback = try expectIdentifier(
        inout cursor,
        "a Z-visible fallback variant name"
      );
      if (foreignUnionVariantNameExists(variants, fallback)) {
        throw contractError(
          cursor,
          `duplicate discriminated-union variant "${fallback}"`
        );
      }
      try expectText(inout cursor, ";");
      continue;
    }
    try expectText(inout cursor, "variant");
    const name = try expectIdentifier(
      inout cursor,
      "a Z-visible discriminated-union variant name"
    );
    if (
      name == fallback
      || foreignUnionVariantNameExists(variants, name)
    ) {
      throw contractError(
        cursor,
        `duplicate discriminated-union variant "${name}"`
      );
    }
    try expectText(inout cursor, "{");
    let member = "";
    let values = Array<String>();
    while (!atText(cursor, "}")) {
      if (atText(cursor, "member")) {
        cursor.index = cursor.index + 1;
        if (member.byteLength > 0) {
          throw contractError(
            cursor,
            `discriminated-union variant "${name}" cannot declare more than one native member`
          );
        }
        member = try expectNativeName(
          inout cursor,
          "a native union member after `member`"
        );
        try expectText(inout cursor, ";");
        continue;
      }
      if (atText(cursor, "when")) {
        cursor.index = cursor.index + 1;
        const value = try expectNativeName(
          inout cursor,
          "a header constant after `when`"
        );
        if (
          foreignUnionValueExists(variants, value)
          || foreignStringArrayContains(values, value)
        ) {
          throw contractError(
            cursor,
            `native discriminator value "${value}" is already assigned to another variant`
          );
        }
        values.push(value);
        try expectText(inout cursor, ";");
        continue;
      }
      throw contractError(
        cursor,
        `expected "member" or "when" in discriminated-union variant "${name}"`
      );
    }
    try expectText(inout cursor, "}");
    if (values.length == 0) {
      throw contractError(
        cursor,
        `discriminated-union variant "${name}" requires at least one when fact`
      );
    }
    variants.push(RawForeignUnionVariant({ name, member, values }));
  }
  try expectText(inout cursor, "}");
  if (variants.length == 0 || fallback.byteLength == 0) {
    throw contractError(
      cursor,
      `foreign discriminated union "${typeName}" requires variants and one fallback`
    );
  }
}

// `export type GtkButton extends GtkWidget { when is_button(this); }`, from
// `extends` on. The parent says who owns the object, so the block has only the
// test, and a type with no way to ask ends in `;`.
function parseChildType(
  inout cursor: ForeignContractCursor,
  in name: String,
  line: usize,
  column: usize
): RawForeignTypeContract throws String {
  cursor.index = cursor.index + 1;
  const parent = try parseQualifiedName(inout cursor);
  let test = Array<RawForeignTypeTestTerm>();
  if (atText(cursor, ";")) cursor.index = cursor.index + 1;
  else {
    try expectText(inout cursor, "{");
    while (!atText(cursor, "}")) {
      if (!atText(cursor, "when")) {
        throw contractError(
          cursor,
          `foreign type "${name}" takes its ownership from "${parent}", so its block has only \`when\`; found "${cursor.tokens[cursor.index].text}"`
        );
      }
      if (test.length > 0) {
        throw contractError(cursor, `foreign type "${name}" cannot declare when more than once`);
      }
      cursor.index = cursor.index + 1;
      try parseTypeTest(inout cursor, inout test);
      try expectText(inout cursor, ";");
    }
    cursor.index = cursor.index + 1;
  }
  return RawForeignTypeContract({
    name: copy name,
    executorAffinity: "",
    movable: false,
    release: "",
    discriminantMember: "",
    variants: Array<RawForeignUnionVariant>(),
    fallback: "",
    fieldProjections: Array<RawForeignFieldProjection>(),
    line,
    column,
    parent,
    test,
  });
}

function parseTypeTest(
  inout cursor: ForeignContractCursor,
  inout terms: Array<RawForeignTypeTestTerm>
): void throws String {
  let left = Array<RawForeignTypeTestTerm>();
  try parseTypeTestOperand(inout cursor, inout left);
  if (atText(cursor, "==")) {
    terms.push(RawForeignTypeTestTerm({
      kind: "equal",
      name: "",
      operands: 2,
      line: cursor.tokens[cursor.index].line,
      column: cursor.tokens[cursor.index].column,
    }));
    cursor.index = cursor.index + 1;
    for (const term of left) { terms.push(copy term); }
    try parseTypeTestOperand(inout cursor, inout terms);
    return;
  }
  for (const term of left) { terms.push(copy term); }
}

// `this`, a constant's name, or a call of the header's function.
function parseTypeTestOperand(
  inout cursor: ForeignContractCursor,
  inout terms: Array<RawForeignTypeTestTerm>
): void throws String {
  const line = cursor.tokens[cursor.index].line;
  const column = cursor.tokens[cursor.index].column;
  if (atText(cursor, "this")) {
    cursor.index = cursor.index + 1;
    terms.push(RawForeignTypeTestTerm({ kind: "this", name: "", operands: 0, line, column }));
    return;
  }
  const name = try parseQualifiedName(inout cursor);
  if (!atText(cursor, "(")) {
    terms.push(RawForeignTypeTestTerm({ kind: "constant", name, operands: 0, line, column }));
    return;
  }
  cursor.index = cursor.index + 1;
  let operands: usize = 0;
  let given = Array<RawForeignTypeTestTerm>();
  while (!atText(cursor, ")")) {
    if (operands > 0) try expectText(inout cursor, ",");
    try parseTypeTestOperand(inout cursor, inout given);
    operands = operands + 1;
  }
  cursor.index = cursor.index + 1;
  terms.push(RawForeignTypeTestTerm({ kind: "call", name, operands, line, column }));
  for (const term of given) { terms.push(copy term); }
}

function parseType(
  inout cursor: ForeignContractCursor,
  in executorAffinity: String
): RawForeignTypeContract throws String {
  try expectText(inout cursor, "export");
  // Stage 0 reports a type contract's own errors at its `type` keyword.
  const typeLine = cursor.tokens[cursor.index].line;
  const typeColumn = cursor.tokens[cursor.index].column;
  try expectText(inout cursor, "type");
  const line = cursor.tokens[cursor.index].line;
  const column = cursor.tokens[cursor.index].column;
  const name = try parseQualifiedName(inout cursor);
  if (atText(cursor, "extends")) {
    if (executorAffinity.byteLength > 0) {
      throw contractErrorAt(
        cursor,
        typeLine,
        typeColumn,
        `foreign type "${name}" takes its thread from the type it extends; mark that one instead`
      );
    }
    return try parseChildType(inout cursor, name, line, column);
  }
  if (atText(cursor, ";")) {
    if (executorAffinity.byteLength == 0) {
      throw contractError(
        cursor,
        `an affinity-only foreign type declaration requires \`@thread(main)\` on the line above \`export type ${name};\``
      );
    }
    cursor.index = cursor.index + 1;
    return RawForeignTypeContract({
      name,
      executorAffinity: copy executorAffinity,
      movable: false,
      release: "",
      discriminantMember: "",
      variants: Array<RawForeignUnionVariant>(),
      fallback: "",
      fieldProjections: Array<RawForeignFieldProjection>(),
      line,
      column,
    });
  }
  try expectText(inout cursor, "{");
  let movable = false;
  let copyable = false;
  let deinitDeclared = false;
  let threadDeclared = false;
  let threadTransfer = false;
  let threadShare = false;
  let threadDeinit = false;
  let release = "";
  let share = "";
  let claim = "";
  let discriminantMember = "";
  let variants = Array<RawForeignUnionVariant>();
  let fallback = "";
  let fieldProjections = Array<RawForeignFieldProjection>();
  let sizeField = "";
  let zero = false;
  while (!atText(cursor, "}")) {
    if (atText(cursor, "size") || atText(cursor, "zero")) {
      const sizing = atText(cursor, "size");
      const partial = sizing ? "size" : "zero";
      if ((sizing && sizeField.byteLength > 0) || (!sizing && zero)) {
        throw contractError(
          cursor,
          `foreign type "${name}" cannot declare ${partial} more than once`
        );
      }
      cursor.index = cursor.index + 1;
      if (sizing) sizeField = try expectIdentifier(inout cursor, "the field that holds the struct's size");
      else zero = true;
      try expectText(inout cursor, ";");
      continue;
    }
    if (atText(cursor, "share") || atText(cursor, "claim")) {
      const sharing = atText(cursor, "share");
      const fact = sharing ? "share" : "claim";
      if ((sharing && share.byteLength > 0) || (!sharing && claim.byteLength > 0)) {
        throw contractError(
          cursor,
          `foreign type "${name}" cannot declare ${fact} more than once`
        );
      }
      cursor.index = cursor.index + 1;
      const function_ = try parseQualifiedName(inout cursor);
      if (sharing) share = function_;
      else claim = function_;
      try expectText(inout cursor, ";");
      continue;
    }
    if (atText(cursor, "project")) {
      cursor.index = cursor.index + 1;
      const projectionName = try expectIdentifier(
        inout cursor,
        "a Z-visible projected field name"
      );
      for (const projection of fieldProjections) {
        if (projection.name == projectionName) {
          throw contractError(
            cursor,
            `foreign type "${name}" cannot project field "${projectionName}" more than once`
          );
        }
      }
      try expectText(inout cursor, ":");
      try expectText(inout cursor, "view");
      try expectText(inout cursor, "cstring");
      let typeName = "view cstring";
      if (atText(cursor, "|")) {
        cursor.index = cursor.index + 1;
        try expectText(inout cursor, "null");
        typeName = "view cstring | null";
      }
      try expectText(inout cursor, "{");
      try expectText(inout cursor, "borrowed");
      try expectText(inout cursor, "from");
      const lifetime = try expectIdentifier(
        inout cursor,
        "a foreign lifetime after borrowed from"
      );
      try expectText(inout cursor, ";");
      try expectText(inout cursor, "}");
      fieldProjections.push(RawForeignFieldProjection({
        name: projectionName,
        typeName,
        lifetime,
      }));
      continue;
    }
    if (atText(cursor, "discriminant")) {
      if (discriminantMember.byteLength > 0) {
        throw contractError(
          cursor,
          `foreign type "${name}" cannot declare more than one discriminant contract`
        );
      }
      try parseUnionDiscriminant(
        inout cursor,
        name,
        inout discriminantMember,
        inout variants,
        inout fallback
      );
      continue;
    }
    if (atText(cursor, "thread")) {
      if (threadDeclared) {
        throw contractError(
          cursor,
          `foreign type "${name}" cannot declare more than one thread contract`
        );
      }
      threadDeclared = true;
      try parseTypeThreadContract(
        inout cursor,
        `foreign type "${name}"`,
        inout threadTransfer,
        inout threadShare,
        inout threadDeinit
      );
      continue;
    }
    const factLine = cursor.tokens[cursor.index].line;
    const factColumn = cursor.tokens[cursor.index].column;
    const fact = cursor.tokens[cursor.index].text.copyBytes(
      0,
      cursor.tokens[cursor.index].text.byteLength
    );
    if (fact != "copy" && fact != "move" && fact != "deinit") {
      throw contractError(
        cursor,
        `expected "copy", "move", "deinit", "share", "claim", "thread", "project", "discriminant", "size", or "zero" in foreign type contract, found "${fact}"`
      );
    }
    let duplicate = false;
    if (fact == "copy") duplicate = copyable;
    else if (fact == "move") duplicate = movable;
    else duplicate = deinitDeclared;
    if (duplicate) {
      throw contractErrorAt(
        cursor,
        factLine,
        factColumn,
        `foreign type "${name}" cannot declare ${fact} more than once`
      );
    }
    cursor.index = cursor.index + 1;
    if (fact == "copy") copyable = true;
    else if (fact == "move") movable = true;
    else {
      deinitDeclared = true;
      // A bare `deinit;` is the C++ destructor; a named function is a C release.
      if (!atText(cursor, ";")) release = try parseQualifiedName(inout cursor);
    }
    try expectText(inout cursor, ";");
  }
  try expectText(inout cursor, "}");
  if (sizeField.byteLength > 0 || zero) {
    if (
      copyable || movable || deinitDeclared || threadDeclared
      || share.byteLength > 0 || claim.byteLength > 0
      || discriminantMember.byteLength > 0 || fieldProjections.length > 0
    ) {
      throw contractErrorAt(
        cursor,
        typeLine,
        typeColumn,
        `foreign type "${name}" declares size or zero, which are for a plain C struct; it accepts only those and \`@thread(main)\``
      );
    }
    return RawForeignTypeContract({
      name,
      executorAffinity: copy executorAffinity,
      movable: false,
      release,
      discriminantMember,
      variants,
      fallback,
      fieldProjections,
      line,
      column,
      sizeField,
      zero,
    });
  }
  if (share.byteLength > 0 || claim.byteLength > 0) {
    // A shared handle copies by taking a reference and is released by its
    // named deinit; it is a pointer identity, not a value with C layout.
    if (share.byteLength == 0) {
      throw contractErrorAt(
        cursor,
        typeLine,
        typeColumn,
        `foreign type "${name}" declares claim without share`
      );
    }
    if (release.byteLength == 0) {
      throw contractErrorAt(
        cursor,
        typeLine,
        typeColumn,
        `shared foreign type "${name}" must name its release with \`deinit\``
      );
    }
    if (copyable || movable) {
      throw contractErrorAt(
        cursor,
        typeLine,
        typeColumn,
        `shared foreign type "${name}" copies by share and cannot also declare copy or move`
      );
    }
    if (threadDeclared || discriminantMember.byteLength > 0 || fieldProjections.length > 0) {
      throw contractErrorAt(
        cursor,
        typeLine,
        typeColumn,
        `shared foreign type "${name}" accepts only share, claim, deinit, and \`@thread(main)\``
      );
    }
    return RawForeignTypeContract({
      name,
      executorAffinity: copy executorAffinity,
      movable: false,
      release,
      discriminantMember,
      variants,
      fallback,
      fieldProjections,
      line,
      column,
      deinitDeclared: true,
      share,
      claim,
    });
  }
  // A `thread` line alone is for an Objective-C class, which only the header
  // knows: validateValueLifecycleContracts refuses it for a value type.
  const hasLifecycle = copyable || movable || deinitDeclared;
  if (discriminantMember.byteLength > 0 && (hasLifecycle || threadDeclared)) {
    throw contractErrorAt(
      cursor,
      line,
      column,
      `foreign discriminated union "${name}" cannot also declare value lifecycle facts in the first tier`
    );
  }
  if (hasLifecycle && !deinitDeclared) {
    throw contractErrorAt(
      cursor,
      typeLine,
      typeColumn,
      `foreign value type "${name}" must declare deterministic deinit`
    );
  }
  if (hasLifecycle && !copyable && !movable) {
    throw contractErrorAt(
      cursor,
      typeLine,
      typeColumn,
      `foreign value type "${name}" must declare copy or move`
    );
  }
  if (
    discriminantMember.byteLength == 0
    && fieldProjections.length == 0
    && !hasLifecycle
    && !threadDeclared
    && executorAffinity.byteLength == 0
  ) {
    throw contractErrorAt(
      cursor,
      line,
      column,
      `foreign type "${name}" must declare lifecycle facts, projections, a discriminant contract, size, zero, or \`@thread(main)\``
    );
  }
  return RawForeignTypeContract({
    name,
    executorAffinity: copy executorAffinity,
    movable,
    release,
    discriminantMember,
    variants,
    fallback,
    fieldProjections,
    line,
    column,
    copyable,
    deinitDeclared,
    threadTransfer,
    threadShare,
    threadDeinit,
  });
}

// `thread { transfer | share | deinit; }` on a foreign type, as Stage 0.
function parseTypeThreadContract(
  inout cursor: ForeignContractCursor,
  in owner: String,
  inout transfer: boolean,
  inout share: boolean,
  inout releases: boolean
): void throws String {
  const line = cursor.tokens[cursor.index].line;
  const column = cursor.tokens[cursor.index].column;
  try expectText(inout cursor, "thread");
  try expectText(inout cursor, "{");
  let shareLine: usize = 0;
  let shareColumn: usize = 0;
  while (!atText(cursor, "}")) {
    const capability = cursor.tokens[cursor.index].text.copyBytes(
      0,
      cursor.tokens[cursor.index].text.byteLength
    );
    if (capability != "transfer" && capability != "share" && capability != "deinit") {
      throw contractError(
        cursor,
        `expected "transfer", "share", or "deinit" in ${owner} thread contract, found "${capability}"`
      );
    }
    const duplicate = capability == "transfer" ? transfer : capability == "share" ? share : releases;
    if (duplicate) {
      throw contractError(
        cursor,
        `${owner} thread contract cannot declare ${capability} more than once`
      );
    }
    if (capability == "transfer") transfer = true;
    else if (capability == "share") {
      share = true;
      shareLine = cursor.tokens[cursor.index].line;
      shareColumn = cursor.tokens[cursor.index].column;
    } else releases = true;
    cursor.index = cursor.index + 1;
    try expectText(inout cursor, ";");
  }
  try expectText(inout cursor, "}");
  if (transfer && share) {
    throw `${cursor.path}:${shareLine}:${shareColumn}: error[Z0801]: ${owner} thread contract cannot declare both transfer and share; share already implies transfer`;
  }
  if (!transfer && !share) {
    throw contractErrorAt(cursor, line, column, `${owner} thread contract requires transfer or share`);
  }
}

export function parseForeignContracts(
  source: String,
  in path: String
): RawForeignContractSet throws String {
  const tokenOutcome = attempt tokenize(source);
  const tokens = match (tokenOutcome) {
    success(tokens) => tokens;
    failure(error) => {
      throw `${path}:${error.line}:${error.column}: error: ${error.message}`;
    }
  };
  let cursor = ForeignContractCursor({
    path: path.copyBytes(0, path.byteLength),
    tokens,
    index: 0,
  });
  try expectText(inout cursor, "declare");
  try expectText(inout cursor, "module");
  if (cursor.tokens[cursor.index].kind != TokenKind.string) {
    throw contractError(cursor, "expected a native module string");
  }
  const moduleSpecifier = cursor.tokens[cursor.index].text.copyBytes(
    0,
    cursor.tokens[cursor.index].text.byteLength
  );
  cursor.index = cursor.index + 1;
  try expectText(inout cursor, "{");
  let lifetimes = Array<String>();
  let types = Array<RawForeignTypeContract>();
  let functions = Array<RawForeignFunctionContract>();
  while (!atText(cursor, "}")) {
    if (atText(cursor, "lifetime")) {
      cursor.index = cursor.index + 1;
      const lifetime = try expectIdentifier(
        inout cursor,
        "a foreign lifetime identity"
      );
      for (const existing of lifetimes) {
        if (existing == lifetime) {
          throw contractError(cursor, `duplicate foreign lifetime "${lifetime}"`);
        }
      }
      lifetimes.push(lifetime);
      try expectText(inout cursor, ";");
      continue;
    }
    const executorAffinity = try parseThreadAttribute(inout cursor);
    if (!atText(cursor, "export")) {
      throw contractError(
        cursor,
        "the first native Z declaration slice requires an exported function"
      );
    }
    if (cursor.index + 1 >= cursor.tokens.length) {
      throw contractError(
        cursor,
        "expected an exported native declaration"
      );
    }
    if (cursor.tokens[cursor.index + 1].text == "type") {
      const declaration = try parseType(inout cursor, executorAffinity);
      for (const earlier of types) {
        if (earlier.name == declaration.name) {
          throw contractErrorAt(
            cursor,
            declaration.line,
            declaration.column,
            `foreign type "${declaration.name}" is declared more than once`
          );
        }
      }
      types.push(declaration);
    } else if (cursor.tokens[cursor.index + 1].text == "function") {
      const declaration = try parseFunction(inout cursor, lifetimes, executorAffinity);
      functions.push(declaration);
    } else {
      throw contractError(
        cursor,
        "the native Z declaration slice requires an exported type or function"
      );
    }
  }
  try expectText(inout cursor, "}");
  if (cursor.tokens[cursor.index].kind != TokenKind.eof) {
    throw contractError(cursor, "unexpected source after the declared module");
  }
  return RawForeignContractSet({
    moduleSpecifier,
    lifetimes,
    types,
    functions,
  });
}

function scalarTypeName(in nativeType: String): String throws String {
  const compact = compactNativeType(nativeType);
  if (compact == "void") return "void";
  if (compact == "float" || compact == "f32") return "f32";
  if (compact == "double" || compact == "f64") return "f64";
  if (compact == "signedchar" || compact == "i8") return "i8";
  if (compact == "unsignedchar" || compact == "u8") return "u8";
  if (
    compact == "short"
    || compact == "shortint"
    || compact == "signedshort"
    || compact == "signedshortint"
    || compact == "i16"
  ) return "i16";
  if (
    compact == "unsignedshort"
    || compact == "unsignedshortint"
    || compact == "u16"
  ) return "u16";
  if (
    compact == "int"
    || compact == "signedint"
    || compact == "i32"
  ) return "i32";
  if (
    compact == "unsigned"
    || compact == "unsignedint"
    || compact == "u32"
  ) return "u32";
  if (
    compact == "longlong"
    || compact == "longlongint"
    || compact == "signedlonglong"
    || compact == "signedlonglongint"
    || compact == "i64"
  ) return "i64";
  if (
    compact == "unsignedlonglong"
    || compact == "unsignedlonglongint"
    || compact == "u64"
  ) return "u64";
  if (compact == "isize") return "isize";
  if (compact == "usize") return "usize";
  if (
    compact == "_Bool"
    || compact == "bool"
    || compact == "boolean"
  ) return "boolean";
  throw `native Z declaration scalar tier does not support "${nativeType}"`;
}

// `signed char` and `unsigned char` often hold bytes, and C converts neither to
// `char` text without a cast.
function isTextPointer(in nativeType: String): boolean {
  return nativeType == "char *" || nativeType == "const char *";
}

function isCharacterPointer(in nativeType: String): boolean {
  return nativeType == "char *"
    || nativeType == "const char *"
    || nativeType == "signed char *"
    || nativeType == "const signed char *"
    || nativeType == "unsigned char *"
    || nativeType == "const unsigned char *";
}

function isCharacterPointerReturn(
  in nativeType: String,
  in canonicalNativeType: Option<String>
): boolean {
  if (isCharacterPointer(nativeType)) return true;
  return match (in canonicalNativeType) {
    some(typeName) => isCharacterPointer(typeName);
    none => false;
  };
}

function indexedForeignType(
  in indices: Map<String, usize>,
  in name: String,
  missing: usize
): usize {
  const found = indices.get(name);
  return match (in found) {
    some(index) => index;
    none => missing;
  };
}

function foreignEnumTypeIndex(
  in declarations: RawForeignModuleDeclarations,
  in nativeType: String
): Option<usize> {
  const index = indexedForeignType(
    declarations.enumTypeIndices,
    nativeType,
    declarations.types.length
  );
  if (index >= declarations.types.length) return Option<usize>.none;
  return Option.some(index);
}

function foreignRecordTypeIndex(
  in declarations: RawForeignModuleDeclarations,
  in nativeType: String
): Option<usize> {
  const index = indexedForeignType(
    declarations.recordTypeIndices,
    nativeType,
    declarations.types.length
  );
  if (index >= declarations.types.length) return Option<usize>.none;
  return Option.some(index);
}

struct RawRecordPointer {
  typeIndex: usize;
  mutablePointer: boolean;
}

function rawRecordPointer(
  in declarations: RawForeignModuleDeclarations,
  in nativeType: String
): Option<RawRecordPointer> {
  const mutableIndex = indexedForeignType(
    declarations.mutableRecordPointerIndices,
    nativeType,
    declarations.types.length
  );
  if (mutableIndex < declarations.types.length) {
    return Option.some(RawRecordPointer({
      typeIndex: mutableIndex,
      mutablePointer: true,
    }));
  }
  const constIndex = indexedForeignType(
    declarations.constRecordPointerIndices,
    nativeType,
    declarations.types.length
  );
  if (constIndex < declarations.types.length) {
    return Option.some(RawRecordPointer({
      typeIndex: constIndex,
      mutablePointer: false,
    }));
  }
  return Option<RawRecordPointer>.none;
}

// `const Area *const` as `const Area *`: whether a function may change its own
// parameter is nothing to its callers.
function withoutTrailingConst(in nativeType: String): String {
  if (!stringEndsWith(nativeType, "*const")) return copy nativeType;
  return nativeType.copyBytes(0, nativeType.byteLength - 5);
}

// The struct that a pointer parameter points to, also through a name for the
// pointer itself: Windows' `LPRECT` is `RECT *`.
function parameterRecordPointer(
  in declarations: RawForeignModuleDeclarations,
  in parameter: RawForeignParameter
): Option<RawRecordPointer> {
  const passed = withoutTrailingConst(parameter.nativeType);
  const written = rawRecordPointer(declarations, passed);
  match (in written) {
    some(pointer) => return Option.some(RawRecordPointer({
      typeIndex: pointer.typeIndex,
      mutablePointer: pointer.mutablePointer,
    }));
    none => {}
  }
  const meant = optionalNativeType(parameter.canonicalNativeType);
  const plain = withoutTrailingConst(meant);
  return rawRecordPointer(declarations, plain);
}

function normalizedForeignTypeIndex(
  in types: Array<NativeForeignTypeContract>,
  in name: String
): Option<usize> {
  let index: usize = 0;
  while (index < types.length) {
    if (types[index].name == name) return Option<usize>.some(index);
    index = index + 1;
  }
  return Option<usize>.none;
}

// C `long` follows the producer's target width, as Stage 0's mapBuiltinType.
function targetScalarTypeName(
  in declarations: RawForeignModuleDeclarations,
  in nativeType: String
): String throws String {
  const compact = compactNativeType(nativeType);
  if (
    compact == "long"
    || compact == "longint"
    || compact == "signedlong"
    || compact == "signedlongint"
  ) return declarations.longWidth == 8 ? "i64" : "i32";
  if (compact == "unsignedlong" || compact == "unsignedlongint") {
    return declarations.longWidth == 8 ? "u64" : "u32";
  }
  return try scalarTypeName(nativeType);
}

function scalarTypeNameWithCanonical(
  in declarations: RawForeignModuleDeclarations,
  in nativeType: String,
  in canonicalNativeType: Option<String>
): String throws String {
  const direct = attempt targetScalarTypeName(declarations, nativeType);
  match (direct) {
    success(typeName) => return typeName;
    failure(_) => {}
  }
  const scalarIndex = indexedForeignType(
    declarations.scalarTypeIndices,
    nativeType,
    declarations.types.length
  );
  if (scalarIndex < declarations.types.length) {
    return try targetScalarTypeName(
      declarations,
      declarations.types[scalarIndex].underlyingType
    );
  }
  match (in canonicalNativeType) {
    some(typeName) => return try targetScalarTypeName(declarations, typeName);
    none => return try targetScalarTypeName(declarations, nativeType);
  }
}

struct NativeCallbackShape {
  functionType: String;
  contextIndex: usize;
  nativeParameterCount: usize;
  returnType: String;
  adapter: String = "";
}

function compactNativeType(in nativeType: String): String {
  let output = TextBuffer();
  let start: usize = 0;
  let index: usize = 0;
  while (index <= nativeType.byteLength) {
    if (index == nativeType.byteLength || nativeType.byteAt(index) <= 32) {
      output.appendBytes(nativeType, start, index);
      start = index + 1;
    }
    index = index + 1;
  }
  return output.finish();
}

// C allows letters outside ASCII in names, and those have only bytes from 128.
export function nativeIdentifierByte(byte: u8): boolean {
  return (byte >= 48 && byte <= 57)
    || (byte >= 65 && byte <= 90)
    || (byte >= 97 && byte <= 122)
    || byte == 95
    || byte >= 128;
}

export function trimmedNativeSpelling(in text: String, start: usize, end: usize): String {
  let first = start;
  let last = end;
  while (first < last && (text.byteAt(first) == 32 || text.byteAt(first) == 9)) {
    first = first + 1;
  }
  while (last > first && (text.byteAt(last - 1) == 32 || text.byteAt(last - 1) == 9)) {
    last = last - 1;
  }
  return text.copyBytes(first, last);
}

// `R (*)(A, B)` as written: the return spelling, then each parameter's, split
// at top-level commas. A literal `(void)` list has no parameters.
// What follows the list, such as Windows' `__attribute__((stdcall))`, is not
// part of it.
export function nativeCallbackSpellings(in nativeType: String): Option<Array<String>> {
  let index: usize = 0;
  while (index < nativeType.byteLength) {
    if (nativeType.byteAt(index) != 40) {
      index = index + 1;
      continue;
    }
    let cursor = index + 1;
    while (cursor < nativeType.byteLength && nativeType.byteAt(cursor) == 32) {
      cursor = cursor + 1;
    }
    if (cursor >= nativeType.byteLength || nativeType.byteAt(cursor) != 42) {
      index = index + 1;
      continue;
    }
    cursor = cursor + 1;
    while (cursor < nativeType.byteLength && nativeType.byteAt(cursor) == 32) {
      cursor = cursor + 1;
    }
    if (cursor >= nativeType.byteLength || nativeType.byteAt(cursor) != 41) {
      index = index + 1;
      continue;
    }
    cursor = cursor + 1;
    while (cursor < nativeType.byteLength && nativeType.byteAt(cursor) == 32) {
      cursor = cursor + 1;
    }
    if (cursor >= nativeType.byteLength || nativeType.byteAt(cursor) != 40) {
      index = index + 1;
      continue;
    }
    let spellings = Array<String>();
    spellings.push(trimmedNativeSpelling(nativeType, 0, index));
    let start = cursor + 1;
    let depth: usize = 0;
    let position = start;
    while (position < nativeType.byteLength) {
      const byte = nativeType.byteAt(position);
      if (byte == 41 && depth == 0) break;
      if (byte == 40) depth = depth + 1;
      else if (byte == 41) depth = depth - 1;
      else if (byte == 44 && depth == 0) {
        spellings.push(trimmedNativeSpelling(nativeType, start, position));
        start = position + 1;
      }
      position = position + 1;
    }
    if (position >= nativeType.byteLength) return Option<Array<String>>.none;
    const last = trimmedNativeSpelling(nativeType, start, position);
    if (spellings.length > 1 || (last.byteLength > 0 && last != "void")) spellings.push(last);
    return Option.some(spellings);
  }
  return Option<Array<String>>.none;
}

// A spelling with its nullability and restrict qualifiers removed and its
// spaces collapsed, for matching C types.
export function bareNativeSpelling(in spelling: String): String {
  let output = TextBuffer();
  let written: usize = 0;
  let pendingSpace = false;
  let index: usize = 0;
  while (index < spelling.byteLength) {
    const byte = spelling.byteAt(index);
    if (nativeIdentifierByte(byte)) {
      let end = index;
      while (end < spelling.byteLength && nativeIdentifierByte(spelling.byteAt(end))) {
        end = end + 1;
      }
      const word = spelling.copyBytes(index, end);
      if (
        word != "_Nonnull"
        && word != "_Nullable"
        && word != "_Null_unspecified"
        && word != "restrict"
        && word != "__restrict"
      ) {
        if (pendingSpace && written > 0) output.appendAscii(32);
        output.append(word);
        written = written + 1;
        pendingSpace = false;
      }
      index = end;
      continue;
    }
    if (byte == 32 || byte == 9 || byte == 10 || byte == 13) {
      pendingSpace = true;
      index = index + 1;
      continue;
    }
    if (pendingSpace && written > 0) output.appendAscii(32);
    output.appendAscii(byte);
    written = written + 1;
    pendingSpace = false;
    index = index + 1;
  }
  return output.finish();
}

export function nativeSpellingHasWord(in spelling: String, in word: String): boolean {
  let index: usize = 0;
  while (index < spelling.byteLength) {
    if (!nativeIdentifierByte(spelling.byteAt(index))) {
      index = index + 1;
      continue;
    }
    let end = index;
    while (end < spelling.byteLength && nativeIdentifierByte(spelling.byteAt(end))) {
      end = end + 1;
    }
    if (spelling.copyBytes(index, end) == word) return true;
    index = end;
  }
  return false;
}

// The spellings of a callback parameter's signature: as written, which names
// handles and is what the adapter declares, and with typedefs resolved, which
// tells a pointer typedef such as gpointer apart from a scalar.
struct NativeCallbackSignatures {
  written: Array<String>;
  resolved: Array<String>;
  // The handle type a type line names for the C argument at each index, or "".
  named: Array<String> = Array<String>();
}

function nativeCallbackSignatures(
  in nativeType: String,
  in resolvedNativeType: String
): Option<NativeCallbackSignatures> {
  let written = Array<String>();
  match (nativeCallbackSpellings(nativeType)) {
    some(spellings) => written = move spellings;
    none => return Option<NativeCallbackSignatures>.none;
  }
  let resolved = Array<String>();
  match (nativeCallbackSpellings(resolvedNativeType)) {
    some(spellings) => resolved = move spellings;
    none => {}
  }
  if (resolved.length != written.length) {
    resolved = Array<String>();
    for (const spelling of written) {
      resolved.push(copy spelling);
    }
  }
  return Option.some(NativeCallbackSignatures({ written, resolved }));
}

// A single pointer to a struct or union, directly or through a typedef.
function callbackPointerCandidate(in resolved: String): boolean {
  const target = withoutLeadingConst(resolved);
  if (pointerStarCount(target) != 1) return false;
  return stringStartsWith(target, "struct ") || stringStartsWith(target, "union ");
}

// Whether a callback's pointer parameter points to a complete C record,
// which Z imports as a value rather than an opaque handle.
function callbackPointerToRecord(
  in declarations: RawForeignModuleDeclarations,
  in written: String,
  in resolved: String
): boolean {
  const writtenTarget = withoutLeadingConst(written);
  const pointee = attempt removeTrailingPointer(writtenTarget);
  match (pointee) {
    success(name) => {
      match (foreignRecordTypeIndex(declarations, name)) {
        some(_) => return true;
        none => {}
      }
    }
    failure(_) => {}
  }
  const resolvedTarget = withoutLeadingConst(resolved);
  const resolvedPointee = attempt removeTrailingPointer(resolvedTarget);
  match (resolvedPointee) {
    success(name) => {
      match (foreignRecordTypeIndex(declarations, name)) {
        some(_) => return true;
        none => {}
      }
    }
    failure(_) => {}
  }
  return false;
}

function callbackRawResolvedType(in parameter: RawForeignParameter): String {
  match (in parameter.resolvedNativeType) {
    some(typeName) => return typeName.copyBytes(0, typeName.byteLength);
    none => return callbackNativeType(parameter);
  }
}

function registerCallbackHandleTypes(
  in declarations: RawForeignModuleDeclarations,
  in signatures: NativeCallbackSignatures,
  inout types: Array<NativeForeignTypeContract>
): void throws String {
  let position: usize = 1;
  while (position < signatures.written.length) {
    const written = bareNativeSpelling(signatures.written[position]);
    const resolved = bareNativeSpelling(signatures.resolved[position]);
    if (
      callbackPointerCandidate(resolved)
      && !callbackPointerToRecord(declarations, written, resolved)
    ) {
      const handleType = withoutLeadingConst(written);
      const handleCanonical = withoutLeadingConst(resolved);
      try appendBorrowedHandleType(handleType, handleCanonical, inout types);
    }
    position = position + 1;
  }
}

// A pointer to an incomplete struct that a C callback receives names an
// opaque handle, as a borrowed result does: register it so the closure
// parameter and `in` readers share one Z type. A complete record stays a
// value unless another contract already made it a handle.
function collectCallbackHandleTypes(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  inout types: Array<NativeForeignTypeContract>,
  inout place: ContractPlace
): void throws String {
  for (const contract of contracts.functions) {
    place = ContractPlace({ line: contract.line, column: contract.column });
    if (contract.callbacks.length == 0) continue;
    if (rawObjCMethodContractExists(declarations, contract)) continue;
    const functionIndex = try findRawFunction(declarations, contract.name);
    if (declarations.functions[functionIndex].overloadCount != 1) continue;
    const overload = view declarations.overloads[
      declarations.functions[functionIndex].overloadStart
    ];
    for (const callback of contract.callbacks) {
      if (callback.context.byteLength == 0) continue;
      const callbackIndex = try contractParameterIndex(contract.parameters, callback.parameter);
      if (callbackIndex >= overload.parameterCount) continue;
      const raw = view declarations.parameters[overload.parameterStart + callbackIndex];
      const writtenType = callbackNativeType(raw);
      const resolvedType = callbackRawResolvedType(raw);
      match (nativeCallbackSignatures(writtenType, resolvedType)) {
        some(signatures) => try registerCallbackHandleTypes(declarations, signatures, inout types);
        none => {}
      }
    }
  }
}

// A pointer to an incomplete struct that a function borrows (`in x: _`) names
// an opaque handle even when no contract produces one, so the caller can pass
// a handle it borrowed elsewhere, or `null` when the parameter is `_ | null`.
function collectParameterHandleTypes(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  inout types: Array<NativeForeignTypeContract>,
  inout place: ContractPlace
): void throws String {
  for (const contract of contracts.functions) {
    place = ContractPlace({ line: contract.line, column: contract.column });
    if (rawObjCMethodContractExists(declarations, contract)) continue;
    const functionIndex = try findRawFunction(declarations, contract.name);
    if (declarations.functions[functionIndex].overloadCount != 1) continue;
    const overload = view declarations.overloads[
      declarations.functions[functionIndex].overloadStart
    ];
    let position: usize = 0;
    for (const parameter of contract.parameters) {
      const rawIndex = position;
      position = position + 1;
      if (parameter.capability != "in" || parameter.release.byteLength > 0) continue;
      if (rawIndex >= overload.parameterCount) continue;
      const raw = view declarations.parameters[overload.parameterStart + rawIndex];
      const passed = withoutTrailingConst(raw.nativeType);
      const written = bareNativeSpelling(passed);
      const resolvedRaw = callbackRawResolvedType(raw);
      const resolvedPassed = withoutTrailingConst(resolvedRaw);
      const resolved = bareNativeSpelling(resolvedPassed);
      if (
        callbackPointerCandidate(resolved)
        && !callbackPointerToRecord(declarations, written, resolved)
      ) {
        const handleType = withoutLeadingConst(written);
        const handleCanonical = withoutLeadingConst(resolved);
        try appendBorrowedHandleType(handleType, handleCanonical, inout types);
      }
    }
  }
}

function literalParameterIndex(
  in contract: NativeForeignFunctionContract
): Option<usize> throws String {
  let found = Option<usize>.none;
  let index: usize = 0;
  while (index < contract.parameters.length) {
    if (contract.parameters[index].literal.byteLength > 0) {
      match (found) {
        some(_) => throw `a declaration of "${contract.name}" may choose itself by one string-literal parameter`;
        none => found = Option.some(index);
      }
    }
    index = index + 1;
  }
  return found;
}

// Declarations of one C function that a string argument chooses between,
// such as a signal name: each names its literal at the same parameter, no
// two name the same literal, and a call passes one of them.
function markLiteralOverloads(
  inout functions: Array<NativeForeignFunctionContract>
): void throws String {
  let index: usize = 0;
  while (index < functions.length) {
    const own = try literalParameterIndex(functions[index]);
    let shared = false;
    let other: usize = 0;
    while (other < functions.length) {
      if (other != index && functions[other].name == functions[index].name) {
        shared = true;
        const theirs = try literalParameterIndex(functions[other]);
        match (own) {
          some(position) => {
            const same = match (theirs) {
              some(theirPosition) => theirPosition == position;
              none => false;
            };
            if (!same) {
              throw `declarations of "${functions[index].name}" must choose by the same string-literal parameter`;
            }
            if (functions[other].parameters[position].literal == functions[index].parameters[position].literal) {
              throw `two declarations of "${functions[index].name}" take "${functions[index].parameters[position].literal}" for "${functions[index].parameters[position].name}"`;
            }
          }
          none => throw `declarations of "${functions[index].name}" share a name, so each needs a string-literal parameter that chooses it`;
        }
      }
      other = other + 1;
    }
    match (own) {
      some(_) => functions[index].overloaded = true;
      none => {}
    }
    if (shared) functions[index].overloaded = true;
    index = index + 1;
  }
}

function handleTypeIndexByName(
  in types: Array<NativeForeignTypeContract>,
  in name: String
): Option<usize> {
  let index: usize = 0;
  while (index < types.length) {
    if (types[index].kind == "handle" && types[index].name == name) return Option.some(index);
    index = index + 1;
  }
  return Option<usize>.none;
}

// A type line's C spelling for a scalar, enum, or scalar typedef.
function typeLineNativeSpelling(
  in declarations: RawForeignModuleDeclarations,
  in typeName: String,
  result: boolean
): String throws String {
  if (typeName == "cstring" && !result) return "const char *";
  const spelling = attempt selectorCallbackABI(declarations, typeName, result);
  match (spelling) {
    success(value) => return value;
    failure(_) => throw `callback type "${typeName}" is not a scalar, enum, text, or handle type this module's declarations use`;
  }
}

// Applies a C callback's type line to its header signature. An erased header
// (`void (*)(void)`, as GCallback) takes the line's signature: the parameter
// named as the context is the `void *`, and every other type is named. A
// header signature keeps its types; the line may only mark a handle `_`
// (non-null, trapping on NULL) or `_ | null`.
function typedCallbackSignatures(
  in declarations: RawForeignModuleDeclarations,
  in types: Array<NativeForeignTypeContract>,
  in nativeType: String,
  in signatures: NativeCallbackSignatures,
  in line: ModuleFunctionSignature,
  in names: Array<String>,
  in contextName: String,
  erased: boolean
): NativeCallbackSignatures throws String {
  let written = Array<String>();
  let resolved = Array<String>();
  let named = Array<String>("");
  if (erased) {
    if (line.returnType == "_") {
      throw `the callback type for "${nativeType}" must name its return type, because the header erases its signature`;
    }
    const returnSpelling = try typeLineNativeSpelling(declarations, line.returnType, true);
    written.push(copy returnSpelling);
    resolved.push(returnSpelling);
    let contexts: usize = 0;
    let index: usize = 0;
    while (index < line.parameterTypes.length) {
      const typeName = view line.parameterTypes[index];
      const parameterName = view names[index];
      if (parameterName == contextName) {
        if (typeName != "_" || line.parameterModes[index] != "value") {
          throw `callback context "${contextName}" is written \`${contextName}: _\` in the type line`;
        }
        written.push("void *");
        resolved.push("void *");
        named.push("");
        contexts = contexts + 1;
        index = index + 1;
        continue;
      }
      if (typeName == "_" || typeName == "_ | null") {
        throw `the callback type for "${nativeType}" must name the type of "${parameterName}", because the header erases its signature`;
      }
      const nullable = isNullableTypeName(typeName);
      const base = nullable ? nullableTargetType(typeName) : typeName.copyBytes(0, typeName.byteLength);
      match (handleTypeIndexByName(types, base)) {
        some(handleIndex) => {
          if (line.parameterModes[index] != "in") {
            throw `callback parameter "${parameterName}" borrows a handle; write \`in ${parameterName}\``;
          }
          named.push(copy types[handleIndex].name);
          const handleNative = types[handleIndex].nativeName.copyBytes(0, types[handleIndex].nativeName.byteLength);
          written.push(nullable ? handleNative.copyBytes(0, handleNative.byteLength) : `${handleNative} _Nonnull`);
          resolved.push(types[handleIndex].canonicalNativeName.byteLength > 0
            ? types[handleIndex].canonicalNativeName.copyBytes(0, types[handleIndex].canonicalNativeName.byteLength)
            : handleNative);
        }
        none => {
          if (nullable) throw `only a handle callback parameter can be \`| null\`, found "${typeName}"`;
          if (line.parameterModes[index] != "value") {
            throw `callback parameter "${parameterName}" takes a value; write it without \`in\``;
          }
          const spelling = try typeLineNativeSpelling(declarations, base, false);
          written.push(copy spelling);
          resolved.push(spelling);
          named.push("");
        }
      }
      index = index + 1;
    }
    if (contexts != 1) {
      throw `the callback type for "${nativeType}" must list the context "${contextName}" once`;
    }
    return NativeCallbackSignatures({ written, resolved, named });
  }
  if (line.parameterTypes.length + 1 != signatures.written.length) {
    throw `the callback type lists ${line.parameterTypes.length} parameters; the header's "${compactNativeType(nativeType)}" takes ${signatures.written.length - 1}`;
  }
  const headerReturn = bareNativeSpelling(signatures.resolved[0]);
  if (line.returnType != "_" && !(line.returnType == "void" && compactNativeType(headerReturn) == "void")) {
    throw `the callback type for "${nativeType}" returns \`_\`; its header states the return type`;
  }
  written.push(copy signatures.written[0]);
  resolved.push(copy signatures.resolved[0]);
  let index: usize = 0;
  while (index < line.parameterTypes.length) {
    const typeName = view line.parameterTypes[index];
    const parameterName = view names[index];
    const nullable = isNullableTypeName(typeName);
    const base = nullable ? nullableTargetType(typeName) : copy typeName;
    const headerWritten = view signatures.written[index + 1];
    const bare = bareNativeSpelling(headerWritten);
    const headerResolved = bareNativeSpelling(signatures.resolved[index + 1]);
    const handleType = withoutLeadingConst(bare);
    const handleCanonical = withoutLeadingConst(headerResolved);
    const handleName = handleSourceTypeName(types, handleType, handleCanonical, false);
    const handle = callbackPointerCandidate(headerResolved) && handleName.byteLength > 0;
    if (base != "_" && !(handle && handleTypeExtends(types, base, handleName))) {
      throw `callback parameter "${parameterName}" is \`_\` or \`_ | null\`, as its header states the type, or names a handle type that extends the header's`;
    }
    named.push(base == "_" ? "" : copy base);
    if (handle) {
      if (line.parameterModes[index] != "in") {
        throw `callback parameter "${parameterName}" borrows a handle; write \`in ${parameterName}\``;
      }
      written.push(nullable ? bare.copyBytes(0, bare.byteLength) : `${bare} _Nonnull`);
    } else {
      if (typeName != "_") throw `only a handle callback parameter can be \`_ | null\`, found "${parameterName}"`;
      if (line.parameterModes[index] != "value") {
        throw `callback parameter "${parameterName}" takes a value; write it without \`in\``;
      }
      written.push(copy headerWritten);
    }
    resolved.push(copy signatures.resolved[index + 1]);
    index = index + 1;
  }
  return NativeCallbackSignatures({ written, resolved, named });
}

// A callback's release takes its context as one `void *` and returns void.
// Other parameters, such as GClosureNotify's GClosure *, are ignored; Z then
// passes an adapter with the header's exact signature.
function nativeReleaseAdapter(
  in nativeType: String,
  in resolvedNativeType: String,
  in release: String
): String throws String {
  const shapeError = `native callback deinit "${release}" must return void and take one void * context`;
  match (nativeCallbackSignatures(nativeType, resolvedNativeType)) {
    some(signatures) => {
      const returnSpelling = bareNativeSpelling(signatures.resolved[0]);
      if (compactNativeType(returnSpelling) != "void") throw shapeError;
      let adapter = TextBuffer();
      adapter.append("void");
      let contexts: usize = 0;
      let position: usize = 1;
      while (position < signatures.written.length) {
        const written = bareNativeSpelling(signatures.written[position]);
        const resolved = bareNativeSpelling(signatures.resolved[position]);
        if (compactNativeType(resolved) == "void*") {
          contexts = contexts + 1;
          adapter.append(`;c:${written}`);
        } else adapter.append(`;x:${written}`);
        position = position + 1;
      }
      if (contexts != 1) throw shapeError;
      if (signatures.written.length == 2) return "";
      return adapter.finish();
    }
    none => {
      throw shapeError;
    }
  }
}

// A C callback's Z signature. With a context (`requireContext`), the context
// `void *` may sit at any position and is hidden from Z; a pointer to an
// opaque handle arrives as a borrowed view, nullable unless Clang marks it
// `_Nonnull`; enums keep their nominal Z type. A context-free callback takes
// scalars and text only.
function nativeCallbackShape(
  in declarations: RawForeignModuleDeclarations,
  in types: Array<NativeForeignTypeContract>,
  in name: String,
  in nativeType: String,
  in resolvedNativeType: String,
  in thread: String,
  requireContext: boolean,
  in typeLine: Option<ModuleFunctionSignature>,
  in typeLineNames: Array<String>,
  in contextName: String
): NativeCallbackShape throws String {
  let signatures = match (nativeCallbackSignatures(nativeType, resolvedNativeType)) {
    some(found) => found;
    none => throw `native callback parameter must resolve to a C function pointer, found "${nativeType}"`;
  };
  const headerReturn = bareNativeSpelling(signatures.resolved[0]);
  const erased = signatures.written.length == 1 && compactNativeType(headerReturn) == "void";
  let erasedCast = "";
  match (in typeLine) {
    some(line) => {
      if (!requireContext) throw `native callback "${nativeType}" takes a type line only with a context`;
      signatures = try typedCallbackSignatures(declarations, types, nativeType, signatures, line, typeLineNames, contextName, erased);
      if (erased) erasedCast = bareNativeSpelling(nativeType);
    }
    none => {
      if (requireContext && erased) {
        throw `${name} erases its signature; state it with \`type (...) => ...;\` in the callback block`;
      }
    }
  }
  const nativeReturn = bareNativeSpelling(signatures.written[0]);
  let returnType = "";
  match (foreignEnumTypeIndex(declarations, nativeReturn)) {
    some(typeIndex) => {
      if (requireContext) returnType = declarations.types[typeIndex].qualifiedName.copyBytes(
        0,
        declarations.types[typeIndex].qualifiedName.byteLength
      );
    }
    none => {}
  }
  const resolvedReturn = Option<String>.some(bareNativeSpelling(signatures.resolved[0]));
  if (returnType.byteLength == 0) returnType = try scalarTypeNameWithCanonical(
    declarations,
    nativeReturn,
    resolvedReturn
  );
  let adapter = TextBuffer();
  adapter.append(nativeReturn);
  let parameterTypes = Array<String>();
  let contextIndex = signatures.written.length;
  let nativeParameterCount: usize = 0;
  let position: usize = 1;
  while (position < signatures.written.length) {
    const writtenSpelling = view signatures.written[position];
    if (writtenSpelling.byteLength == 0) {
      throw `native callback parameter has an empty C argument in "${nativeType}"`;
    }
    const written = bareNativeSpelling(writtenSpelling);
    const resolved = bareNativeSpelling(signatures.resolved[position]);
    const compactWritten = compactNativeType(written);
    const compactResolved = compactNativeType(resolved);
    if (requireContext && compactResolved == "void*") {
      if (contextIndex != signatures.written.length) {
        throw `native callback "${nativeType}" has more than one void context parameter`;
      }
      contextIndex = nativeParameterCount;
      adapter.append(`;c:${written}`);
      nativeParameterCount = nativeParameterCount + 1;
      position = position + 1;
      continue;
    }
    let zParameterType = "";
    let kind = "v";
    if (
      compactWritten == "constchar*"
      || compactWritten == "constsignedchar*"
      || compactWritten == "constunsignedchar*"
      || compactResolved == "constchar*"
    ) zParameterType = "cstring";
    if (zParameterType.byteLength == 0 && requireContext) {
      match (foreignEnumTypeIndex(declarations, written)) {
        some(typeIndex) => zParameterType = declarations.types[typeIndex].qualifiedName.copyBytes(
          0,
          declarations.types[typeIndex].qualifiedName.byteLength
        );
        none => {}
      }
    }
    // A registered handle arrives as a view; a type line can name one whose
    // spelling does not resolve to a struct pointer here.
    if (zParameterType.byteLength == 0 && requireContext) {
      const nonNull = nativeSpellingHasWord(writtenSpelling, "_Nonnull");
      const handleType = withoutLeadingConst(written);
      const handleCanonical = withoutLeadingConst(resolved);
      let handle = handleSourceTypeName(types, handleType, handleCanonical, !nonNull);
      let tested = false;
      if (position < signatures.named.length && signatures.named[position].byteLength > 0) {
        const typeName = view signatures.named[position];
        handle = nonNull ? copy typeName : `${typeName} | null`;
        match (handleTypeIndexByName(types, typeName)) {
          some(index) => tested = types[index].test.byteLength > 0;
          none => {}
        }
      }
      if (handle.byteLength > 0) {
        zParameterType = `view ${handle}`;
        // Capitals: the object is asked whether it is one.
        if (tested) kind = nonNull ? "N" : "P";
        else kind = nonNull ? "n" : "p";
      } else if (callbackPointerCandidate(resolved) && callbackPointerToRecord(declarations, written, resolved)) {
        throw `native callback "${nativeType}" passes "${written}", a pointer to a C record Z imports as a value; a callback receives a record pointer only when a contract makes the record a handle`;
      }
    }
    if (zParameterType.byteLength == 0) {
      const resolvedScalar = Option<String>.some(resolved.copyBytes(0, resolved.byteLength));
      const scalar = attempt scalarTypeNameWithCanonical(declarations, written, resolvedScalar);
      match (scalar) {
        success(typeName) => zParameterType = move typeName;
        failure(message) => {
          if (!requireContext || pointerStarCount(resolved) == 0) throw message;
          throw `native callback "${nativeType}" passes "${written}", which a Z callback cannot receive yet; a callback with a context takes scalars, enums, text, and pointers to opaque structs`;
        }
      }
    }
    adapter.append(`;${kind}:${written}`);
    parameterTypes.push(move zParameterType);
    nativeParameterCount = nativeParameterCount + 1;
    position = position + 1;
  }
  if (requireContext && contextIndex == signatures.written.length) {
    throw `native callback "${nativeType}" requires one void context parameter`;
  }
  let modes = Array<String>();
  let modeIndex: usize = 0;
  while (modeIndex < parameterTypes.length) {
    modes.push("value");
    modeIndex = modeIndex + 1;
  }
  const signature = ModuleFunctionSignature({
    asynchronous: false,
    executorAffinity: "",
    threadContract: thread == "any" ? "thread.any" : "",
    typeParameters: Array<String>(),
    typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
    parameterModes: modes,
    parameterTypes,
    viewParameter: Option<usize>.none,
    invalidatesParameters: Array<usize>(),
    invalidatesLifetimes: Array<String>(),
    returnType: returnType.copyBytes(0, returnType.byteLength),
    errorType: "",
  });
  // An erased header type takes the adapter through a cast: `=spelling;`.
  let adapterText = "";
  if (requireContext) {
    const finished = adapter.finish();
    adapterText = erasedCast.byteLength > 0 ? `=${erasedCast};${finished}` : finished.copyBytes(0, finished.byteLength);
  }
  return NativeCallbackShape({
    functionType: nativeFunctionTypeName(signature),
    contextIndex,
    nativeParameterCount,
    returnType,
    adapter: adapterText,
  });
}

// A C++ value type spelled by value, possibly `const`-qualified.
function foreignCxxValueTypeIndex(
  in declarations: RawForeignModuleDeclarations,
  in nativeType: String
): Option<usize> {
  let spelling = nativeType.copyBytes(0, nativeType.byteLength);
  while (spelling.byteLength > 0 && spelling.byteAt(spelling.byteLength - 1) == 32) {
    spelling = spelling.copyBytes(0, spelling.byteLength - 1);
  }
  if (stringStartsWith(spelling, "const ")) spelling = spelling.copyBytes(6, spelling.byteLength);
  const found = declarations.valueTypeIndices.get(spelling);
  return match (in found) {
    some(index) => Option.some(index);
    none => Option<usize>.none;
  };
}

// C++ chooses an overload again from the call Z writes, and one Z type stands
// for several C++ ones: `long` and `long long` are both `i64`, and an `i8`
// literal is written as an `int`. So a C++ call names each integer argument's
// type. Empty for `int`, which is what Z writes for an `i32`, and outside C++.
function exactCxxInteger(
  in declarations: RawForeignModuleDeclarations,
  in rawParameter: RawForeignParameter,
  in typeName: String
): String {
  if (!declarations.cPlusPlus) return "";
  if (!isIntegerTypeName(typeName) && typeName != "usize" && typeName != "isize") return "";
  let spelling = copy rawParameter.nativeType;
  match (in rawParameter.resolvedNativeType) {
    some(resolved) => spelling = copy resolved;
    none => match (in rawParameter.canonicalNativeType) {
      some(canonical) => spelling = copy canonical;
      none => {}
    }
  }
  if (stringStartsWith(spelling, "const ")) spelling = spelling.copyBytes(6, spelling.byteLength);
  return spelling == "int" ? "" : spelling;
}

// Windows calls text that ends in a zero `LPCWSTR` or `PCWSTR`. `LPCWCH` is the
// same C type, for text that may not end in one.
export function namesWideText(in nativeType: String): boolean {
  const name = withoutLeadingConst(nativeType);
  return name == "LPCWSTR" || name == "PCWSTR";
}

// Constant UTF-16 characters under any name. Only a contract line can say that
// they end in a zero when the name doesn't.
function pointsToWideText(in parameter: RawForeignParameter): boolean {
  const resolved = resolvedParameterType(parameter);
  return compactNativeType(resolved) == "constwchar_t*";
}

function isWideText(in parameter: RawForeignParameter): boolean {
  return namesWideText(parameter.nativeType) && pointsToWideText(parameter);
}

function wideTextParameter(in name: String, in capability: String): NativeForeignParameterContract {
  return NativeForeignParameterContract({
    name: copy name,
    capability: copy capability,
    abiMode: "value",
    typeName: "cstring",
    nullOnly: false,
    fixedValue: "",
    wideText: true,
  });
}

// A header parameter: a C++ `const T &` lends `T` (Z `in`); other spellings
// are values. Mutable and rvalue references are a later tier.
function foreignInferredParameter(
  in declarations: RawForeignModuleDeclarations,
  in types: Array<NativeForeignTypeContract>,
  in rawParameter: RawForeignParameter,
  parameterIndex: usize
): NativeForeignParameterContract throws String {
  let parameterName = `argument${parameterIndex}`;
  match (in rawParameter.name) {
    some(name) => parameterName = name.copyBytes(0, name.byteLength);
    none => {}
  }
  let spelling = rawParameter.nativeType.copyBytes(0, rawParameter.nativeType.byteLength);
  let capability = "value";
  if (spelling.byteLength > 0 && spelling.byteAt(spelling.byteLength - 1) == 38) {
    // As Stage 0's mapForeignType: `const T &` lends (in), `T &` mutates in
    // place (inout), `T &&` consumes a move-only value (move).
    let end = spelling.byteLength - 1;
    if (end > 0 && spelling.byteAt(end - 1) == 38) {
      capability = "move";
      end = end - 1;
    } else capability = stringStartsWith(spelling, "const ") ? "in" : "inout";
    while (end > 0 && spelling.byteAt(end - 1) == 32) {
      end = end - 1;
    }
    let start: usize = 0;
    if (capability != "move" && stringStartsWith(spelling, "const ")) start = 6;
    spelling = spelling.copyBytes(start, end);
  }
  const typeName = capability != "value"
    ? try foreignValueTypeName(declarations, types, spelling, Option<String>.none)
    : try foreignValueTypeName(declarations, types, spelling, rawParameter.canonicalNativeType);
  if (capability != "value") {
    // As Stage 0, only a named native type binds a reference.
    const referenced = match (normalizedForeignTypeIndex(types, typeName)) {
      some(index) => index;
      none => throw `native reference parameter "${rawParameter.nativeType}" does not name a native type`;
    };
    if (
      capability == "move"
      && (types[referenced].kind != "value" || !types[referenced].lifecycleMove || types[referenced].lifecycleCopy)
    ) throw `native rvalue reference parameter "${rawParameter.nativeType}" requires a move-only native value`;
  }
  // The ABI mode is what the call passes: a C++ reference binds the Z place
  // itself (no `&`). `in` lends (inValue); `inout` passes the place
  // (reference); `move` consumes it (value, so lowering emits std::move).
  let abiMode = "value";
  if (capability == "in") abiMode = "inValue";
  else if (capability == "inout") abiMode = "reference";
  let cxxType = bridgedArgumentType(rawParameter);
  if (cxxType.byteLength == 0 && capability == "value") cxxType = exactCxxInteger(declarations, rawParameter, typeName);
  return NativeForeignParameterContract({
    name: parameterName,
    capability,
    abiMode,
    typeName,
    nullOnly: false,
    fixedValue: "",
    cxxType,
  });
}

function normalizedCxxMembers(
  in declarations: RawForeignModuleDeclarations,
  in types: Array<NativeForeignTypeContract>,
  in declaration: RawForeignType
): Array<NativeForeignCxxMemberContract> {
  let members = Array<NativeForeignCxxMemberContract>();
  let memberIndex: usize = 0;
  while (memberIndex < declaration.memberCount) {
    const raw = view declarations.cxxMembers[declaration.memberStart + memberIndex];
    memberIndex = memberIndex + 1;
    let parameters = Array<NativeForeignParameterContract>();
    let representable = !raw.variadic;
    let parameterIndex: usize = 0;
    while (representable && parameterIndex < raw.parameterCount) {
      const outcome = attempt foreignInferredParameter(
        declarations,
        types,
        declarations.cxxMemberParameters[raw.parameterStart + parameterIndex],
        parameterIndex
      );
      match (outcome) {
        success(parameter) => parameters.push(parameter);
        failure(_) => representable = false;
      }
      parameterIndex = parameterIndex + 1;
    }
    if (!representable) continue;
    let returnType = "";
    if (raw.role == "constructor") {
      returnType = declaration.qualifiedName.copyBytes(0, declaration.qualifiedName.byteLength);
    } else {
      const mapped = attempt foreignValueTypeName(
        declarations,
        types,
        raw.returnNativeType,
        raw.returnCanonicalNativeType
      );
      match (mapped) {
        success(typeName) => returnType = typeName;
        failure(_) => continue;
      }
    }
    let executorAffinity = "";
    match (in raw.executorAffinity) {
      some(affinity) => executorAffinity = affinity == "main"
        ? "thread.main"
        : affinity.copyBytes(0, affinity.byteLength);
      none => {}
    }
    members.push(NativeForeignCxxMemberContract({
      role: raw.role.copyBytes(0, raw.role.byteLength),
      name: raw.name.copyBytes(0, raw.name.byteLength),
      nativeName: raw.nativeName.copyBytes(0, raw.nativeName.byteLength),
      returnType,
      parameters,
      receiverAccess: raw.receiverAccess.copyBytes(0, raw.receiverAccess.byteLength),
      executorAffinity,
    }));
  }
  let index: usize = 0;
  while (index < members.length) {
    let other: usize = 0;
    while (other < members.length) {
      if (
        other != index
        && members[other].role == members[index].role
        && members[other].name == members[index].name
      ) members[index].overloaded = true;
      other = other + 1;
    }
    index = index + 1;
  }
  return members;
}

function foreignValueTypeName(
  in declarations: RawForeignModuleDeclarations,
  in types: Array<NativeForeignTypeContract>,
  in nativeType: String,
  in canonicalNativeType: Option<String>
): String throws String {
  if (nativeType == "const char *") return "cstring";
  match (in canonicalNativeType) {
    some(typeName) => {
      if (typeName == "const char *") return "cstring";
    }
    none => {}
  }
  match (foreignObjCValueTypeName(declarations, nativeType)) {
    some(typeName) => return typeName;
    none => match (in canonicalNativeType) {
      some(typeName) => match (foreignObjCValueTypeName(
        declarations,
        typeName
      )) {
        some(objectTypeName) => return objectTypeName;
        none => {}
      }
      none => {}
    }
  }
  match (foreignEnumTypeIndex(declarations, nativeType)) {
    some(typeIndex) => return declarations.types[
      typeIndex
    ].qualifiedName.copyBytes(
      0,
      declarations.types[typeIndex].qualifiedName.byteLength
    );
    none => {}
  }
  let recordTypeIndex = declarations.types.length;
  match (foreignRecordTypeIndex(declarations, nativeType)) {
    some(typeIndex) => recordTypeIndex = typeIndex;
    none => match (in canonicalNativeType) {
      some(typeName) => match (foreignRecordTypeIndex(
        declarations,
        typeName
      )) {
        some(typeIndex) => recordTypeIndex = typeIndex;
        none => {}
      }
      none => {}
    }
  }
  if (recordTypeIndex < declarations.types.length) {
    const typeName = declarations.types[
      recordTypeIndex
    ].qualifiedName.copyBytes(
      0,
      declarations.types[recordTypeIndex].qualifiedName.byteLength
    );
    match (normalizedForeignTypeIndex(types, typeName)) {
      some(typeIndex) => {
        if (types[typeIndex].kind != "record") {
          throw "native Z declaration record value resolved to a non-record type";
        }
        if (types[typeIndex].viewOnly) {
          throw `native Z declaration record value ${typeName} contains hidden pointer fields and is view-only`;
        }
        return typeName;
      }
      none => throw `native Z declaration record value ${typeName} requires a scalar-field struct layout`;
    }
  }
  match (foreignCxxValueTypeIndex(declarations, nativeType)) {
    some(typeIndex) => {
      const typeName = view declarations.types[typeIndex].qualifiedName;
      match (normalizedForeignTypeIndex(types, typeName)) {
        some(_) => return typeName.copyBytes(0, typeName.byteLength);
        none => {}
      }
    }
    none => {}
  }
  return try scalarTypeNameWithCanonical(
    declarations,
    nativeType,
    canonicalNativeType
  );
}

function stringContainsBytes(
  in value: String,
  in candidate: String
): boolean {
  if (candidate.byteLength == 0) return true;
  if (candidate.byteLength > value.byteLength) return false;
  let start: usize = 0;
  while (start + candidate.byteLength <= value.byteLength) {
    let matches = true;
    let index: usize = 0;
    while (index < candidate.byteLength) {
      if (value.byteAt(start + index) != candidate.byteAt(index)) {
        matches = false;
        break;
      }
      index = index + 1;
    }
    if (matches) return true;
    start = start + 1;
  }
  return false;
}

function unqualifiedObjCNativeType(in nativeType: String): String {
  let output = TextBuffer();
  let index: usize = 0;
  while (index < nativeType.byteLength) {
    const byte = nativeType.byteAt(index);
    if (nativeIdentifierByte(byte)) {
      const start = index;
      while (index < nativeType.byteLength && nativeIdentifierByte(nativeType.byteAt(index))) {
        index = index + 1;
      }
      const word = nativeType.copyBytes(start, index);
      if (word != "_Nonnull" && word != "_Nullable" && word != "_Null_unspecified"
        && word != "__strong" && word != "__weak" && word != "__unsafe_unretained"
        && word != "__autoreleasing" && word != "NS_RETURNS_RETAINED" && word != "NS_RETURNS_NOT_RETAINED"
        && !stringStartsWith(word, "__bridge")) {
        output.append(word);
      }
    } else {
      if (byte > 32) output.appendAscii(byte);
      index = index + 1;
    }
  }
  return output.finish();
}

// How ARC takes a C type that is an object, such as `CFStringRef`: the word that
// the header reader puts before the class such a type resolves to. Any other
// type has none.
function bridgeWord(in canonicalNativeType: Option<String>): String {
  match (in canonicalNativeType) {
    some(resolved) => {
      if (!stringStartsWith(resolved, "__bridge")) return "";
      let end: usize = 0;
      while (end < resolved.byteLength && nativeIdentifierByte(resolved.byteAt(end))) {
        end = end + 1;
      }
      return resolved.copyBytes(0, end);
    }
    none => { return ""; }
  }
}

// What a call casts such an argument to.
function bridgedArgumentType(in parameter: RawForeignParameter): String {
  const word = bridgeWord(parameter.canonicalNativeType);
  return word.byteLength > 0 ? `${word} ${parameter.nativeType}` : "";
}

// How ARC takes the object that C hands back through this parameter, which the
// header reader puts after `__bridge_fills`. Any other parameter has none.
function filledBridge(in parameter: RawForeignParameter): String {
  if (bridgeWord(parameter.canonicalNativeType) != "__bridge_fills") return "";
  const resolved = optionalNativeType(parameter.canonicalNativeType);
  let end: usize = 15;
  while (end < resolved.byteLength && nativeIdentifierByte(resolved.byteAt(end))) {
    end = end + 1;
  }
  return resolved.copyBytes(15, end);
}

// The output for it. C may leave it null.
function filledParameter(
  in declarations: RawForeignModuleDeclarations,
  in types: Array<NativeForeignTypeContract>,
  in parameter: RawForeignParameter,
  in name: String,
  in bridge: String
): NativeForeignParameterContract throws String {
  const object = namedNativeType(parameter.nativeType);
  return NativeForeignParameterContract({
    name: copy name,
    capability: "out",
    abiMode: "out",
    typeName: try foreignValueTypeName(declarations, types, object, parameter.canonicalNativeType),
    nullOnly: false,
    fixedValue: "",
    cxxType: copy bridge,
    pointeeType: object,
  });
}

// Whether a function reports failure the way Cocoa's methods do: an error last,
// and false or null when it fails.
function reportsError(
  in overload: RawForeignOverload, in parameters: Array<NativeForeignParameterContract>, in returnType: String
): boolean {
  if (overload.variadic || parameters.length == 0) return false;
  if (parameters[parameters.length - 1].pointeeType != "CFErrorRef") return false;
  const native = view overload.returnNativeType;
  if (native == "Boolean" || native == "bool" || native == "_Bool") return true;
  const word = bridgeWord(overload.returnCanonicalNativeType);
  const present = nullableTargetType(returnType);
  return word.byteLength > 0 && present.byteLength > 0;
}

// The same, from a line of a `.zd`.
function declaredFilledParameter(
  in declarations: RawForeignModuleDeclarations,
  in types: Array<NativeForeignTypeContract>,
  in contract: RawForeignFunctionContract,
  in declared: RawForeignContractParameter,
  in parameter: RawForeignParameter
): NativeForeignParameterContract throws String {
  const object = namedNativeType(parameter.nativeType);
  if (declared.capability != "out" || !declared.nullable) {
    throw `"${contract.name}" hands back a ${object}, or null when it fails; write out ${declared.name}: _ | null`;
  }
  // shortcut: a call that also gives C a closure passes Z's own pointer, which ARC can't take an object from.
  if (contract.callbacks.length > 0) throw `"${contract.name}" can't take a callback and hand back a ${object} yet`;
  let bridge = filledBridge(parameter);
  if (bridge == "__bridge_unstated") {
    if (declared.ownership.byteLength == 0) {
      throw `"${contract.name}" hands back a ${object}, and the header doesn't say who releases it; write out ${declared.name}: _ | null { owned; } or { borrowed; }`;
    }
    bridge = declared.ownership == "owned" ? "__bridge_transfer" : "__bridge";
  } else if (declared.ownership.byteLength > 0) {
    const stated = bridge == "__bridge_transfer" ? "owned" : "borrowed";
    if (declared.ownership != stated) {
      throw `the header says that the ${object} from "${contract.name}" is ${stated}; remove ${declared.ownership};`;
    }
  }
  return try filledParameter(declarations, types, parameter, declared.name, bridge);
}

// `CFStringRef` in `CFStringRef _Nullable`, which a macro may come before.
function namedNativeType(in nativeType: String): String {
  let name = "";
  let start: usize = 0;
  while (start < nativeType.byteLength) {
    let end = start;
    while (end < nativeType.byteLength && nativeIdentifierByte(nativeType.byteAt(end))) {
      end = end + 1;
    }
    // Nullability starts with an underscore.
    if (end > start && nativeType.byteAt(start) != 95) name = nativeType.copyBytes(start, end);
    start = end + 1;
  }
  return name;
}

// Why a call to this function would release an object that Z releases itself,
// as `CFRelease` and `CGColorRetain` do, or an empty string.
function countsReferences(in declarations: RawForeignModuleDeclarations, in overload: RawForeignOverload): String {
  if (overload.parameterCount != 1) return "";
  const parameter = view declarations.parameters[overload.parameterStart];
  const word = bridgeWord(parameter.canonicalNativeType);
  if (word.byteLength == 0) return "";
  const name = copy overload.nativeName;
  const counts = stringEndsWith(name, "Retain") || stringEndsWith(name, "Release")
    || name == "CFAutorelease" || name == "CFMakeCollectable";
  if (!counts) return "";
  return `"${name}" can't be called: Z retains and releases a ${namedNativeType(parameter.nativeType)} itself`;
}

// `NSArray *` for `NSArray<NSString *> *`: what a collection holds is erased,
// as at run time and as a method's types are.
function withoutTypeArguments(in nativeType: String): String {
  let output = TextBuffer();
  let depth: usize = 0;
  let kept: usize = 0;
  let index: usize = 0;
  while (index < nativeType.byteLength) {
    const byte = nativeType.byteAt(index);
    if (byte == 60) {
      if (depth == 0) output.append(nativeType.copyBytes(kept, index));
      depth = depth + 1;
    } else if (byte == 62 && depth > 0) {
      depth = depth - 1;
      kept = index + 1;
    }
    index = index + 1;
  }
  if (depth == 0) output.append(nativeType.copyBytes(kept, nativeType.byteLength));
  return output.finish();
}

function foreignObjCValueTypeName(
  in declarations: RawForeignModuleDeclarations,
  in spelling: String
): Option<String> {
  const nativeType = withoutTypeArguments(spelling);
  const compact = unqualifiedObjCNativeType(nativeType);
  const nullable = stringContainsBytes(nativeType, "_Nullable") || stringContainsBytes(nativeType, "_Null_unspecified");
  if (compact == "id") {
    // `id<Protocol>` asks for more than any object.
    if (nativeType.byteLength != spelling.byteLength) return Option<String>.none;
    if (nullable) return Option.some(`${nativeObjCObjectTypeName} | null`);
    return Option.some(copy nativeObjCObjectTypeName);
  }
  let pointer: usize = 0;
  while (pointer < compact.byteLength && compact.byteAt(pointer) != 42) {
    pointer = pointer + 1;
  }
  if (pointer == 0 || pointer >= compact.byteLength) {
    return Option<String>.none;
  }
  const className = compact.copyBytes(0, pointer);
  const interfaceIndex = indexedForeignType(
    declarations.objectiveCInterfaceIndices,
    className,
    declarations.objectiveCInterfaces.length
  );
  if (interfaceIndex < declarations.objectiveCInterfaces.length) {
    // Exactly one object pointer; T** and unsupported suffixes are not values.
    if (pointer + 1 != compact.byteLength) return Option<String>.none;
    const typeName = declarations.objectiveCInterfaces[
      interfaceIndex
    ].exportName.copyBytes(
      0,
      declarations.objectiveCInterfaces[interfaceIndex].exportName.byteLength
    );
    if (nullable) {
      return Option.some(`${typeName} | null`);
    }
    return Option.some(typeName);
  }
  return Option<String>.none;
}

function foreignObjCValueTypeNameWithCanonical(
  in declarations: RawForeignModuleDeclarations,
  in nativeType: String,
  in canonicalNativeType: Option<String>
): Option<String> {
  match (foreignObjCValueTypeName(declarations, nativeType)) {
    some(typeName) => return Option.some(typeName);
    none => {}
  }
  return match (in canonicalNativeType) {
    some(typeName) => foreignObjCValueTypeName(declarations, typeName);
    none => Option<String>.none;
  };
}

function statusScalarTypeName(
  in declarations: RawForeignModuleDeclarations,
  in nativeType: String,
  in canonicalNativeType: Option<String>
): String throws String {
  match (foreignEnumTypeIndex(declarations, nativeType)) {
    some(index) => {
      if (!isIntegerTypeName(declarations.types[index].underlyingType)) {
        throw "native status enum has an unsupported underlying type";
      }
      return declarations.types[index].underlyingType.copyBytes(
        0,
        declarations.types[index].underlyingType.byteLength
      );
    }
    none => return try scalarTypeNameWithCanonical(declarations, nativeType, canonicalNativeType);
  }
}

function isIntegerTypeName(in typeName: String): boolean {
  return typeName == "i8"
    || typeName == "u8"
    || typeName == "i16"
    || typeName == "u16"
    || typeName == "i32"
    || typeName == "u32"
    || typeName == "i64"
    || typeName == "u64";
}

function normalizedForeignType(
  in declaration: RawForeignType,
  in resourceRelease: String,
  fields: Array<NativeForeignFieldContract>,
  viewOnly: boolean,
  in contracts: RawForeignContractSet
): NativeForeignTypeContract {
  let canonicalNativeName = declaration.nativeName.copyBytes(
    0,
    declaration.nativeName.byteLength
  );
  match (in declaration.canonicalNativeName) {
    some(name) => canonicalNativeName = name.copyBytes(0, name.byteLength);
    none => {}
  }
  let executorAffinity = "";
  for (const contract of contracts.types) {
    if (
      contract.executorAffinity.byteLength > 0
      && (
        contract.name == declaration.exportName
        || contract.name == declaration.qualifiedName
        || contract.name == declaration.nativeName
        || contract.name == canonicalNativeName
      )
    ) executorAffinity = contract.executorAffinity.copyBytes(
      0,
      contract.executorAffinity.byteLength
    );
  }
  return NativeForeignTypeContract({
    kind: declaration.kind.copyBytes(0, declaration.kind.byteLength),
    name: declaration.qualifiedName.copyBytes(
      0,
      declaration.qualifiedName.byteLength
    ),
    nativeName: declaration.nativeName.copyBytes(
      0,
      declaration.nativeName.byteLength
    ),
    canonicalNativeName,
    underlyingType: declaration.underlyingType.copyBytes(
      0,
      declaration.underlyingType.byteLength
    ),
    flags: declaration.flags,
    layout: declaration.layout.copyBytes(
      0,
      declaration.layout.byteLength
    ),
    resourceRelease: resourceRelease.copyBytes(
      0,
      resourceRelease.byteLength
    ),
    fields,
    viewOnly,
    discriminantMember: "",
    variants: Array<NativeForeignUnionVariant>(),
    fallback: "",
    executorAffinity,
  });
}

function rawForeignCanonicalRecordName(in declaration: RawForeignType): String {
  match (in declaration.canonicalNativeName) {
    some(name) => return name.copyBytes(0, name.byteLength);
    none => return declaration.nativeName.copyBytes(
      0,
      declaration.nativeName.byteLength
    );
  }
}

function resourceContractIndex(
  in contracts: RawForeignContractSet,
  in declaration: RawForeignType
): Option<usize> throws String {
  if (declaration.kind != "record") return Option<usize>.none;
  const canonicalName = rawForeignCanonicalRecordName(declaration);
  let found = contracts.types.length;
  let index: usize = 0;
  while (index < contracts.types.length) {
    if (
      contracts.types[index].discriminantMember.byteLength > 0
      || contracts.types[index].release.byteLength == 0
      || contracts.types[index].share.byteLength > 0
    ) {
      index = index + 1;
      continue;
    }
    const name = view contracts.types[index].name;
    if (
      name == declaration.exportName
      || name == declaration.qualifiedName
      || name == declaration.nativeName
      || name == canonicalName
    ) {
      if (found < contracts.types.length && found != index) {
        throw `foreign aliases for canonical C record "${canonicalName}" declare conflicting resource facts`;
      }
      found = index;
    }
    index = index + 1;
  }
  if (found < contracts.types.length) return Option.some(found);
  return Option<usize>.none;
}

function resourceReleaseForType(
  in contracts: RawForeignContractSet,
  in declaration: RawForeignType
): String throws String {
  const contractIndex = try resourceContractIndex(contracts, declaration);
  match (contractIndex) {
    some(index) => return contracts.types[index].release.copyBytes(
      0,
      contracts.types[index].release.byteLength
    );
    none => return "";
  }
}

function appendRepresentableForeignField(
  in declarations: RawForeignModuleDeclarations,
  in types: Array<NativeForeignTypeContract>,
  in rawFieldName: String,
  in rawFieldType: String,
  inout fields: Array<NativeForeignFieldContract>
): boolean {
  match (foreignEnumTypeIndex(declarations, rawFieldType)) {
    some(typeIndex) => {
      fields.push(NativeForeignFieldContract({
        name: rawFieldName.copyBytes(0, rawFieldName.byteLength),
        typeName: declarations.types[typeIndex].qualifiedName.copyBytes(
          0,
          declarations.types[typeIndex].qualifiedName.byteLength
        ),
        lifetime: "",
      }));
      return true;
    }
    none => {}
  }
  const fieldType = attempt scalarTypeNameWithCanonical(
    declarations,
    rawFieldType,
    Option<String>.none
  );
  match (fieldType) {
    success(typeName) => {
      fields.push(NativeForeignFieldContract({
        name: rawFieldName.copyBytes(0, rawFieldName.byteLength),
        typeName,
        lifetime: "",
      }));
      return true;
    }
    failure(_) => {}
  }
  let nestedTypeIndex = declarations.types.length;
  match (foreignRecordTypeIndex(declarations, rawFieldType)) {
    some(typeIndex) => nestedTypeIndex = typeIndex;
    none => {}
  }
  if (nestedTypeIndex >= declarations.types.length) return false;
  const nestedName = view declarations.types[nestedTypeIndex].qualifiedName;
  match (normalizedForeignTypeIndex(types, nestedName)) {
    some(typeIndex) => {
      if (types[typeIndex].kind != "record") return false;
      fields.push(NativeForeignFieldContract({
        name: rawFieldName.copyBytes(0, rawFieldName.byteLength),
        typeName: nestedName.copyBytes(0, nestedName.byteLength),
        lifetime: "",
      }));
      return true;
    }
    none => return false;
  }
}

function findRawFunction(
  in declarations: RawForeignModuleDeclarations,
  in name: String
): usize throws String {
  let index: usize = 0;
  while (index < declarations.functions.length) {
    if (declarations.functions[index].qualifiedName == name) return index;
    index = index + 1;
  }
  throw `Z declaration names unknown foreign function "${name}"`;
}

function rawObjCMethodContractExists(
  in declarations: RawForeignModuleDeclarations,
  in contract: RawForeignFunctionContract
): boolean {
  for (const interface_ of declarations.objectiveCInterfaces) {
    let methodOffset: usize = 0;
    while (methodOffset < interface_.methodCount) {
      const method = view declarations.objectiveCMethods[
        interface_.methodStart + methodOffset
      ];
      if (
        contract.name == `${interface_.exportName}.${method.baseName}`
        && contract.parameters.length == method.parameterCount
      ) return true;
      methodOffset = methodOffset + 1;
    }
  }
  return false;
}

// Whether the header can be asked for the kind of a C type without a class.
function hasTypeIdFunction(in declarations: RawForeignModuleDeclarations, in className: String): boolean {
  const name = typeIdFunction(className);
  if (name.byteLength == 0) return false;
  for (const overload of declarations.overloads) {
    if (overload.nativeName == name) return true;
  }
  return false;
}

// Whether a function of the header takes or returns this C type as an object.
function bridgesType(in declarations: RawForeignModuleDeclarations, in name: String): boolean {
  for (const overload of declarations.overloads) {
    const word = bridgeWord(overload.returnCanonicalNativeType);
    if (word.byteLength > 0 && namedNativeType(overload.returnNativeType) == name) return true;
  }
  for (const parameter of declarations.parameters) {
    const word = bridgeWord(parameter.canonicalNativeType);
    if (word.byteLength > 0 && namedNativeType(parameter.nativeType) == name) return true;
  }
  return false;
}

// A lifecycle contract names either a C record (a value resource released by
// a C function) or a C++ value type, whose facts the producer already checked
// against the header, as Stage 0's collectNamedTypes.
function validateValueLifecycleContracts(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  inout place: ContractPlace
): void throws String {
  for (const contract of contracts.types) {
    place = ContractPlace({ line: contract.line, column: contract.column });
    const managed = contract.copyable || contract.movable || contract.deinitDeclared
      || contract.share.byteLength > 0 || contract.parent.byteLength > 0;
    if (managed && bridgesType(declarations, contract.name)) {
      throw `"${contract.name}" is an Objective-C object, which Z retains and releases itself; remove this declaration`;
    }
    if (!contract.copyable && !contract.movable && !contract.deinitDeclared) {
      const threaded = contract.threadShare || contract.threadTransfer || contract.threadDeinit;
      if ((threaded || contract.executorAffinity.byteLength > 0)
        && contract.share.byteLength == 0 && !declaresForeignType(declarations, contract.name)) {
        throw `declaration names unknown foreign type "${contract.name}"`;
      }
      if (threaded && !declaresObjCClass(declarations, contract.name)) {
        throw `foreign value type "${contract.name}" must declare deterministic deinit`;
      }
      continue;
    }
    // A shared handle is a pointer identity; collectSharedHandleTypes checks it.
    if (contract.share.byteLength > 0) continue;
    let record = false;
    let value = false;
    for (const declaration of declarations.types) {
      if (
        contract.name != declaration.exportName
        && contract.name != declaration.qualifiedName
        && contract.name != declaration.nativeName
        && contract.name != rawForeignCanonicalRecordName(declaration)
      ) continue;
      if (declaration.kind == "record") record = true;
      if (declaration.kind == "value") value = true;
    }
    if (record && (contract.copyable || !contract.movable || contract.release.byteLength == 0)) {
      throw `C value resource "${contract.name}" must declare \`move;\` and \`deinit <release function>;\` without \`copy;\``;
    }
    if (!record && !value) {
      throw `declaration names unknown foreign value type "${contract.name}"`;
    }
  }
}

function validateResourceContracts(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  in types: Array<NativeForeignTypeContract>,
  inout place: ContractPlace
): void throws String {
  let contractIndex: usize = 0;
  while (contractIndex < contracts.types.length) {
    place = ContractPlace({
      line: contracts.types[contractIndex].line,
      column: contracts.types[contractIndex].column,
    });
    if (
      contracts.types[contractIndex].discriminantMember.byteLength > 0
      || contracts.types[contractIndex].release.byteLength == 0
      || contracts.types[contractIndex].share.byteLength > 0
    ) {
      contractIndex = contractIndex + 1;
      continue;
    }
    let declarationIndex = declarations.types.length;
    let index: usize = 0;
    while (index < declarations.types.length) {
      const matchingContract = try resourceContractIndex(
        contracts,
        declarations.types[index]
      );
      match (matchingContract) {
        some(found) => {
          if (found == contractIndex) {
            declarationIndex = index;
            break;
          }
        }
        none => {}
      }
      index = index + 1;
    }
    if (declarationIndex >= declarations.types.length) {
      throw `declaration names unknown foreign value type "${contracts.types[contractIndex].name}"`;
    }
    const declaration = view declarations.types[declarationIndex];
    if (declaration.layout != "struct") {
      throw `native value-resource contract "${contracts.types[contractIndex].name}" requires a C struct`;
    }
    let normalized = false;
    for (const type of types) {
      if (
        type.resourceRelease == contracts.types[contractIndex].release
        && rawForeignCanonicalRecordName(declaration)
          == rawForeignCanonicalRecordNameByNativeName(
            declarations,
            type.nativeName
          )
      ) normalized = true;
    }
    if (!normalized) {
      throw `native value-resource contract "${contracts.types[contractIndex].name}" could not preserve its C struct layout`;
    }
    const releaseIndex = try findRawFunction(
      declarations,
      contracts.types[contractIndex].release
    );
    if (declarations.functions[releaseIndex].overloadCount != 1) {
      throw `native value-resource deinit "${contracts.types[contractIndex].release}" requires exactly one C overload`;
    }
    const overload = view declarations.overloads[
      declarations.functions[releaseIndex].overloadStart
    ];
    if (overload.parameterCount != 1 || overload.returnNativeType != "void") {
      throw `native value-resource deinit "${contracts.types[contractIndex].release}" must take one record value and return void`;
    }
    const parameter = view declarations.parameters[overload.parameterStart];
    let parameterRecord = declarations.types.length;
    match (foreignRecordTypeIndex(declarations, parameter.nativeType)) {
      some(typeIndex) => parameterRecord = typeIndex;
      none => match (in parameter.canonicalNativeType) {
        some(canonical) => match (foreignRecordTypeIndex(
          declarations,
          canonical
        )) {
          some(typeIndex) => parameterRecord = typeIndex;
          none => {}
        }
        none => {}
      }
    }
    if (
      parameterRecord >= declarations.types.length
      || rawForeignCanonicalRecordName(declarations.types[parameterRecord])
        != rawForeignCanonicalRecordName(declaration)
    ) {
      throw `native value-resource deinit "${contracts.types[contractIndex].release}" consumes a different C record`;
    }
    contractIndex = contractIndex + 1;
  }
}

function rawForeignCanonicalRecordNameByNativeName(
  in declarations: RawForeignModuleDeclarations,
  in nativeName: String
): String {
  for (const declaration of declarations.types) {
    if (declaration.nativeName == nativeName) {
      return rawForeignCanonicalRecordName(declaration);
    }
  }
  return nativeName.copyBytes(0, nativeName.byteLength);
}

// Pointer depth through typedefs: CFAllocatorRef is one pointer.
function canonicalPointerDepth(
  in nativeType: String,
  in canonicalNativeType: Option<String>
): usize {
  match (in canonicalNativeType) {
    some(canonical) => return pointerStarCount(canonical);
    none => return pointerStarCount(nativeType);
  }
}

function pointerStarCount(in nativeType: String): usize {
  let count: usize = 0;
  let index: usize = 0;
  while (index < nativeType.byteLength) {
    if (nativeType.byteAt(index) == 42) count = count + 1;
    index = index + 1;
  }
  return count;
}

function removeTrailingPointer(in nativeType: String): String throws String {
  let end = nativeType.byteLength;
  while (end > 0 && nativeType.byteAt(end - 1) == 32) {
    end = end - 1;
  }
  if (end == 0 || nativeType.byteAt(end - 1) != 42) {
    throw `native handle type ${nativeType} is not a pointer`;
  }
  end = end - 1;
  while (end > 0 && nativeType.byteAt(end - 1) == 32) {
    end = end - 1;
  }
  return nativeType.copyBytes(0, end);
}

struct NativeScalarPointerShape {
  typeName: String;
  constant: boolean;
}

function scalarPointerShape(
  in declarations: RawForeignModuleDeclarations,
  in nativeType: String
): Option<NativeScalarPointerShape> {
  if (pointerStarCount(nativeType) != 1) {
    return Option<NativeScalarPointerShape>.none;
  }
  const pointeeOutcome = attempt removeTrailingPointer(nativeType);
  let pointee = "";
  match (pointeeOutcome) {
    success(value) => pointee = move value;
    failure(_) => return Option<NativeScalarPointerShape>.none;
  }
  let stripped = TextBuffer();
  let constant = false;
  let wroteWord = false;
  let index: usize = 0;
  while (index < pointee.byteLength) {
    while (index < pointee.byteLength && pointee.byteAt(index) == 32) {
      index = index + 1;
    }
    if (index >= pointee.byteLength) break;
    const start = index;
    while (index < pointee.byteLength && pointee.byteAt(index) != 32) {
      index = index + 1;
    }
    const word = pointee.copyBytes(start, index);
    if (word == "const") {
      constant = true;
      continue;
    }
    if (
      word == "volatile"
      || word == "restrict"
      || word == "_Atomic"
    ) continue;
    if (wroteWord) stripped.append(" ");
    stripped.append(word);
    wroteWord = true;
  }
  const strippedName = stripped.finish();
  const scalar = attempt scalarTypeNameWithCanonical(
    declarations,
    strippedName,
    Option<String>.none
  );
  match (scalar) {
    success(typeName) => return Option.some(NativeScalarPointerShape({
      typeName,
      constant,
    }));
    failure(_) => return Option<NativeScalarPointerShape>.none;
  }
}

// C's `long` and `long long` are as wide as one of Z's integers, but which one
// is Z's own C type depends on the platform, and C can't write one through a
// pointer to the other. So a call always gives C a number of the type named
// here. Empty for every other type.
// A name of the header's own is used as it stands: the system that compiles
// the C may define it another way than the one that read the header.
function distinctPointeeType(in native: RawForeignParameter, in typeName: String, cxx: boolean): String {
  if (typeName != "i32" && typeName != "u32" && typeName != "i64" && typeName != "u64") return "";
  const written = pointedNumber(native.nativeType);
  if (written == "int32_t" || written == "uint32_t" || written == "int64_t" || written == "uint64_t") return "";
  if (!cxx) {
    if (isHeaderTypeName(written)) return written;
    if (isHeaderTypeName(native.nativeType)) return `__typeof__(*(${native.nativeType})0)`;
  }
  const resolved = callbackRawResolvedType(native);
  const number = pointedNumber(resolved);
  return number == "long" || number == "unsigned long" || number == "long long" || number == "unsigned long long"
    ? number
    : "";
}

// One name, and not one of C's own number types.
function isHeaderTypeName(in text: String): boolean {
  if (text == "int" || text == "unsigned" || text == "signed" || text == "long" || text == "short" || text == "char") {
    return false;
  }
  let index: usize = 0;
  while (index < text.byteLength) {
    const byte = text.byteAt(index);
    const letter = (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122) || byte == 95;
    const digit = byte >= 48 && byte <= 57;
    if (!letter && !digit) return false;
    index = index + 1;
  }
  return text.byteLength > 0;
}

function pointedNumber(in pointer: String): String {
  const pointee = match (attempt removeTrailingPointer(pointer)) {
    success(found) => found;
    failure(_) => "";
  };
  return withoutLeadingConst(pointee);
}

function resolvedScalarPointerShape(
  in declarations: RawForeignModuleDeclarations,
  in nativeType: String,
  in canonicalNativeType: Option<String>
): Option<NativeScalarPointerShape> {
  const direct = scalarPointerShape(declarations, nativeType);
  match (direct) {
    some(shape) => return Option.some(move shape);
    none => {}
  }
  match (in canonicalNativeType) {
    some(canonical) => return scalarPointerShape(declarations, canonical);
    none => return Option<NativeScalarPointerShape>.none;
  }
}

function opaqueHandleName(in pointerType: String): String throws String {
  let end = pointerType.byteLength;
  while (end > 0 && pointerType.byteAt(end - 1) == 32) {
    end = end - 1;
  }
  if (end == 0 || pointerType.byteAt(end - 1) != 42) {
    throw `native handle type ${pointerType} is not a pointer`;
  }
  end = end - 1;
  while (end > 0 && pointerType.byteAt(end - 1) == 32) {
    end = end - 1;
  }
  const wordEnd = end;
  while (end > 0) {
    if (!nativeIdentifierByte(pointerType.byteAt(end - 1))) break;
    end = end - 1;
  }
  if (end == wordEnd) {
    throw `native handle type ${pointerType} has no source-nameable pointee`;
  }
  return pointerType.copyBytes(end, wordEnd);
}

function optionalNativeType(in value: Option<String>): String {
  match (in value) {
    some(text) => return text.copyBytes(0, text.byteLength);
    none => return "";
  }
}

// The canonical pointer behind a handle typedef such as CFStringRef
// (`const struct __CFString *`), or "" when the spelling is not one. The
// typedef spelling stays the handle's Z name and its C spelling.
function typedefHandleCanonical(
  in nativeType: String,
  in canonicalNativeType: String
): String {
  if (pointerStarCount(nativeType) != 0) return "";
  if (pointerStarCount(canonicalNativeType) != 1) return "";
  if (
    !stringStartsWith(canonicalNativeType, "struct ")
    && !stringStartsWith(canonicalNativeType, "const struct ")
  ) return "";
  return canonicalNativeType.copyBytes(0, canonicalNativeType.byteLength);
}

// A typedef of an untyped pointer, such as CFTypeRef (`const void *`) or
// Windows' HINTERNET. A type block, or a function that names its release, makes
// one a handle, and only that spelling names it: any other `void *` is
// something else.
function untypedHandleTypedef(in nativeType: String, in canonicalNativeType: String): boolean {
  return pointerStarCount(nativeType) == 0
    && (canonicalNativeType == "const void *" || canonicalNativeType == "void *");
}

// Spellings name one handle when they share a C type: `thing_ref` and
// `struct thing *` after `typedef struct thing *thing_ref`.
function normalizedHandleTypeIndex(
  in types: Array<NativeForeignTypeContract>,
  in nativeType: String,
  in canonicalNativeType: String
): Option<usize> {
  let index: usize = 0;
  while (index < types.length) {
    if (types[index].kind == "handle") {
      const canonical = view types[index].canonicalNativeName;
      if (
        types[index].nativeName == nativeType
        || (canonical.byteLength > 0 && canonical == nativeType)
        || (
          canonicalNativeType.byteLength > 0
          && (
            types[index].nativeName == canonicalNativeType
            || canonical == canonicalNativeType
          )
        )
      ) return Option.some(index);
    }
    index = index + 1;
  }
  return Option<usize>.none;
}

function handleSourceTypeName(
  in types: Array<NativeForeignTypeContract>,
  in nativeType: String,
  in canonicalNativeType: String,
  nullable: boolean
): String {
  match (normalizedHandleTypeIndex(types, nativeType, canonicalNativeType)) {
    some(index) => {
      const name = types[index].name.copyBytes(
        0,
        types[index].name.byteLength
      );
      if (nullable) return `${name} | null`;
      return name;
    }
    none => return "";
  }
}

function validateHandleRelease(
  in declarations: RawForeignModuleDeclarations,
  in nativeType: String,
  in canonicalNativeType: String,
  in release: String,
  in role: String
): void throws String {
  const releaseIndex = try findRawFunction(declarations, release);
  if (declarations.functions[releaseIndex].overloadCount != 1) {
    throw `native handle ${role} "${release}" requires exactly one C overload`;
  }
  const overload = view declarations.overloads[
    declarations.functions[releaseIndex].overloadStart
  ];
  // C handle closers frequently return a status (sqlite3_close is the
  // canonical example). Cleanup still consumes the handle; Z deliberately
  // discards that status on an implicit deinit path. Stage 0 validates the
  // consumed pointer identity without requiring a void return, so native
  // metadata must preserve the same contract.
  if (overload.parameterCount == 0 || (overload.parameterCount != 1 && role != "deinit")) {
    throw `native handle ${role} "${release}" must take one pointer value`;
  }
  const parameter = view declarations.parameters[overload.parameterStart];
  const parameterCanonical = optionalNativeType(parameter.canonicalNativeType);
  let matches = parameter.nativeType == nativeType
    || parameterCanonical == nativeType
    || (
      canonicalNativeType.byteLength > 0
      && (
        parameter.nativeType == canonicalNativeType
        || parameterCanonical == canonicalNativeType
      )
    );
  // An untyped release such as CFRelease(CFTypeRef) or free(void *) takes
  // any handle C converts implicitly: `void *` drops no const.
  let released = parameter.nativeType.copyBytes(0, parameter.nativeType.byteLength);
  if (parameterCanonical.byteLength > 0) {
    released = parameterCanonical.copyBytes(0, parameterCanonical.byteLength);
  }
  let handleType = nativeType.copyBytes(0, nativeType.byteLength);
  if (canonicalNativeType.byteLength > 0) {
    handleType = canonicalNativeType.copyBytes(0, canonicalNativeType.byteLength);
  }
  if (released == "const void *") matches = true;
  if (released == "void *" && !stringStartsWith(handleType, "const ")) {
    matches = true;
  }
  if (!matches) {
    throw `native handle ${role} "${release}" consumes ${parameter.nativeType}, expected ${nativeType}`;
  }
}

// A release whose parameter has the handle's own type looks like any function
// that reads the handle, so the contract states that it consumes it.
function validateReleaseConsumes(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  in producer: String,
  in nativeType: String,
  in release: String,
  returned: boolean
): void throws String {
  const releaseIndex = try findRawFunction(declarations, release);
  const overload = view declarations.overloads[declarations.functions[releaseIndex].overloadStart];
  const parameter = view declarations.parameters[overload.parameterStart];
  const canonical = optionalNativeType(parameter.canonicalNativeType);
  const released = canonical.byteLength > 0 ? bareNativeSpelling(canonical) : bareNativeSpelling(parameter.nativeType);
  const untyped = released == "void *" || released == "const void *";
  let declared = false;
  for (const contract of contracts.functions) {
    if (contract.name != release || contract.parameters.length == 0) continue;
    if (contract.parameters[0].capability == "move") return;
    declared = true;
  }
  // Z code can't call these without a declaration.
  if (!declared && (untyped || !returned)) return;
  if (untyped && parameter.nativeType != nativeType) return;
  throw `"${producer}" releases its result with "${release}", which must consume one ${bareNativeSpelling(nativeType)}; declare its parameter \`move\` to state that it does: ${releaseDeclaration(declarations, release)}`;
}

// What a release takes after the handle, as Windows'
// `BCryptCloseAlgorithmProvider(handle, 0)` does. Z runs it with no caller to
// ask, so its declaration fixes every one.
function fixedReleaseArguments(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  in release: String
): String throws String {
  const releaseIndex = try findRawFunction(declarations, release);
  const overload = view declarations.overloads[declarations.functions[releaseIndex].overloadStart];
  let arguments = "";
  let index: usize = 1;
  while (index < overload.parameterCount) {
    let value = "";
    for (const contract of contracts.functions) {
      if (contract.name != release || index >= contract.parameters.length) continue;
      if (contract.parameters[index].fixedValue.byteLength == 0) continue;
      value = try fixedArgument(contract.parameters[index], declarations, overload.parameterStart + index);
    }
    if (value.byteLength == 0) {
      throw `native handle deinit "${release}" takes ${overload.parameterCount} arguments; Z passes the handle first, so fix each other one: ${releaseDeclaration(declarations, release)}`;
    }
    arguments = `${arguments}, ${value}`;
    index = index + 1;
  }
  return arguments;
}

// The line that declares `release` as consuming the handle.
function releaseDeclaration(in declarations: RawForeignModuleDeclarations, in release: String): String {
  let parameters = "";
  for (const function_ of declarations.functions) {
    if (function_.qualifiedName != release) continue;
    const overload = view declarations.overloads[function_.overloadStart];
    let index: usize = 0;
    while (index < overload.parameterCount) {
      const name = match (in declarations.parameters[overload.parameterStart + index].name) {
        some(written) => copy written;
        none => index == 0 ? "handle" : `argument${index}`;
      };
      if (index == 0) parameters = `move ${name}: _`;
      else parameters = `${parameters}, ${name}: _ { fixed 0; }`;
      index = index + 1;
    }
  }
  return `export function ${release}(${parameters}): _;`;
}

function appendOwnedHandleType(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  in nativeType: String,
  in canonicalNativeType: String,
  in release: String,
  inout types: Array<NativeForeignTypeContract>
): void throws String {
  if (stringStartsWith(canonicalNativeType, "__bridge")) {
    const object = namedNativeType(nativeType);
    throw `a ${object} is an Objective-C object, which Z releases itself; remove deinit ${release}`;
  }
  const typedefCanonical = typedefHandleCanonical(nativeType, canonicalNativeType);
  if (
    pointerStarCount(nativeType) != 1
    && typedefCanonical.byteLength == 0
    && !untypedHandleTypedef(nativeType, canonicalNativeType)
  ) {
    throw `owned native handle ${nativeType} requires a pointer to a C struct`;
  }
  let known = types.length;
  match (normalizedHandleTypeIndex(types, nativeType, canonicalNativeType)) {
    some(index) => {
      if (types[index].resourceRelease == release) return;
      // A COM method that only borrows the handle recorded it first.
      const borrowed = types[index].resourceRelease.byteLength == 0
        && types[index].resourceShare.byteLength == 0
        && types[index].parent.byteLength == 0;
      if (!borrowed) throw `native handle ${nativeType} has conflicting cleanup functions`;
      known = index;
    }
    none => {}
  }
  try validateHandleRelease(declarations, nativeType, canonicalNativeType, release, "deinit");
  const arguments = try fixedReleaseArguments(contracts, declarations, release);
  if (known < types.length) {
    types[known].resourceRelease = copy release;
    types[known].releaseArguments = arguments;
    return;
  }
  try recordHandleType(nativeType, canonicalNativeType, release, arguments, inout types);
}

function recordHandleType(
  in nativeType: String,
  in canonicalNativeType: String,
  in release: String,
  in releaseArguments: String,
  inout types: Array<NativeForeignTypeContract>
): void throws String {
  const typedefCanonical = typedefHandleCanonical(nativeType, canonicalNativeType);
  let name = nativeType.copyBytes(0, nativeType.byteLength);
  if (typedefCanonical.byteLength == 0 && !untypedHandleTypedef(nativeType, canonicalNativeType)) {
    name = try opaqueHandleName(nativeType);
  }
  let replaceIndex = types.length;
  let typeIndex: usize = 0;
  while (typeIndex < types.length) {
    if (types[typeIndex].name == name && types[typeIndex].kind == "record") {
      replaceIndex = typeIndex;
      break;
    }
    typeIndex = typeIndex + 1;
  }
  const handle = NativeForeignTypeContract({
    kind: "handle",
    name: name.copyBytes(0, name.byteLength),
    nativeName: nativeType.copyBytes(0, nativeType.byteLength),
    canonicalNativeName: typedefCanonical,
    text: isTextPointer(nativeType) || isTextPointer(canonicalNativeType),
    underlyingType: "",
    layout: "opaque",
    releaseArguments: copy releaseArguments,
    resourceRelease: release.copyBytes(0, release.byteLength),
    fields: Array<NativeForeignFieldContract>(),
    viewOnly: false,
    discriminantMember: "",
    variants: Array<NativeForeignUnionVariant>(),
    fallback: "",
  });
  if (replaceIndex < types.length) types[replaceIndex] = move handle;
  else types.push(move handle);
}

// The C spelling that names a shared type's handle: `T *` for a struct type
// `T`, or the typedef `T` itself when it is a pointer to a struct.
function sharedHandleSpelling(
  in name: String,
  in nativeType: String,
  in canonicalNativeType: String
): boolean {
  if (nativeType == `${name} *`) return true;
  if (nativeType != name) return false;
  const typedefCanonical = typedefHandleCanonical(nativeType, canonicalNativeType);
  return typedefCanonical.byteLength > 0 || untypedHandleTypedef(nativeType, canonicalNativeType);
}

// How the header's functions write the pointer named `name`. False when none
// takes or returns one.
function findHandleSpelling(
  in declarations: RawForeignModuleDeclarations,
  in name: String,
  inout nativeType: String,
  inout canonicalNativeType: String
): boolean {
  for (const overload of declarations.overloads) {
    const canonical = optionalNativeType(overload.returnCanonicalNativeType);
    if (sharedHandleSpelling(name, overload.returnNativeType, canonical)) {
      nativeType = overload.returnNativeType.copyBytes(0, overload.returnNativeType.byteLength);
      canonicalNativeType = canonical;
      return true;
    }
  }
  for (const parameter of declarations.parameters) {
    const canonical = optionalNativeType(parameter.canonicalNativeType);
    if (sharedHandleSpelling(name, parameter.nativeType, canonical)) {
      nativeType = parameter.nativeType.copyBytes(0, parameter.nativeType.byteLength);
      canonicalNativeType = canonical;
      return true;
    }
  }
  // Every function may only look at one.
  for (const parameter of declarations.parameters) {
    const spelling = withoutLeadingConst(parameter.nativeType);
    const written = optionalNativeType(parameter.canonicalNativeType);
    const canonical = withoutLeadingConst(written);
    if (sharedHandleSpelling(name, spelling, canonical)) {
      nativeType = copy spelling;
      canonicalNativeType = copy canonical;
      return true;
    }
  }
  return false;
}

// A child no function takes or returns by its own name, which a header still
// declares: every GTK constructor returns a GtkWidget, and nothing takes a
// GtkSeparator.
function findDeclaredHandleSpelling(
  in declarations: RawForeignModuleDeclarations,
  in name: String,
  inout nativeType: String,
  inout canonicalNativeType: String
): boolean {
  if (findHandleSpelling(declarations, name, inout nativeType, inout canonicalNativeType)) return true;
  const index = match (foreignRecordTypeIndex(declarations, name)) {
    some(found) => found;
    none => return false;
  };
  if (declarations.types[index].nativeName != name) return false;
  nativeType = `${name} *`;
  const canonical = optionalNativeType(declarations.types[index].canonicalNativeName);
  canonicalNativeType = canonical.byteLength > 0 ? `struct ${canonical} *` : "";
  return true;
}

// `export type T { share retain; claim take; deinit release; }` makes `T *`
// a reference-counted handle. Its C spelling comes from the header's
// functions, which are the only way to produce or use one.
function collectSharedHandleTypes(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  inout types: Array<NativeForeignTypeContract>,
  inout place: ContractPlace
): void throws String {
  for (const contract of contracts.types) {
    place = ContractPlace({ line: contract.line, column: contract.column });
    if (contract.share.byteLength == 0) continue;
    let nativeType = "";
    let canonicalNativeType = "";
    if (!findHandleSpelling(declarations, contract.name, inout nativeType, inout canonicalNativeType)) {
      throw `shared foreign type "${contract.name}" is not a pointer any function in the header takes or returns`;
    }
    match (normalizedHandleTypeIndex(types, nativeType, canonicalNativeType)) {
      some(_) => throw `shared foreign type "${contract.name}" is declared more than once`;
      none => {}
    }
    try validateHandleRelease(declarations, nativeType, canonicalNativeType, contract.share, "share");
    if (contract.claim.byteLength > 0) {
      try validateHandleRelease(declarations, nativeType, canonicalNativeType, contract.claim, "claim");
    }
    try appendOwnedHandleType(contracts, declarations, nativeType, canonicalNativeType, contract.release, inout types);
    match (normalizedHandleTypeIndex(types, nativeType, canonicalNativeType)) {
      some(index) => {
        types[index].resourceShare = contract.share.copyBytes(0, contract.share.byteLength);
        types[index].resourceClaim = contract.claim.copyBytes(0, contract.claim.byteLength);
        if (contract.executorAffinity.byteLength > 0) {
          types[index].executorAffinity = contract.executorAffinity.copyBytes(
            0,
            contract.executorAffinity.byteLength
          );
        }
      }
      none => throw `native shared handle ${nativeType} was not recorded`;
    }
  }
}

// What one side of a type test is in C. `scalar` is its number type, or "" for
// `this`, and `next` the term after it.
struct TypeTestPart {
  text: String;
  scalar: String;
  next: usize;
}

// The number type C gives a value of `nativeType`, or "" when it is none.
function testScalarTypeName(
  in declarations: RawForeignModuleDeclarations,
  in nativeType: String,
  in canonicalNativeType: Option<String>
): String {
  match (foreignEnumTypeIndex(declarations, nativeType)) {
    some(index) => return copy declarations.types[index].underlyingType;
    none => {}
  }
  return match (attempt scalarTypeNameWithCanonical(declarations, nativeType, canonicalNativeType)) {
    success(name) => name;
    failure(_) => "";
  };
}

// The C text of the term at `index` and its operands. `this` is `z_value`, cast
// to the pointer the function takes: GLib asks a `GTypeInstance *`, not the
// widget it is part of.
function typeTestPart(
  in contract: RawForeignTypeContract,
  in declarations: RawForeignModuleDeclarations,
  index: usize,
  inout place: ContractPlace
): TypeTestPart throws String {
  const term = copy contract.test[index];
  place = ContractPlace({ line: term.line, column: term.column });
  if (term.kind == "equal") {
    const left = try typeTestPart(contract, declarations, index + 1, inout place);
    const right = try typeTestPart(contract, declarations, left.next, inout place);
    place = ContractPlace({ line: term.line, column: term.column });
    if (left.scalar.byteLength == 0 || right.scalar.byteLength == 0) {
      throw `the test of "${contract.name}" compares numbers; ask a function about \`this\``;
    }
    return TypeTestPart({ text: `${left.text} == ${right.text}`, scalar: "boolean", next: right.next });
  }
  if (term.kind == "this") return TypeTestPart({ text: "z_value", scalar: "", next: index + 1 });
  if (term.kind == "constant") {
    const constant = try findRawConstant(declarations, term.name);
    const typeName = copy declarations.constants[constant].typeName;
    let scalar = testScalarTypeName(declarations, typeName, Option<String>.none);
    // An enum's constant names its type as the header reader does.
    for (const type of declarations.types) {
      if (type.kind == "enum" && type.typeName == typeName) scalar = copy type.underlyingType;
    }
    if (scalar.byteLength == 0) throw `the test of "${contract.name}" uses "${term.name}", which is not a number`;
    return TypeTestPart({ text: copy declarations.constants[constant].nativeName, scalar, next: index + 1 });
  }
  const function_ = try findRawFunction(declarations, term.name);
  if (declarations.functions[function_].overloadCount != 1) {
    throw `the test of "${contract.name}" calls "${term.name}", which has more than one overload`;
  }
  const overload = copy declarations.overloads[declarations.functions[function_].overloadStart];
  if (overload.variadic || overload.parameterCount != term.operands) {
    throw `"${term.name}" takes ${overload.parameterCount} arguments, and the test of "${contract.name}" gives it ${term.operands}`;
  }
  const result = testScalarTypeName(declarations, overload.returnNativeType, overload.returnCanonicalNativeType);
  if (result.byteLength == 0) {
    throw `the test of "${contract.name}" calls "${term.name}", which returns ${overload.returnNativeType}; it must return a number`;
  }
  let text = `${overload.nativeName}(`;
  let next = index + 1;
  let operand: usize = 0;
  while (operand < term.operands) {
    const parameter = copy declarations.parameters[overload.parameterStart + operand];
    const given = try typeTestPart(contract, declarations, next, inout place);
    if (operand > 0) text = `${text}, `;
    if (given.scalar.byteLength == 0) {
      const canonical = optionalNativeType(parameter.canonicalNativeType);
      const pointer = canonical.byteLength > 0 ? copy canonical : copy parameter.nativeType;
      let object = pointerStarCount(pointer) == 1;
      if (object) {
        const pointee = try removeTrailingPointer(pointer);
        const spelling = bareNativeSpelling(pointee);
        const scalar = testScalarTypeName(declarations, spelling, Option<String>.none);
        object = scalar.byteLength == 0;
      }
      if (!object) {
        throw `"${term.name}" takes ${parameter.nativeType} here, and \`this\` is a pointer to an object`;
      }
      text = `${text}(${parameter.nativeType})${given.text}`;
    } else {
      const wanted = testScalarTypeName(declarations, parameter.nativeType, parameter.canonicalNativeType);
      if (wanted.byteLength == 0) {
        throw `"${term.name}" takes ${parameter.nativeType} here, and the test of "${contract.name}" gives it a number`;
      }
      text = `${text}${given.text}`;
    }
    next = given.next;
    operand = operand + 1;
  }
  place = ContractPlace({ line: term.line, column: term.column });
  return TypeTestPart({ text: `${text})`, scalar: result, next });
}

// Whether the header shows that the struct `name` starts with one that is not
// `parent`. A struct it hides, or whose first field is no struct, says nothing.
function startsWithOtherStruct(
  in declarations: RawForeignModuleDeclarations,
  in name: String,
  in parent: String
): boolean {
  let current = copy name;
  let steps: usize = 0;
  while (steps < declarations.types.length) {
    const index = match (foreignRecordTypeIndex(declarations, current)) {
      some(found) => found;
      none => return false;
    };
    if (declarations.types[index].fieldCount == 0) return false;
    current = copy declarations.fields[declarations.types[index].fieldStart].typeName;
    match (foreignRecordTypeIndex(declarations, current)) {
      some(first) => {
        if (declarations.types[first].qualifiedName == parent) return false;
        match (foreignRecordTypeIndex(declarations, parent)) {
          some(wanted) => if (wanted == first) return false;
          none => {}
        }
      }
      none => return steps > 0;
    }
    steps = steps + 1;
  }
  return false;
}

// `export type GtkButton extends GtkWidget { when ...; }`. A child is owned as
// its parent is, so it waits until the parent's facts are known: a shared
// parent's from its own block, another's from the functions that return it.
// `last` reports the ones that are left.
function collectChildHandleTypes(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  last: boolean,
  inout types: Array<NativeForeignTypeContract>,
  inout place: ContractPlace
): void throws String {
  let settled = true;
  while (settled) {
    settled = false;
    for (const contract of contracts.types) {
      if (contract.parent.byteLength == 0) continue;
      place = ContractPlace({ line: contract.line, column: contract.column });
      let parentIndex = types.length;
      let index: usize = 0;
      let known = false;
      while (index < types.length) {
        if (types[index].kind == "handle" && types[index].name == contract.parent) parentIndex = index;
        if (types[index].name == contract.name && types[index].parent.byteLength > 0) known = true;
        index = index + 1;
      }
      if (known || parentIndex == types.length) continue;
      if (types[parentIndex].parent.byteLength == 0) {
        let waits = !last && types[parentIndex].resourceShare.byteLength == 0;
        for (const other of contracts.types) {
          if (other.name == contract.parent && other.parent.byteLength > 0) waits = true;
        }
        if (waits) continue;
      }
      try settleChildHandleType(contract, declarations, parentIndex, inout types, inout place);
      settled = true;
    }
  }
  if (!last) return;
  for (const contract of contracts.types) {
    if (contract.parent.byteLength == 0) continue;
    let known = false;
    for (const type of types) {
      if (type.name == contract.name && type.parent.byteLength > 0) known = true;
    }
    if (known) continue;
    place = ContractPlace({ line: contract.line, column: contract.column });
    for (const other of contracts.types) {
      if (other.name == contract.parent && other.parent.byteLength > 0) {
        throw `foreign type "${contract.name}" extends "${contract.parent}", which extends it in turn`;
      }
    }
    throw `foreign type "${contract.name}" extends "${contract.parent}", which is not an object this file gives Z a pointer to`;
  }
}

function settleChildHandleType(
  in contract: RawForeignTypeContract,
  in declarations: RawForeignModuleDeclarations,
  parentIndex: usize,
  inout types: Array<NativeForeignTypeContract>,
  inout place: ContractPlace
): void throws String {
  let nativeType = "";
  let canonicalNativeType = "";
  if (!findDeclaredHandleSpelling(declarations, contract.name, inout nativeType, inout canonicalNativeType)) {
    throw `foreign type "${contract.name}" is not a struct or a pointer to one in the header`;
  }
  if (startsWithOtherStruct(declarations, contract.name, contract.parent)) {
    throw `foreign type "${contract.name}" cannot extend "${contract.parent}": the header's struct starts with another one`;
  }
  let test = "";
  if (contract.test.length > 0) {
    const part = try typeTestPart(contract, declarations, 0, inout place);
    if (part.scalar != "boolean" && !isIntegerTypeName(part.scalar)) {
      throw `the test of "${contract.name}" must be a yes or no, or a comparison`;
    }
    test = copy part.text;
    place = ContractPlace({ line: contract.line, column: contract.column });
  }
  const release = copy types[parentIndex].resourceRelease;
  const releaseArguments = copy types[parentIndex].releaseArguments;
  const share = copy types[parentIndex].resourceShare;
  const claim = copy types[parentIndex].resourceClaim;
  const affinity = copy types[parentIndex].executorAffinity;
  let index = types.length;
  match (normalizedHandleTypeIndex(types, nativeType, canonicalNativeType)) {
    some(found) => {
      if (types[found].name != contract.name) {
        throw `foreign type "${contract.name}" is the same type in C as "${types[found].name}"; declare one of them`;
      }
      if (types[found].resourceRelease.byteLength > 0 && types[found].resourceRelease != release) {
        throw `foreign type "${contract.name}" extends "${contract.parent}", so the same function must release both`;
      }
      index = found;
    }
    none => {
      try recordHandleType(nativeType, canonicalNativeType, release, releaseArguments, inout types);
      index = match (normalizedHandleTypeIndex(types, nativeType, canonicalNativeType)) {
        some(found) => found;
        none => throw `native handle ${nativeType} was not recorded`;
      };
    }
  }
  types[index].resourceRelease = release;
  types[index].releaseArguments = releaseArguments;
  types[index].resourceShare = share;
  types[index].resourceClaim = claim;
  types[index].executorAffinity = affinity;
  types[index].parent = copy contract.parent;
  types[index].test = test;
}

// Whether the handle type `child` extends `parent`, directly or not.
function handleTypeExtends(in types: Array<NativeForeignTypeContract>, in child: String, in parent: String): boolean {
  let current = copy child;
  let steps: usize = 0;
  while (current.byteLength > 0 && steps <= types.length) {
    const next = match (handleTypeIndexByName(types, current)) {
      some(index) => copy types[index].parent;
      none => "";
    };
    if (next == parent) return next.byteLength > 0;
    current = copy next;
    steps = steps + 1;
  }
  return false;
}

// `export function gtk_button_new(): GtkButton`: C says GtkWidget, so Z checks
// what comes back, and the type needs a test to do that with.
function requireNarrowerResult(
  in contract: RawForeignFunctionContract,
  in types: Array<NativeForeignTypeContract>,
  in declared: String
): void throws String {
  const object = match (handleTypeIndexByName(types, declared)) { some(_) => true; none => false; };
  if (!object) throw `"${contract.name}" does not return an object, so not a ${contract.returnTypeName}`;
  if (!handleTypeExtends(types, contract.returnTypeName, declared)) {
    throw `"${contract.name}" returns a ${declared}, which ${contract.returnTypeName} does not extend`;
  }
  const test = match (handleTypeIndexByName(types, contract.returnTypeName)) {
    some(index) => copy types[index].test;
    none => "";
  };
  if (test.byteLength == 0) {
    throw `"${contract.name}" returns a ${declared}, and nothing can ask it whether it is a ${contract.returnTypeName}: that type has no \`when\` test`;
  }
}

function sharedHandleTypeIndex(
  in types: Array<NativeForeignTypeContract>,
  in nativeType: String,
  in canonicalNativeType: String
): Option<usize> {
  match (normalizedHandleTypeIndex(types, nativeType, canonicalNativeType)) {
    some(index) => if (types[index].resourceShare.byteLength > 0) return Option.some(index);
    none => {}
  }
  return Option<usize>.none;
}

// A handle whose type extends another is released as the first one it extends,
// which is what the release function takes. Any other is released as itself.
function releasedHandleSpelling(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  inout nativeType: String,
  inout canonicalNativeType: String
): void {
  let first = "";
  for (const type of contracts.types) {
    if (type.parent.byteLength > 0 && sharedHandleSpelling(type.name, nativeType, canonicalNativeType)) {
      first = copy type.parent;
    }
  }
  let steps: usize = 0;
  while (first.byteLength > 0 && steps < contracts.types.length) {
    let next = "";
    for (const type of contracts.types) {
      if (type.name == first) next = copy type.parent;
    }
    if (next.byteLength == 0) break;
    first = copy next;
    steps = steps + 1;
  }
  if (first.byteLength == 0) return;
  let spelling = "";
  let canonical = "";
  if (!findHandleSpelling(declarations, first, inout spelling, inout canonical)) return;
  nativeType = copy spelling;
  canonicalNativeType = copy canonical;
}

// An output whose pointer type has a name, as Windows' `PHANDLE` does, spelled
// `Handle *` like any other.
function spellOutNamedOutput(
  in raw: RawForeignParameter,
  inout nativeType: String,
  inout canonicalNativeType: String
): void {
  const resolved = callbackRawResolvedType(raw);
  // `BCRYPT_KEY_HANDLE *`: Clang doesn't resolve a name behind a pointer.
  if (pointerStarCount(nativeType) == 1 && pointerStarCount(canonicalNativeType) != 2) {
    const compact = compactNativeType(resolved);
    if (compact == "void**") canonicalNativeType = "void * *";
    if (compact == "constvoid**") canonicalNativeType = "const void * *";
    return;
  }
  if (pointerStarCount(nativeType) != 0 || pointerStarCount(canonicalNativeType) != 1) return;
  nativeType = copy canonicalNativeType;
  canonicalNativeType = resolved;
}

// Records the type of the handle that an owned output gives. Its C type is left
// in `producedType`.
function recordOwnedOutput(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  in called: String,
  in parameter: RawForeignContractParameter,
  in raw: RawForeignParameter,
  inout producedType: String,
  inout producedCanonical: String,
  inout types: Array<NativeForeignTypeContract>
): void throws String {
  if (parameter.capability != "out") {
    throw `owned native handle output "${parameter.name}" requires the out capability`;
  }
  const fills = filledBridge(raw);
  if (fills.byteLength > 0) {
    const object = namedNativeType(raw.nativeType);
    throw `a ${object} is an Objective-C object, which Z releases itself; remove deinit ${parameter.release}`;
  }
  let rawType = copy raw.nativeType;
  let rawCanonical = optionalNativeType(raw.canonicalNativeType);
  spellOutNamedOutput(raw, inout rawType, inout rawCanonical);
  const typedefOutput = pointerStarCount(rawType) == 1
    && pointerStarCount(rawCanonical) == 2;
  if (pointerStarCount(rawType) != 2 && !typedefOutput) {
    throw `owned native handle output "${parameter.name}" requires a C pointer-to-pointer`;
  }
  producedType = try removeTrailingPointer(rawType);
  producedCanonical = "";
  if (rawCanonical.byteLength > 0) producedCanonical = try removeTrailingPointer(rawCanonical);
  match (sharedHandleTypeIndex(types, producedType, producedCanonical)) {
    some(index) => throw types[index].resourceRelease == comRelease
      ? `output "${parameter.name}" of "${called}" is a COM object, which Z releases itself; leave deinit off`
      : `owned native handle output "${parameter.name}" of "${called}" produces shared ${types[index].name}, which outputs cannot produce in this tier; return it instead`;
    none => {}
  }
  releasedHandleSpelling(contracts, declarations, inout producedType, inout producedCanonical);
  try appendOwnedHandleType(contracts, declarations, producedType, producedCanonical, parameter.release, inout types);
  try validateReleaseConsumes(contracts, declarations, called, producedType, parameter.release, false);
}

function collectOwnedHandleTypes(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  inout types: Array<NativeForeignTypeContract>,
  inout place: ContractPlace
): void throws String {
  for (const contract of contracts.functions) {
    place = ContractPlace({ line: contract.line, column: contract.column });
    if (rawObjCMethodContractExists(declarations, contract)) continue;
    const functionIndex = try findRawFunction(declarations, contract.name);
    if (declarations.functions[functionIndex].overloadCount != 1) {
      throw `native Z declaration handle tier requires exactly one overload for "${contract.name}"`;
    }
    const overload = view declarations.overloads[
      declarations.functions[functionIndex].overloadStart
    ];
    if (contract.resultRelease.byteLength > 0) {
      const returnCanonical = optionalNativeType(overload.returnCanonicalNativeType);
      match (sharedHandleTypeIndex(types, overload.returnNativeType, returnCanonical)) {
        some(index) => throw `foreign function "${contract.name}" returns shared ${types[index].name}, which its type releases; replace \`deinit ${contract.resultRelease};\` with \`owned;\`, \`borrowed;\`, or \`unclaimed;\``;
        none => {}
      }
      let released = copy overload.returnNativeType;
      let releasedCanonical = copy returnCanonical;
      releasedHandleSpelling(contracts, declarations, inout released, inout releasedCanonical);
      try appendOwnedHandleType(
        contracts,
        declarations,
        released,
        releasedCanonical,
        contract.resultRelease,
        inout types
      );
      try validateReleaseConsumes(
        contracts,
        declarations,
        contract.name,
        released,
        contract.resultRelease,
        true
      );
    }
    let parameterIndex: usize = 0;
    while (parameterIndex < contract.parameters.length) {
      const parameter = view contract.parameters[parameterIndex];
      if (parameter.release.byteLength > 0) {
        if (parameterIndex >= overload.parameterCount) {
          throw `owned native handle output "${parameter.name}" has no matching C parameter`;
        }
        let producedType = "";
        let producedCanonical = "";
        const raw = view declarations.parameters[overload.parameterStart + parameterIndex];
        try recordOwnedOutput(contracts, declarations, contract.name, parameter, raw,
          inout producedType, inout producedCanonical, inout types);
      }
      parameterIndex = parameterIndex + 1;
    }
  }
}

function appendBorrowedHandleType(
  in nativeType: String,
  in canonicalNativeType: String,
  inout types: Array<NativeForeignTypeContract>
): void throws String {
  const typedefCanonical = typedefHandleCanonical(nativeType, canonicalNativeType);
  if (pointerStarCount(nativeType) != 1 && typedefCanonical.byteLength == 0) return;
  match (normalizedHandleTypeIndex(types, nativeType, canonicalNativeType)) {
    some(_) => return;
    none => {}
  }
  let name = nativeType.copyBytes(0, nativeType.byteLength);
  if (typedefCanonical.byteLength == 0) name = try opaqueHandleName(nativeType);
  let replaceIndex = types.length;
  let typeIndex: usize = 0;
  while (typeIndex < types.length) {
    if (types[typeIndex].name == name && types[typeIndex].kind == "record") {
      replaceIndex = typeIndex;
      break;
    }
    typeIndex = typeIndex + 1;
  }
  const handle = NativeForeignTypeContract({
    kind: "handle",
    name: name.copyBytes(0, name.byteLength),
    nativeName: nativeType.copyBytes(0, nativeType.byteLength),
    canonicalNativeName: typedefCanonical,
    text: isTextPointer(nativeType) || isTextPointer(canonicalNativeType),
    underlyingType: "",
    layout: "opaque",
    resourceRelease: "",
    fields: Array<NativeForeignFieldContract>(),
    viewOnly: false,
    discriminantMember: "",
    variants: Array<NativeForeignUnionVariant>(),
    fallback: "",
  });
  if (replaceIndex < types.length) types[replaceIndex] = move handle;
  else types.push(move handle);
}

// A type that a contract makes a handle is a pointer in Z. A struct that holds
// one by value, as a C object holds its parent, hides that field like any other
// that Z cannot represent.
function hideHandleFields(inout types: Array<NativeForeignTypeContract>): void {
  let handles = Set<String>();
  for (const type of types) {
    if (type.kind == "handle") handles.add(copy type.name);
  }
  let index: usize = 0;
  while (index < types.length) {
    let kept = Array<NativeForeignFieldContract>();
    for (const field of types[index].fields) {
      if (!handles.has(field.typeName)) kept.push(copy field);
    }
    if (kept.length < types[index].fields.length) {
      types[index].fields = move kept;
      if (types[index].layout == "struct" && types[index].resourceRelease.byteLength == 0) types[index].viewOnly = true;
    }
    index = index + 1;
  }
}

function collectBorrowedHandleTypes(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  inout types: Array<NativeForeignTypeContract>,
  inout place: ContractPlace
): void throws String {
  for (const contract of contracts.functions) {
    place = ContractPlace({ line: contract.line, column: contract.column });
    if (rawObjCMethodContractExists(declarations, contract)) continue;
    if (contract.resultOwnership != "borrowed") continue;
    const functionIndex = try findRawFunction(declarations, contract.name);
    if (declarations.functions[functionIndex].overloadCount != 1) {
      throw `native Z declaration handle tier requires exactly one overload for "${contract.name}"`;
    }
    const overload = view declarations.overloads[
      declarations.functions[functionIndex].overloadStart
    ];
    const returnCanonical = optionalNativeType(overload.returnCanonicalNativeType);
    try appendBorrowedHandleType(
      overload.returnNativeType,
      returnCanonical,
      inout types
    );
  }
}

function withoutLeadingConst(in nativeType: String): String {
  if (stringStartsWith(nativeType, "const ")) {
    return nativeType.copyBytes(6, nativeType.byteLength);
  }
  return nativeType.copyBytes(0, nativeType.byteLength);
}

function normalizedHandleParameter(
  in parameter: RawForeignContractParameter,
  in nativeType: String,
  in canonicalNativeType: String,
  in types: Array<NativeForeignTypeContract>
): Option<NativeForeignParameterContract> throws String {
  let handleNativeType = nativeType.copyBytes(0, nativeType.byteLength);
  let handleCanonicalType = canonicalNativeType.copyBytes(
    0,
    canonicalNativeType.byteLength
  );
  if (parameter.release.byteLength > 0) {
    handleNativeType = try removeTrailingPointer(nativeType);
    if (canonicalNativeType.byteLength > 0) {
      handleCanonicalType = try removeTrailingPointer(canonicalNativeType);
    }
  }
  let typeName = handleSourceTypeName(
    types,
    handleNativeType,
    handleCanonicalType,
    parameter.nullable
  );
  // A borrow may spell the handle `const T *`; C adds the qualifier when the
  // handle's `T *` is passed.
  if (
    typeName.byteLength == 0
    && parameter.capability == "in"
    && parameter.release.byteLength == 0
  ) {
    const borrowedType = withoutLeadingConst(nativeType);
    const borrowedCanonical = withoutLeadingConst(canonicalNativeType);
    typeName = handleSourceTypeName(
      types,
      borrowedType,
      borrowedCanonical,
      parameter.nullable
    );
  }
  if (typeName.byteLength == 0) {
    return Option<NativeForeignParameterContract>.none;
  }
  let abiMode = parameter.capability.copyBytes(
    0,
    parameter.capability.byteLength
  );
  if (parameter.release.byteLength > 0) {
    if (parameter.capability != "out") {
      throw `owned native handle output "${parameter.name}" requires the out capability`;
    }
  } else {
    if (parameter.capability != "in" && parameter.capability != "move") {
      throw `native handle parameter "${parameter.name}" requires in or move capability`;
    }
    if (parameter.capability == "in") abiMode = "inValue";
  }
  return Option.some(NativeForeignParameterContract({
    name: parameter.name.copyBytes(0, parameter.name.byteLength),
    capability: parameter.capability.copyBytes(
      0,
      parameter.capability.byteLength
    ),
    abiMode,
    typeName,
    nullOnly: false,
    fixedValue: "",
  }));
}

function fixedConstantMatchesParameter(
  in declarations: RawForeignModuleDeclarations,
  constantIndex: usize,
  parameterIndex: usize
): boolean {
  const constantType = view declarations.constants[constantIndex].typeName;
  const parameter = view declarations.parameters[parameterIndex];
  if (constantType == parameter.nativeType) return true;
  if (compactNativeType(constantType) == compactNativeType(parameter.nativeType)) {
    return true;
  }
  match (in parameter.canonicalNativeType) {
    some(typeName) => {
      if (constantType == typeName) return true;
      if (compactNativeType(constantType) == compactNativeType(typeName)) {
        return true;
      }
    }
    none => {}
  }
  const constantScalar = attempt scalarTypeNameWithCanonical(
    declarations,
    constantType,
    Option<String>.none
  );
  const parameterScalar = attempt scalarTypeNameWithCanonical(
    declarations,
    parameter.nativeType,
    parameter.canonicalNativeType
  );
  let constantName = "";
  match (constantScalar) {
    success(name) => constantName = move name;
    failure(_) => return false;
  }
  let parameterName = "";
  match (parameterScalar) {
    success(name) => parameterName = move name;
    failure(_) => return false;
  }
  return constantName == parameterName;
}

// The C text of a fixed number, or "" when `typeName` can't hold it.
function fixedNumberText(in value: String, in typeName: String): String {
  const negative = value.byteAt(0) == 45;
  const signed = typeName.byteAt(0) == 105;
  const maximum: u64 = 0xFFFF_FFFF_FFFF_FFFF;
  let magnitude: u64 = 0;
  let index: usize = negative ? 1 : 0;
  while (index < value.byteLength) {
    const digit = u64(value.byteAt(index) - 48);
    if (magnitude > (maximum - digit) / 10) return "";
    magnitude = magnitude * 10 + digit;
    index = index + 1;
  }
  let width: u64 = 64;
  if (typeName == "i8" || typeName == "u8") width = 8;
  if (typeName == "i16" || typeName == "u16") width = 16;
  if (typeName == "i32" || typeName == "u32") width = 32;
  let limit = maximum >> (64 - width);
  if (signed) limit = limit >> 1;
  if (negative && signed) limit = limit + 1;
  if (negative && !signed) limit = 0;
  if (magnitude > limit) return "";
  // C has no literal for the smallest number, and none above i64's largest
  // without a suffix.
  if (magnitude > maximum >> 1) return negative ? "(-9223372036854775807 - 1)" : `${magnitude}u`;
  return negative && magnitude > 0 ? `-${magnitude}` : `${magnitude}`;
}

// What C receives for a `fixed` parameter: a number, or a header's constant.
function fixedArgument(
  in parameter: RawForeignContractParameter,
  in declarations: RawForeignModuleDeclarations,
  rawParameterIndex: usize
): String throws String {
  const raw = view declarations.parameters[rawParameterIndex];
  if (isDecimalStatusValue(parameter.fixedValue)) {
    const typeName = testScalarTypeName(declarations, raw.nativeType, raw.canonicalNativeType);
    if (!isIntegerTypeName(typeName) && typeName != "usize" && typeName != "isize") {
      throw `fixed number ${parameter.fixedValue} requires a C integer; parameter "${parameter.name}" is ${raw.nativeType}`;
    }
    const text = fixedNumberText(parameter.fixedValue, typeName);
    if (text.byteLength == 0) {
      throw `fixed number ${parameter.fixedValue} does not fit parameter "${parameter.name}", which is ${raw.nativeType}`;
    }
    return text;
  }
  const constantIndex = try findRawConstant(declarations, parameter.fixedValue);
  if (!fixedConstantMatchesParameter(declarations, constantIndex, rawParameterIndex)) {
    throw `fixed foreign constant "${parameter.fixedValue}" has type ${declarations.constants[constantIndex].typeName}, expected ${raw.nativeType} for parameter "${parameter.name}"`;
  }
  return copy declarations.constants[constantIndex].nativeName;
}

function foreignTypeContractDeclarationIndex(
  in declarations: RawForeignModuleDeclarations,
  in name: String
): usize throws String {
  let index: usize = 0;
  while (index < declarations.types.length) {
    const declaration = view declarations.types[index];
    if (
      declaration.exportName == name
      || declaration.qualifiedName == name
      || declaration.nativeName == name
      || rawForeignCanonicalRecordName(declaration) == name
    ) return index;
    index = index + 1;
  }
  throw `declaration names unknown foreign type "${name}"`;
}

function declaresObjCClass(in declarations: RawForeignModuleDeclarations, in name: String): boolean {
  for (const object of declarations.objectiveCInterfaces) {
    if (object.exportName == name || object.className == name) return true;
  }
  return false;
}

function declaresForeignType(in declarations: RawForeignModuleDeclarations, in name: String): boolean {
  if (declaresObjCClass(declarations, name)) return true;
  return match (attempt foreignTypeContractDeclarationIndex(declarations, name)) {
    success(_) => true;
    failure(_) => false;
  };
}

function nativeForeignFieldIndex(
  in fields: Array<NativeForeignFieldContract>,
  in name: String
): Option<usize> {
  let index: usize = 0;
  while (index < fields.length) {
    if (fields[index].name == name) return Option<usize>.some(index);
    index = index + 1;
  }
  return Option<usize>.none;
}

function nativeForeignConstantIndex(
  in constants: Array<NativeForeignConstantContract>,
  in name: String
): Option<usize> {
  let index: usize = 0;
  while (index < constants.length) {
    if (constants[index].name == name) return Option<usize>.some(index);
    index = index + 1;
  }
  return Option<usize>.none;
}

function attachDiscriminatedUnionContracts(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  in constants: Array<NativeForeignConstantContract>,
  inout types: Array<NativeForeignTypeContract>,
  inout place: ContractPlace
): void throws String {
  for (const contract of contracts.types) {
    place = ContractPlace({ line: contract.line, column: contract.column });
    if (contract.discriminantMember.byteLength == 0) continue;
    const declarationIndex = try foreignTypeContractDeclarationIndex(
      declarations,
      contract.name
    );
    const declaration = view declarations.types[declarationIndex];
    if (declaration.kind != "record" || declaration.layout != "union") {
      throw `discriminant contract for "${contract.name}" requires a native C union`;
    }
    const typeIndex = match (normalizedForeignTypeIndex(
      types,
      declaration.qualifiedName
    )) {
      some(index) => index;
      none => throw `foreign discriminated union "${contract.name}" could not preserve its native layout`;
    };
    const tagFieldIndex = match (nativeForeignFieldIndex(
      types[typeIndex].fields,
      contract.discriminantMember
    )) {
      some(index) => index;
      none => throw `native union "${contract.name}" has no supported discriminator member "${contract.discriminantMember}"`;
    };
    const tagType = view types[typeIndex].fields[tagFieldIndex].typeName;
    if (!isIntegerTypeName(tagType)) {
      let nominalInteger = false;
      for (const candidate of types) {
        if (
          candidate.name == tagType
          && candidate.kind == "enum"
          && isIntegerTypeName(candidate.underlyingType)
        ) nominalInteger = true;
      }
      if (!nominalInteger) {
        throw `native union discriminator "${contract.discriminantMember}" must be an integer scalar or nominal enum`;
      }
    }
    let variants = Array<NativeForeignUnionVariant>();
    for (const variant of contract.variants) {
      let payloadType = "";
      if (variant.member.byteLength > 0) {
        const payloadFieldIndex = match (nativeForeignFieldIndex(
          types[typeIndex].fields,
          variant.member
        )) {
          some(index) => index;
          none => throw `native union "${contract.name}" has no safely representable member "${variant.member}"`;
        };
        payloadType = types[typeIndex].fields[
          payloadFieldIndex
        ].typeName.copyBytes(
          0,
          types[typeIndex].fields[payloadFieldIndex].typeName.byteLength
        );
        const payloadIndex = match (normalizedForeignTypeIndex(
          types,
          payloadType
        )) {
          some(index) => index;
          none => throw `discriminated-union member "${variant.member}" must contain a cleanup-free native struct payload`;
        };
        if (
          types[payloadIndex].kind != "record"
          || types[payloadIndex].layout != "struct"
          || types[payloadIndex].resourceRelease.byteLength > 0
        ) {
          throw `discriminated-union member "${variant.member}" must contain a cleanup-free native struct payload`;
        }
      }
      let values = Array<String>();
      for (const value of variant.values) {
        const constantIndex = match (nativeForeignConstantIndex(
          constants,
          value
        )) {
          some(index) => index;
          none => throw `discriminated-union variant "${variant.name}" names unknown header constant "${value}"`;
        };
        const constantType = view constants[constantIndex].typeName;
        if (!isIntegerTypeName(constantType) && constantType != tagType) {
          throw `header constant "${value}" is incompatible with discriminator member "${contract.discriminantMember}"`;
        }
        // C selects a union's member with `case`, before a library is loaded.
        const rawIndex = try findRawConstant(declarations, value);
        if (declarations.constants[rawIndex].sourceKind == "extern") {
          throw `discriminated-union variant "${variant.name}" needs a value the header gives, and "${value}" keeps its own in a library`;
        }
        values.push(constants[constantIndex].nativeName.copyBytes(
          0,
          constants[constantIndex].nativeName.byteLength
        ));
      }
      variants.push(NativeForeignUnionVariant({
        name: variant.name.copyBytes(0, variant.name.byteLength),
        member: variant.member.copyBytes(0, variant.member.byteLength),
        payloadType,
        values,
      }));
    }
    types[typeIndex].discriminantMember = contract.discriminantMember.copyBytes(
      0,
      contract.discriminantMember.byteLength
    );
    types[typeIndex].variants = move variants;
    types[typeIndex].fallback = contract.fallback.copyBytes(
      0,
      contract.fallback.byteLength
    );
  }
}

function foreignLifetimeExists(
  in contracts: RawForeignContractSet,
  in name: String
): boolean {
  for (const lifetime of contracts.lifetimes) {
    if (lifetime == name) return true;
  }
  return false;
}

function attachFieldProjectionContracts(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  inout types: Array<NativeForeignTypeContract>,
  inout place: ContractPlace
): void throws String {
  for (const contract of contracts.types) {
    place = ContractPlace({ line: contract.line, column: contract.column });
    if (contract.fieldProjections.length == 0) continue;
    const declarationIndex = try foreignTypeContractDeclarationIndex(
      declarations,
      contract.name
    );
    const declaration = view declarations.types[declarationIndex];
    if (declaration.kind != "record" || declaration.layout != "struct") {
      throw `field projection for "${contract.name}" requires a native C struct`;
    }
    const typeIndex = match (normalizedForeignTypeIndex(
      types,
      declaration.qualifiedName
    )) {
      some(index) => index;
      none => throw `field projection for "${contract.name}" requires a preserved native struct layout`;
    };
    for (const projection of contract.fieldProjections) {
      if (!foreignLifetimeExists(contracts, projection.lifetime)) {
        throw `projected field "${projection.name}" names unknown foreign lifetime "${projection.lifetime}"`;
      }
      let rawFieldIndex = declarations.fields.length;
      let index: usize = 0;
      while (index < declaration.fieldCount) {
        const candidateIndex = declaration.fieldStart + index;
        if (declarations.fields[candidateIndex].name == projection.name) {
          rawFieldIndex = candidateIndex;
          break;
        }
        index = index + 1;
      }
      if (rawFieldIndex >= declarations.fields.length) {
        throw `native struct "${contract.name}" has no field "${projection.name}"`;
      }
      const nativeType = view declarations.fields[rawFieldIndex].typeName;
      if (nativeType != "const char *" && nativeType != "char const *") {
        throw `projected field "${projection.name}" must be a native const char *, found "${nativeType}"`;
      }
      match (nativeForeignFieldIndex(types[typeIndex].fields, projection.name)) {
        some(_) => throw `projected field "${projection.name}" conflicts with an already representable native field`;
        none => {}
      }
      types[typeIndex].fields.push(NativeForeignFieldContract({
        name: projection.name.copyBytes(0, projection.name.byteLength),
        typeName: projection.typeName.copyBytes(0, projection.typeName.byteLength),
        lifetime: `foreign:${contracts.moduleSpecifier}:${projection.lifetime}`,
      }));
      types[typeIndex].viewOnly = true;
    }
  }
}

function namesForeignType(in declaration: RawForeignType, in name: String): boolean {
  return name == declaration.exportName
    || name == declaration.qualifiedName
    || name == declaration.nativeName
    || name == rawForeignCanonicalRecordName(declaration);
}

// The first field of a C struct, or of a struct inside it, whose pointer the
// header says is never null: such a struct can't start out as zero.
function neverNullField(in declarations: RawForeignModuleDeclarations, typeIndex: usize): String {
  const first = declarations.types[typeIndex].fieldStart;
  const end = first + declarations.types[typeIndex].fieldCount;
  let index = first;
  while (index < end) {
    const field = view declarations.fields[index];
    if (field.neverNull) return copy field.name;
    match (foreignRecordTypeIndex(declarations, field.typeName)) {
      // C lays a struct out after the ones it holds, so this ends.
      some(inner) => if (inner != typeIndex) {
        const found = neverNullField(declarations, inner);
        if (found.byteLength > 0) return `${field.name}.${found}`;
      }
      none => {}
    }
    index = index + 1;
  }
  return "";
}

// `size field;` and `zero;`. With `zero;` a struct may hold fields that Z has no
// type for, such as a pointer: they start at zero, and Z never shows them.
function attachPartialStructs(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  inout types: Array<NativeForeignTypeContract>,
  inout place: ContractPlace
): void throws String {
  for (const contract of contracts.types) {
    if (contract.sizeField.byteLength == 0 && !contract.zero) continue;
    place = ContractPlace({ line: contract.line, column: contract.column });
    let found = false;
    let declarationIndex: usize = 0;
    while (declarationIndex < declarations.types.length) {
      const declaration = view declarations.types[declarationIndex];
      const declared = declarationIndex;
      declarationIndex = declarationIndex + 1;
      if (!namesForeignType(declaration, contract.name)) continue;
      found = true;
      const typeIndex = match (normalizedForeignTypeIndex(types, declaration.qualifiedName)) {
        some(index) => index;
        none => types.length;
      };
      let plain = typeIndex < types.length && declaration.kind == "record" && declaration.layout == "struct";
      if (plain) plain = types[typeIndex].kind == "record";
      if (!plain) throw `size and zero are for a C struct, and "${contract.name}" is not one`;
      if (contract.zero) {
        const required = neverNullField(declarations, declared);
        if (required.byteLength > 0) {
          throw `"${contract.name}" cannot start at zero: the header says that "${required}" is never null`;
        }
        types[typeIndex].zero = true;
        types[typeIndex].viewOnly = false;
      } else if (types[typeIndex].viewOnly) {
        throw `"${contract.name}" has a field that Z has no type for; declare \`zero;\` too, so that it starts at zero`;
      }
      if (contract.sizeField.byteLength == 0) continue;
      const size = match (nativeForeignFieldIndex(types[typeIndex].fields, contract.sizeField)) {
        some(index) => copy types[typeIndex].fields[index].typeName;
        none => "";
      };
      if (!isIntegerTypeName(size)) {
        throw `"${contract.name}" has no integer field "${contract.sizeField}" to hold its size`;
      }
      types[typeIndex].sizeField = copy contract.sizeField;
    }
    if (!found) throw `declaration names unknown foreign type "${contract.name}"`;
  }
}

function contractParameterIndex(
  in parameters: Array<RawForeignContractParameter>,
  in name: String
): usize throws String {
  let index: usize = 0;
  while (index < parameters.length) {
    if (parameters[index].name == name) return index;
    index = index + 1;
  }
  throw `native callback fact names unknown function parameter "${name}"`;
}

// The pointer or the length of a byte buffer, or none for another parameter.
// The pointer is what callers see: a slice, whose length C is given beside it.
function nativeBufferParameter(
  in declarations: RawForeignModuleDeclarations,
  in contract: RawForeignFunctionContract,
  in name: String,
  rawParameterIndex: usize
): Option<NativeForeignParameterContract> throws String {
  const native = view declarations.parameters[rawParameterIndex];
  for (const buffer of contract.buffers) {
    if (name == buffer.data) {
      const pointer = callbackRawResolvedType(native);
      const compact = compactNativeType(pointer);
      const constant = compact == "constvoid*" || compact == "constchar*"
        || compact == "constunsignedchar*" || compact == "constsignedchar*";
      if (
        !constant && compact != "void*" && compact != "char*"
        && compact != "unsignedchar*" && compact != "signedchar*"
      ) {
        throw `byte buffer "${buffer.name}" of "${contract.name}" requires a pointer to bytes or void, found ${native.nativeType}`;
      }
      if (buffer.mutable && constant) {
        throw `inout byte buffer "${buffer.name}" of "${contract.name}" requires a pointer C may write through, found ${native.nativeType}`;
      }
      return Option.some(NativeForeignParameterContract({
        name: copy buffer.name,
        capability: buffer.mutable ? "inout" : "value",
        abiMode: "bufferData",
        typeName: "Slice<u8>",
        nullOnly: false,
        fixedValue: "",
        bufferType: pointer,
      }));
    }
    if (name == buffer.length) {
      const lengthIndex = try contractParameterIndex(contract.parameters, name);
      if (contract.parameters[lengthIndex].capability == "out") {
        return Option<NativeForeignParameterContract>.none;
      }
      const scalar = attempt scalarTypeNameWithCanonical(declarations, native.nativeType, native.canonicalNativeType);
      const typeName = match (scalar) {
        success(found) => found;
        failure(_) => "";
      };
      if (!isIntegerTypeName(typeName) && typeName != "usize" && typeName != "isize") {
        if (buffer.mutable) {
          const resolvedLength = callbackRawResolvedType(native);
          const number = pointedNumber(resolvedLength);
          if (number.byteLength > 0) {
            throw `the length of byte buffer "${buffer.name}" of "${contract.name}" is a pointer that C reads and writes; write \`out ${name}: _\` for it`;
          }
        }
        throw `the length of byte buffer "${buffer.name}" of "${contract.name}" requires a C integer, found ${native.nativeType}`;
      }
      const cxxType = exactCxxInteger(declarations, native, typeName);
      return Option.some(NativeForeignParameterContract({
        name: copy name,
        capability: "value",
        abiMode: "bufferLength",
        typeName,
        nullOnly: false,
        fixedValue: "",
        cxxType,
        bufferIndex: try contractParameterIndex(contract.parameters, buffer.data),
      }));
    }
  }
  return Option<NativeForeignParameterContract>.none;
}

// The buffer whose length an output starts at, or the parameter count.
function lengthOutputBuffer(in contract: RawForeignFunctionContract, in name: String): usize throws String {
  for (const buffer of contract.buffers) {
    if (name == buffer.length) return try contractParameterIndex(contract.parameters, buffer.data);
  }
  return contract.parameters.length;
}

function nativeCallbackIndexForParameter(
  in callbacks: Array<NativeForeignCallbackContract>,
  parameterIndex: usize
): Option<usize> {
  let index: usize = 0;
  while (index < callbacks.length) {
    if (callbacks[index].parameterIndex == parameterIndex) {
      return Option.some(index);
    }
    index = index + 1;
  }
  return Option<usize>.none;
}

function nativeCallbackIndexForContext(
  in callbacks: Array<NativeForeignCallbackContract>,
  parameterIndex: usize
): Option<usize> {
  let index: usize = 0;
  while (index < callbacks.length) {
    if (callbacks[index].contextIndex == parameterIndex) {
      return Option.some(index);
    }
    index = index + 1;
  }
  return Option<usize>.none;
}

function nativeCallbackIndexForRelease(
  in callbacks: Array<NativeForeignCallbackContract>,
  parameterIndex: usize
): Option<usize> {
  let index: usize = 0;
  while (index < callbacks.length) {
    match (in callbacks[index].releaseIndex) {
      some(releaseIndex) => {
        if (releaseIndex == parameterIndex) return Option.some(index);
      }
      none => {}
    }
    index = index + 1;
  }
  return Option<usize>.none;
}

function callbackNativeType(
  in parameter: RawForeignParameter
): String {
  match (in parameter.canonicalNativeType) {
    some(typeName) => return typeName.copyBytes(0, typeName.byteLength);
    none => return parameter.nativeType.copyBytes(0, parameter.nativeType.byteLength);
  }
}

function rawContractFunctionExists(
  in contracts: RawForeignContractSet,
  in name: String
): boolean {
  for (const contract of contracts.functions) {
    if (contract.name == name) return true;
  }
  return false;
}

function copiedOptionalText(in value: Option<String>): Option<String> {
  return match (in value) {
    some(text) => Option.some(text.copyBytes(0, text.byteLength));
    none => Option<String>.none;
  };
}

function relativeObjCTypeName(
  in declarations: RawForeignModuleDeclarations,
  in typeName: String
): String {
  if (typeName == "id") return copy nativeObjCObjectTypeName;
  match (nativeFunctionSignature(typeName)) {
    some(signature) => {
      let parameterTypes = Array<String>();
      for (const parameterType of signature.parameterTypes) {
        parameterTypes.push(relativeObjCTypeName(
          declarations,
          parameterType
        ));
      }
      const localizedSignature = ModuleFunctionSignature({
        asynchronous: signature.asynchronous,
        executorAffinity: signature.executorAffinity.copyBytes(
          0,
          signature.executorAffinity.byteLength
        ),
        threadContract: signature.threadContract.copyBytes(
          0,
          signature.threadContract.byteLength
        ),
        typeParameters: Array<String>(),
        typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
        parameterModes: copy signature.parameterModes,
        parameterTypes,
        viewParameter: Option<usize>.none,
        invalidatesParameters: Array<usize>(),
        invalidatesLifetimes: Array<String>(),
        returnType: relativeObjCTypeName(
          declarations,
          signature.returnType
        ),
        errorType: signature.errorType.byteLength > 0
          ? relativeObjCTypeName(declarations, signature.errorType)
          : "",
      });
      return nativeFunctionTypeName(in localizedSignature);
    }
    none => {}
  }
  if (stringStartsWith(typeName, "__z_objc:error:")) {
    const target = typeName.copyBytes(15, typeName.byteLength);
    return relativeObjCTypeName(declarations, target);
  }
  // Null until the method fills it.
  if (stringStartsWith(typeName, "__z_objc:filled:")) {
    const target = typeName.copyBytes(16, typeName.byteLength);
    const relative = relativeObjCTypeName(declarations, target);
    return `${relative} | null`;
  }
  if (stringStartsWith(typeName, "__z_objc:nullable:")) {
    const target = typeName.copyBytes(18, typeName.byteLength);
    const relative = relativeObjCTypeName(declarations, target);
    return `${relative} | null`;
  }
  if (stringStartsWith(typeName, "__z_objc:nonnull:")) {
    const target = typeName.copyBytes(17, typeName.byteLength);
    return relativeObjCTypeName(declarations, target);
  }
  for (const interface_ of declarations.objectiveCInterfaces) {
    if (typeName == interface_.typeName) {
      return interface_.exportName.copyBytes(
        0,
        interface_.exportName.byteLength
      );
    }
  }
  for (const declaration of declarations.types) {
    if (typeName == declaration.typeName) {
      return declaration.qualifiedName.copyBytes(
        0,
        declaration.qualifiedName.byteLength
      );
    }
  }
  return typeName.copyBytes(0, typeName.byteLength);
}

function normalizedObjCAvailability(
  in availability: RawForeignObjCAvailability
): NativeForeignObjCAvailabilityContract {
  return NativeForeignObjCAvailabilityContract({
    platform: copiedOptionalText(availability.platform),
    introduced: copiedOptionalText(availability.introduced),
    deprecated: availability.deprecated,
    deprecatedVersion: copiedOptionalText(availability.deprecatedVersion),
    obsoleted: copiedOptionalText(availability.obsoleted),
    unavailable: availability.unavailable,
    message: copiedOptionalText(availability.message),
  });
}

function functionAvailability(
  in declarations: RawForeignModuleDeclarations, start: usize, count: usize
): Array<NativeForeignObjCAvailabilityContract> {
  let facts = Array<NativeForeignObjCAvailabilityContract>();
  let index: usize = 0;
  while (index < count) {
    const fact = view declarations.availability[start + index];
    facts.push(NativeForeignObjCAvailabilityContract({
      platform: copiedOptionalText(fact.platform),
      introduced: copiedOptionalText(fact.introduced),
      deprecated: fact.deprecated,
      deprecatedVersion: copiedOptionalText(fact.deprecatedVersion),
      obsoleted: copiedOptionalText(fact.obsoleted),
      unavailable: fact.unavailable,
      message: copiedOptionalText(fact.message),
    }));
    index = index + 1;
  }
  return facts;
}

function normalizedObjCPropertyAvailability(
  in availability: RawForeignObjCPropertyAvailability
): NativeForeignObjCAvailabilityContract {
  return NativeForeignObjCAvailabilityContract({
    platform: copiedOptionalText(availability.platform),
    introduced: copiedOptionalText(availability.introduced),
    deprecated: availability.deprecated,
    deprecatedVersion: copiedOptionalText(availability.deprecatedVersion),
    obsoleted: copiedOptionalText(availability.obsoleted),
    unavailable: availability.unavailable,
    message: copiedOptionalText(availability.message),
  });
}

function normalizedObjCParameter(
  in declarations: RawForeignModuleDeclarations,
  in parameter: RawForeignObjCParameter,
  in capability: String
): NativeForeignObjCParameterContract {
  let name = `argument${parameter.parameterIndex + 1}`;
  match (in parameter.name) {
    some(value) => name = value.copyBytes(0, value.byteLength);
    none => {}
  }
  let protocols = Array<String>();
  let protocolIndex: usize = 0;
  while (protocolIndex < parameter.protocolCount) {
    const protocol = view declarations.objectiveCParameterProtocols[
      parameter.protocolStart + protocolIndex
    ];
    protocols.push(protocol.copyBytes(0, protocol.byteLength));
    protocolIndex = protocolIndex + 1;
  }
  return NativeForeignObjCParameterContract({
    name,
    capability: capability.copyBytes(0, capability.byteLength),
    typeName: relativeObjCTypeName(declarations, parameter.typeName),
    nativeType: parameter.nativeType.copyBytes(
      0,
      parameter.nativeType.byteLength
    ),
    protocols,
    consumed: parameter.consumed,
  });
}

// What a contract says of the block a method takes at `parameterIndex`.
function blockContract(
  in declarations: RawForeignModuleDeclarations,
  in contracts: RawForeignContractSet,
  in method: RawForeignObjCMethod,
  in ownerType: String,
  parameterIndex: usize
): Option<RawForeignCallbackContract> {
  if (!isObjCBlock(declarations.objectiveCParameters[method.parameterStart + parameterIndex])) {
    return Option<RawForeignCallbackContract>.none;
  }
  for (const contract of contracts.functions) {
    if (
      contract.name != `${ownerType}.${method.baseName}`
      || !selectorMethodParametersMatch(declarations, method, contract)
    ) continue;
    for (const callback of contract.callbacks) {
      if (callback.parameter == contract.parameters[parameterIndex].name) return Option.some(copy callback);
    }
  }
  return Option<RawForeignCallbackContract>.none;
}

// The type of a function that any thread may call, several at once.
function anyThreadFunctionType(in typeName: String): String {
  match (nativeFunctionSignature(typeName)) {
    some(signature) => {
      let shared = copy signature;
      shared.threadContract = "thread.any";
      return nativeFunctionTypeName(in shared);
    }
    none => {}
  }
  return copy typeName;
}

function objcMethodParameterCapability(
  in declarations: RawForeignModuleDeclarations,
  in contracts: RawForeignContractSet,
  in method: RawForeignObjCMethod,
  in ownerType: String,
  parameterIndex: usize
): String {
  const native = view declarations.objectiveCParameters[method.parameterStart + parameterIndex];
  if (stringStartsWith(native.typeName, "__z_objc:filled:")) return "out";
  for (const contract of contracts.functions) {
    if (
      contract.name != `${ownerType}.${method.baseName}`
      || contract.parameters.length != method.parameterCount
    ) continue;
    const parameter = view contract.parameters[parameterIndex];
    if (parameter.capability == "in") return "in";
    return "value";
  }
  return "value";
}

function selectorCallbackABI(
  in declarations: RawForeignModuleDeclarations, in typeName: String, result: boolean
): String throws String {
  if (typeName == "void" && result) return "void";
  if (typeName == "boolean") return "bool";
  if (typeName == "i8") return "int8_t";
  if (typeName == "u8") return "uint8_t";
  if (typeName == "i16") return "int16_t";
  if (typeName == "u16") return "uint16_t";
  if (typeName == "i32") return "int32_t";
  if (typeName == "u32") return "uint32_t";
  if (typeName == "i64") return "int64_t";
  if (typeName == "u64") return "uint64_t";
  if (typeName == "isize") return "intptr_t";
  if (typeName == "usize") return "uintptr_t";
  if (typeName == "f32") return "float";
  if (typeName == "f64") return "double";
  for (const object of declarations.objectiveCInterfaces) {
    if (object.exportName == typeName && !result) return `${object.className} *`;
  }
  for (const named of declarations.types) {
    if (named.exportName != typeName) continue;
    if (named.kind == "enum" || named.kind == "scalar") return copy named.nativeName;
  }
  throw `unsupported selector callback type "${typeName}"; use scalars, native enums, void returns, or in borrowed imported Objective-C object parameters`;
}

function selectorCallbackObject(
  in declarations: RawForeignModuleDeclarations, in name: String
): boolean {
  if (stringStartsWith(name, "__z_objc:filled:") || stringStartsWith(name, "__z_objc:error:")) return false;
  if (name == "id" || name == nativeObjCObjectTypeName || stringStartsWith(name, "__z_objc:")) return true;
  for (const object of declarations.objectiveCInterfaces) {
    if (name == object.exportName || name == object.typeName) return true;
  }
  return false;
}

function selectorMethodParametersMatch(
  in declarations: RawForeignModuleDeclarations, in method: RawForeignObjCMethod,
  in contract: RawForeignFunctionContract
): boolean {
  if (contract.parameters.length != method.parameterCount) return false;
  let index: usize = 0;
  for (const parameter of contract.parameters) {
    match (in declarations.objectiveCParameters[method.parameterStart + index].name) {
      some(name) => if (parameter.name != name) return false;
      none => {}
    }
    index = index + 1;
  }
  return true;
}

// A contract refines the one method with its name and parameter names. Each
// block it takes needs a callback contract, and only an object can be borrowed.
function validateObjCMethodContract(
  in declarations: RawForeignModuleDeclarations, in contract: RawForeignFunctionContract, inout place: ContractPlace
): void throws String {
  let count: usize = 0;
  let found: usize = 0;
  for (const object of declarations.objectiveCInterfaces) {
    let index: usize = 0;
    while (index < object.methodCount) {
      const method = view declarations.objectiveCMethods[object.methodStart + index];
      if (contract.name == `${object.exportName}.${method.baseName}` && selectorMethodParametersMatch(declarations, method, contract)) {
        found = object.methodStart + index;
        count = count + 1;
      }
      index = index + 1;
    }
  }
  if (count == 0) {
    let names = "";
    for (const parameter of contract.parameters) {
      names = names.byteLength == 0 ? copy parameter.name : `${names}, ${parameter.name}`;
    }
    throw `declaration does not match an Objective-C method "${contract.name}" with parameters (${names})`;
  }
  if (count != 1) throw `declaration is ambiguous across Objective-C selectors for "${contract.name}"`;
  for (const buffer of contract.buffers) {
    place = ContractPlace({ line: buffer.line, column: buffer.column });
    throw `byte buffer "${buffer.name}" is on the Objective-C method "${contract.name}"; only functions take byte buffers yet`;
  }
  for (const callback of contract.callbacks) {
    let known = false;
    for (const parameter of contract.parameters) {
      if (parameter.name == callback.parameter) known = true;
    }
    if (known) continue;
    place = ContractPlace({ line: callback.line, column: callback.column });
    throw `callback contract names unknown parameter "${callback.parameter}" on "${contract.name}"`;
  }
  const method = view declarations.objectiveCMethods[found];
  let index: usize = 0;
  for (const parameter of contract.parameters) {
    const native = view declarations.objectiveCParameters[method.parameterStart + index];
    index = index + 1;
    let refined = false;
    // normalizedSelectorCallbacks checks a selector and its target.
    let selector = false;
    for (const callback of contract.callbacks) {
      if (callback.target == parameter.name) selector = true;
      if (callback.parameter != parameter.name) continue;
      refined = true;
      const typed = match (in callback.selectorSignature) { some(_) => true; none => false; };
      if (callback.target.byteLength > 0 || typed) {
        selector = true;
      } else if (native.nativeType == "SEL") {
        place = ContractPlace({ line: callback.line, column: callback.column });
        throw "a selector callback requires both target <parameter>; and an inline type @thread(main) (...) => ...;";
      } else {
        try validateObjCBlockCallback(callback, native, inout place);
      }
    }
    place = ContractPlace({ line: parameter.line, column: parameter.column });
    if (selector) continue;
    if (isObjCBlock(native)) {
      if (!refined) {
        throw `Objective-C block parameter "${parameter.name}" requires a callback contract, such as \`callback ${parameter.name} { thread any; invoked once; }\``;
      }
      // clang's type for a parameter leaves out NS_NOESCAPE.
      if (parameter.capability != "move") throw `escaping Objective-C block "${parameter.name}" requires move`;
      continue;
    }
    const borrowed = parameter.capability == "in" && selectorCallbackObject(declarations, native.typeName);
    const filled = parameter.capability == "out" && stringStartsWith(native.typeName, "__z_objc:filled:");
    if (parameter.capability != "value" && !borrowed && !filled) {
      throw `Objective-C parameter "${parameter.name}" cannot use ${parameter.capability} with native type "${native.nativeType}"`;
    }
  }
}

function isObjCBlock(in parameter: RawForeignObjCParameter): boolean {
  return match (nativeFunctionSignature(parameter.typeName)) { some(_) => true; none => false; };
}

function validateObjCBlockCallback(
  in callback: RawForeignCallbackContract, in native: RawForeignObjCParameter, inout place: ContractPlace
): void throws String {
  place = ContractPlace({ line: callback.line, column: callback.column });
  if (!isObjCBlock(native)) throw `callback contract parameter "${callback.parameter}" is not an Objective-C block`;
  if (callback.context.byteLength > 0 || callback.release.byteLength > 0) {
    throw `Objective-C block "${callback.parameter}" is ARC-owned and cannot declare context or deinit parameters`;
  }
  if (callback.thread.byteLength == 0) {
    throw `Objective-C block "${callback.parameter}" requires an explicit thread guarantee: \`thread caller;\` or \`thread any;\``;
  }
}

function normalizedSelectorCallbacks(
  in declarations: RawForeignModuleDeclarations, in method: RawForeignObjCMethod,
  in ownerType: String, in contracts: RawForeignContractSet,
  inout place: ContractPlace
): Array<ModuleObjCSelectorCallbackSignature> throws String {
  let result = Array<ModuleObjCSelectorCallbackSignature>();
  for (const contract of contracts.functions) {
    if (contract.name != `${ownerType}.${method.baseName}` || contract.parameters.length != method.parameterCount) continue;
    if (!selectorMethodParametersMatch(declarations, method, contract)) continue;
    for (const callback of contract.callbacks) {
      let hasSignature = false;
      match (in callback.selectorSignature) { some(_) => hasSignature = true; none => {} }
      if (callback.target.byteLength == 0 && !hasSignature) continue;
      place = ContractPlace({ line: callback.line, column: callback.column });
      const selectorIndex = try contractParameterIndex(contract.parameters, callback.parameter);
      const selector = view declarations.objectiveCParameters[method.parameterStart + selectorIndex];
      if (selector.nativeType != "SEL") throw `selector callback "${callback.parameter}" requires a native SEL parameter`;
      if (callback.target.byteLength == 0 || !hasSignature) throw "a selector callback requires both target <parameter>; and an inline type @thread(main) (...) => ...;";
      if (callback.context.byteLength > 0 || callback.release.byteLength > 0 || callback.thread.byteLength > 0 || contract.asyncCallback.byteLength > 0) {
        throw "a selector callback cannot mix target/type with context, deinit, thread, or async projection facts; delivery is chosen by native registration";
      }
      if (contract.returnNullable || contract.resultOwnership.byteLength > 0 || contract.resultBorrowedFrom.byteLength > 0 || contract.invalidates.length > 0) {
        throw "selector callback registration cannot also project result ownership, nullability, or invalidation in this tier";
      }
      const targetIndex = try contractParameterIndex(contract.parameters, callback.target);
      const target = view declarations.objectiveCParameters[method.parameterStart + targetIndex];
      if (targetIndex == selectorIndex || !selectorCallbackObject(declarations, target.typeName)) {
        throw `selector target "${callback.target}" must be an Objective-C object parameter`;
      }
      let index: usize = 0;
      while (index < contract.parameters.length) {
        const parameter = view contract.parameters[index];
        const native = view declarations.objectiveCParameters[method.parameterStart + index];
        match (in native.name) {
          some(name) => if (name != parameter.name) throw `declaration parameter "${parameter.name}" does not match native parameter "${name}"`;
          none => {}
        }
        if (index == selectorIndex || index == targetIndex) {
          if (parameter.capability != "value" || parameter.nullable || parameter.nullOnly || parameter.release.byteLength > 0 || parameter.fixedValue.byteLength > 0 || native.consumed) {
            throw "selector registration requires ordinary target and SEL parameters, without consuming, nullable, fixed, or release projections";
          }
        }
        index = index + 1;
      }
      const signature = match (in callback.selectorSignature) { some(value) => copy value; none => throw "missing selector callback signature"; };
      let nativeTypes = Array<String>();
      index = 0;
      for (const typeName of signature.parameterTypes) {
        nativeTypes.push(try selectorCallbackABI(declarations, typeName, false));
        const borrowed = selectorCallbackObject(declarations, typeName);
        if ((borrowed && signature.parameterModes[index] != "in") || (!borrowed && signature.parameterModes[index] != "value")) {
          throw "selector callback parameter requires in for a borrowed Objective-C object, and value passing for a scalar or native value";
        }
        index = index + 1;
      }
      const nativeReturnType = try selectorCallbackABI(declarations, signature.returnType, true);
      result.push(ModuleObjCSelectorCallbackSignature({
        selectorParameter: selectorIndex, targetParameter: targetIndex, signature,
        nativeReturnType, nativeParameterTypes: nativeTypes, cardinality: copy callback.cardinality,
      }));
    }
  }
  return result;
}

function normalizedObjCMethod(
  in declarations: RawForeignModuleDeclarations,
  in method: RawForeignObjCMethod,
  in ownerType: String,
  in contracts: RawForeignContractSet,
  inout place: ContractPlace
): NativeForeignObjCMethodContract throws String {
  const selectorCallbacks = try normalizedSelectorCallbacks(declarations, method, ownerType, contracts, inout place);
  let parameters = Array<NativeForeignObjCParameterContract>();
  let thrown = "";
  // Paired selector evidence is validated at the call, not erased into SEL.
  let representable = method.returnTypeName.byteLength > 0;
  let parameterIndex: usize = 0;
  while (parameterIndex < method.parameterCount) {
    const raw = view declarations.objectiveCParameters[method.parameterStart + parameterIndex];
    if (stringStartsWith(raw.typeName, "__z_objc:error:")) {
      thrown = relativeObjCTypeName(declarations, raw.typeName);
      break;
    }
    const capability = objcMethodParameterCapability(
      declarations,
      contracts,
      method,
      ownerType,
      parameterIndex
    );
    let parameter = normalizedObjCParameter(
      declarations,
      declarations.objectiveCParameters[
        method.parameterStart + parameterIndex
      ],
      in capability
    );
    match (blockContract(declarations, contracts, method, ownerType, parameterIndex)) {
      some(callback) => {
        parameter.blockThread = copy callback.thread;
        parameter.blockOnce = callback.cardinality == "once";
        if (callback.thread == "any") {
          const anyThread = anyThreadFunctionType(parameter.typeName);
          parameter.typeName = copy anyThread;
        }
      }
      none => {}
    }
    if (parameter.typeName.byteLength == 0) representable = false;
    parameters.push(move parameter);
    parameterIndex = parameterIndex + 1;
  }
  let availability = Array<NativeForeignObjCAvailabilityContract>();
  let availabilityIndex: usize = 0;
  while (availabilityIndex < method.availabilityCount) {
    availability.push(normalizedObjCAvailability(
      declarations.objectiveCAvailability[
        method.availabilityStart + availabilityIndex
      ]
    ));
    availabilityIndex = availabilityIndex + 1;
  }
  let returnType = relativeObjCTypeName(
    declarations,
    method.returnTypeName
  );
  if (method.returnsInstanceType) {
    returnType = isNullableTypeName(returnType)
      ? `${ownerType} | null`
      : ownerType.copyBytes(0, ownerType.byteLength);
  }
  // `NO` and null are the failure, so neither is a result.
  if (thrown.byteLength > 0) {
    const result = nullableTargetType(returnType);
    returnType = result.byteLength > 0 ? copy result : "void";
  }
  let asyncCallbackParameter = method.asyncCallbackParameter;
  let asyncResultParameter = method.asyncResultParameter;
  let asyncErrorParameter = method.asyncErrorParameter;
  for (const contract of contracts.functions) {
    if (
      contract.name != `${ownerType}.${method.baseName}`
      || contract.parameters.length != method.parameterCount
      || contract.asyncCallback.byteLength == 0
    ) continue;
    place = ContractPlace({ line: contract.line, column: contract.column });
    let callbackIndex = method.parameterCount;
    let contractParameterIndex: usize = 0;
    while (contractParameterIndex < contract.parameters.length) {
      if (
        contract.parameters[contractParameterIndex].name
          == contract.asyncCallback
      ) {
        callbackIndex = contractParameterIndex;
        break;
      }
      contractParameterIndex = contractParameterIndex + 1;
    }
    if (callbackIndex >= method.parameterCount) {
      throw `async contract names unknown callback parameter "${contract.asyncCallback}" on "${contract.name}"`;
    }
    if (callbackIndex + 1 != method.parameterCount) {
      throw `async callback "${contract.asyncCallback}" must be the terminal native parameter in the first projection tier`;
    }
    if (contract.parameters[callbackIndex].capability != "move") {
      throw `async callback "${contract.asyncCallback}" must be an escaping move block`;
    }
    let callbackContractIndex = contract.callbacks.length;
    let callbackCandidate: usize = 0;
    while (callbackCandidate < contract.callbacks.length) {
      if (
        contract.callbacks[callbackCandidate].parameter
          == contract.asyncCallback
      ) {
        callbackContractIndex = callbackCandidate;
        break;
      }
      callbackCandidate = callbackCandidate + 1;
    }
    if (callbackContractIndex >= contract.callbacks.length) {
      throw `async callback "${contract.asyncCallback}" must name a declared Objective-C block callback`;
    }
    const callbackContract = view contract.callbacks[callbackContractIndex];
    if (
      callbackContract.thread != "caller"
      && callbackContract.thread != "any"
    ) {
      throw `async callback "${contract.asyncCallback}" requires a caller or any thread guarantee`;
    }
    if (callbackContract.cardinality != "once") {
      throw `async callback "${contract.asyncCallback}" requires invoked once`;
    }
    if (method.returnTypeName != "void") {
      throw `an async Objective-C projection currently requires ${contract.name} to return void`;
    }
    const rawCallbackParameter = view declarations.objectiveCParameters[
      method.parameterStart + callbackIndex
    ];
    const callbackSignature = match (nativeFunctionSignature(
      rawCallbackParameter.typeName
    )) {
      some(signature) => signature;
      none => throw `async callback "${contract.asyncCallback}" must name an Objective-C block parameter`;
    };
    if (callbackSignature.returnType != "void") {
      throw `an async Objective-C projection currently requires its callback to return void`;
    }
    const expanded = contract.asyncBindings.length > 0;
    if (
      !expanded
      && callbackSignature.parameterTypes.length > 1
    ) {
      throw `an async Objective-C projection currently supports zero or one callback value, found ${callbackSignature.parameterTypes.length}`;
    }
    if (
      expanded
      && callbackSignature.parameterTypes.length
        != contract.asyncBindings.length
    ) {
      throw `async callback projection declares ${contract.asyncBindings.length} bindings, but the native block receives ${callbackSignature.parameterTypes.length}`;
    }
    let resultIndex = callbackSignature.parameterTypes.length;
    if (!expanded && callbackSignature.parameterTypes.length == 1) {
      resultIndex = 0;
    } else if (contract.asyncReturnBinding.byteLength > 0) {
      let bindingIndex: usize = 0;
      while (bindingIndex < contract.asyncBindings.length) {
        if (
          contract.asyncBindings[bindingIndex]
            == contract.asyncReturnBinding
        ) {
          resultIndex = bindingIndex;
          break;
        }
        bindingIndex = bindingIndex + 1;
      }
    }
    let errorIndex = callbackSignature.parameterTypes.length;
    if (contract.asyncThrowBinding.byteLength > 0) {
      let bindingIndex: usize = 0;
      while (bindingIndex < contract.asyncBindings.length) {
        if (
          contract.asyncBindings[bindingIndex]
            == contract.asyncThrowBinding
        ) {
          errorIndex = bindingIndex;
          break;
        }
        bindingIndex = bindingIndex + 1;
      }
    }
    if (
      resultIndex < callbackSignature.parameterTypes.length
      && resultIndex == errorIndex
    ) {
      throw "the same async callback binding cannot be both returned and thrown";
    }
    if (errorIndex < callbackSignature.parameterTypes.length) {
      const errorType = view callbackSignature.parameterTypes[errorIndex];
      if (!stringStartsWith(errorType, "__z_objc:nullable:")) {
        throw `the first typed async projection tier requires a nullable Objective-C error reference, found "${errorType}"`;
      }
    }
    asyncCallbackParameter = Option.some(callbackIndex);
    asyncResultParameter = resultIndex
        < callbackSignature.parameterTypes.length
      ? Option.some(resultIndex)
      : Option<usize>.none;
    asyncErrorParameter = errorIndex
        < callbackSignature.parameterTypes.length
      ? Option.some(errorIndex)
      : Option<usize>.none;
  }
  let executorAffinity = "";
  match (in method.executorAffinity) {
    some(affinity) => {
      if (affinity == "main") executorAffinity = "thread.main";
      else executorAffinity = affinity.copyBytes(0, affinity.byteLength);
    }
    none => {}
  }
  // A `.zd` `@thread(main) export function Type.method(...): _;` marks a
  // method the header leaves unannotated.
  for (const contract of contracts.functions) {
    if (contract.name == `${ownerType}.${method.baseName}` && contract.parameters.length == method.parameterCount
      && contract.executorAffinity.byteLength > 0) executorAffinity = copy contract.executorAffinity;
  }
  return NativeForeignObjCMethodContract({
    selectorCallbacks,
    name: method.baseName.copyBytes(0, method.baseName.byteLength),
    selector: method.selector.copyBytes(0, method.selector.byteLength),
    instance: method.instance,
    returnsInstanceType: method.returnsInstanceType,
    designatedInitializer: method.designatedInitializer,
    requiresSuper: method.requiresSuper,
    direct: method.direct,
    consumesSelf: method.consumesSelf,
    variadic: method.variadic,
    returnType,
    errorType: thrown,
    nativeReturnType: method.returnNativeType.copyBytes(
      0,
      method.returnNativeType.byteLength
    ),
    // Keep the ABI result before instancetype or async result projection.
    nativeResultType: relativeObjCTypeName(declarations, method.returnTypeName),
    required: method.required,
    executorAffinity,
    parameters,
    availability,
    asyncCallbackParameter,
    asyncResultParameter,
    asyncErrorParameter,
    representable,
  });
}

function normalizedObjCMethods(
  in declarations: RawForeignModuleDeclarations,
  methodStart: usize,
  methodCount: usize,
  in ownerType: String,
  in contracts: RawForeignContractSet,
  inout place: ContractPlace
): Array<NativeForeignObjCMethodContract> throws String {
  let methods = Array<NativeForeignObjCMethodContract>();
  let methodIndex: usize = 0;
  while (methodIndex < methodCount) {
    methods.push(try normalizedObjCMethod(
      declarations,
      declarations.objectiveCMethods[methodStart + methodIndex],
      ownerType,
      contracts,
      inout place
    ));
    methodIndex = methodIndex + 1;
  }
  return methods;
}

function normalizedObjCProperty(
  in declarations: RawForeignModuleDeclarations,
  in property: RawForeignObjCProperty
): NativeForeignObjCPropertyContract {
  let setter = "";
  match (in property.setter) {
    some(value) => setter = value.copyBytes(0, value.byteLength);
    none => {}
  }
  let protocols = Array<String>();
  let protocolIndex: usize = 0;
  while (protocolIndex < property.protocolCount) {
    const protocol = view declarations.objectiveCPropertyProtocols[
      property.protocolStart + protocolIndex
    ];
    protocols.push(protocol.copyBytes(0, protocol.byteLength));
    protocolIndex = protocolIndex + 1;
  }
  let availability = Array<NativeForeignObjCAvailabilityContract>();
  let availabilityIndex: usize = 0;
  while (availabilityIndex < property.availabilityCount) {
    availability.push(normalizedObjCPropertyAvailability(
      declarations.objectiveCPropertyAvailability[
        property.availabilityStart + availabilityIndex
      ]
    ));
    availabilityIndex = availabilityIndex + 1;
  }
  let executorAffinity = "";
  match (in property.executorAffinity) {
    some(affinity) => {
      if (affinity == "main") executorAffinity = "thread.main";
      else executorAffinity = affinity.copyBytes(0, affinity.byteLength);
    }
    none => {}
  }
  const typeName = relativeObjCTypeName(
    declarations,
    property.typeName
  );
  return NativeForeignObjCPropertyContract({
    name: property.name.copyBytes(0, property.name.byteLength),
    getter: property.getter.copyBytes(0, property.getter.byteLength),
    setter,
    instance: !property.classProperty,
    readonlyProperty: property.readonlyProperty,
    ownership: property.ownership.copyBytes(0, property.ownership.byteLength),
    typeName,
    nativeType: property.nativeType.copyBytes(
      0,
      property.nativeType.byteLength
    ),
    protocols,
    executorAffinity,
    availability,
    representable: property.typeName.byteLength > 0,
  });
}

function normalizedObjCProperties(
  in declarations: RawForeignModuleDeclarations,
  propertyStart: usize,
  propertyCount: usize
): Array<NativeForeignObjCPropertyContract> {
  let properties = Array<NativeForeignObjCPropertyContract>();
  let propertyIndex: usize = 0;
  while (propertyIndex < propertyCount) {
    properties.push(normalizedObjCProperty(
      declarations,
      declarations.objectiveCProperties[propertyStart + propertyIndex]
    ));
    propertyIndex = propertyIndex + 1;
  }
  return properties;
}

function contractExecutorAffinity(
  in contracts: RawForeignContractSet,
  in publicName: String,
  in nativeName: String
): String {
  for (const contract of contracts.types) {
    if (
      contract.executorAffinity.byteLength > 0
      && (contract.name == publicName || contract.name == nativeName)
    ) return contract.executorAffinity.copyBytes(
      0,
      contract.executorAffinity.byteLength
    );
  }
  return "";
}

function normalizedObjCInterfaces(
  in declarations: RawForeignModuleDeclarations,
  in contracts: RawForeignContractSet,
  inout place: ContractPlace
): Array<NativeForeignObjCInterfaceContract> throws String {
  let interfaces = Array<NativeForeignObjCInterfaceContract>();
  for (const declaration of declarations.objectiveCInterfaces) {
    let availability = Array<NativeForeignObjCAvailabilityContract>();
    for (const item of declaration.availability) {
      availability.push(NativeForeignObjCAvailabilityContract({
        platform: copiedOptionalText(item.platform),
        introduced: copiedOptionalText(item.introduced),
        deprecated: item.deprecated,
        deprecatedVersion: copiedOptionalText(item.deprecatedVersion),
        obsoleted: copiedOptionalText(item.obsoleted),
        unavailable: item.unavailable,
        message: copiedOptionalText(item.message),
      }));
    }
    let superName = "";
    match (in declaration.superName) {
      some(name) => superName = name.copyBytes(0, name.byteLength);
      none => {}
    }
    const undeclared = match (in declaration.sourceFile) { some(_) => false; none => true; };
    let executorAffinity = "";
    let threadShare = false;
    match (in declaration.executorAffinity) {
      some(affinity) => {
        if (affinity == "main") executorAffinity = "thread.main";
        else if (affinity == "any") threadShare = true;
        else executorAffinity = affinity.copyBytes(0, affinity.byteLength);
      }
      none => {}
    }
    const contractedAffinity = contractExecutorAffinity(
      contracts,
      declaration.exportName,
      declaration.className
    );
    if (contractedAffinity.byteLength > 0) {
      executorAffinity = contractedAffinity;
      threadShare = false;
    }
    for (const contract of contracts.types) {
      if (contract.name != declaration.exportName && contract.name != declaration.className) continue;
      if (!contract.threadShare && !contract.threadTransfer && !contract.threadDeinit) continue;
      place = ContractPlace({ line: contract.line, column: contract.column });
      if (contract.threadTransfer || contract.threadDeinit) {
        throw `Objective-C class "${contract.name}" takes only \`thread { share; }\`: any thread may already let go of its objects`;
      }
      if (executorAffinity == "thread.main") {
        throw `Objective-C class "${contract.name}" belongs to the main thread, so its objects cannot be shared across threads`;
      }
      threadShare = true;
    }
    interfaces.push(NativeForeignObjCInterfaceContract({
      name: declaration.exportName.copyBytes(
        0,
        declaration.exportName.byteLength
      ),
      nativeName: declaration.className.copyBytes(
        0,
        declaration.className.byteLength
      ),
      superName,
      subclassingRestricted: declaration.subclassingRestricted,
      undeclared,
      hasTypeId: hasTypeIdFunction(declarations, declaration.className),
      availability,
      executorAffinity,
      threadShare,
      methods: try normalizedObjCMethods(
        declarations,
        declaration.methodStart,
        declaration.methodCount,
        declaration.exportName,
        contracts,
        inout place
      ),
      properties: normalizedObjCProperties(
        declarations,
        declaration.propertyStart,
        declaration.propertyCount
      ),
    }));
  }
  return interfaces;
}

function normalizedObjCProtocols(
  in declarations: RawForeignModuleDeclarations,
  in contracts: RawForeignContractSet,
  inout place: ContractPlace
): Array<NativeForeignObjCProtocolContract> throws String {
  let protocols = Array<NativeForeignObjCProtocolContract>();
  for (const declaration of declarations.objectiveCProtocols) {
    let inherited = Array<String>();
    let inheritedIndex: usize = 0;
    while (inheritedIndex < declaration.inheritedCount) {
      const name = view declarations.objectiveCProtocolInheritance[
        declaration.inheritedStart + inheritedIndex
      ];
      inherited.push(name.copyBytes(0, name.byteLength));
      inheritedIndex = inheritedIndex + 1;
    }
    let executorAffinity = "";
    match (in declaration.executorAffinity) {
      some(affinity) => {
        if (affinity == "main") executorAffinity = "thread.main";
        else executorAffinity = affinity.copyBytes(0, affinity.byteLength);
      }
      none => {}
    }
    const contractedAffinity = contractExecutorAffinity(
      contracts,
      declaration.exportName,
      declaration.protocolName
    );
    if (contractedAffinity.byteLength > 0) {
      executorAffinity = contractedAffinity;
    }
    protocols.push(NativeForeignObjCProtocolContract({
      name: declaration.exportName.copyBytes(
        0,
        declaration.exportName.byteLength
      ),
      nativeName: declaration.protocolName.copyBytes(
        0,
        declaration.protocolName.byteLength
      ),
      inherited,
      executorAffinity,
      methods: try normalizedObjCMethods(
        declarations,
        declaration.methodStart,
        declaration.methodCount,
        declaration.exportName,
        contracts,
        inout place
      ),
    }));
  }
  return protocols;
}

function withoutPointer(in nativeType: String): String {
  const length = nativeType.byteLength;
  if (length < 2 || nativeType.byteAt(length - 1) != 42) return "";
  const end = nativeType.byteAt(length - 2) == 32 ? length - 2 : length - 1;
  return nativeType.copyBytes(0, end);
}

// Every interface of a header is a shared handle: COM counts its owners.
function collectInterfaceTypes(
  in declarations: RawForeignModuleDeclarations,
  inout types: Array<NativeForeignTypeContract>
): Map<String, usize> {
  let interfaces = Map<String, usize>();
  for (const declaration of declarations.types) {
    if (declaration.kind != "interface") continue;
    interfaces.set(copy declaration.nativeName, types.length);
    types.push(NativeForeignTypeContract({
      kind: "handle",
      name: copy declaration.qualifiedName,
      nativeName: `${declaration.nativeName} *`,
      canonicalNativeName: `struct ${declaration.nativeName} *`,
      underlyingType: "",
      layout: "opaque",
      resourceRelease: copy comRelease,
      resourceShare: copy comShare,
      fields: Array<NativeForeignFieldContract>(),
      viewOnly: false,
      discriminantMember: "",
      variants: Array<NativeForeignUnionVariant>(),
      fallback: "",
      parent: copy declaration.underlyingType,
      // An object is asked for an interface by its identity, such as IID_IUnknown.
      test: copy declaration.layout,
    }));
  }
  return interfaces;
}

// COM counts an object's owners the same way for every interface, so a contract
// has nothing to say about the type.
function refuseInterfaceContracts(
  in contracts: RawForeignContractSet,
  in interfaces: Map<String, usize>,
  inout place: ContractPlace
): void throws String {
  for (const contract of contracts.types) {
    place = ContractPlace({ line: contract.line, column: contract.column });
    if (interfaces.has(contract.name)) {
      throw `"${contract.name}" is a COM interface; Z takes its rules from the header, and a contract cannot change them`;
    }
  }
}

// Takes the lines about COM methods, such as `IStream.Commit`, out of
// `contracts`. What is left is about functions.
function takeComLines(
  inout contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations
): Array<RawForeignFunctionContract> {
  let interfaces = Set<String>();
  for (const declaration of declarations.types) {
    if (declaration.kind == "interface") interfaces.add(copy declaration.nativeName);
  }
  let methods = Array<RawForeignFunctionContract>();
  let functions = Array<RawForeignFunctionContract>();
  for (const contract of contracts.functions) {
    let dot: usize = 0;
    while (dot < contract.name.byteLength && contract.name.byteAt(dot) != 46) {
      dot = dot + 1;
    }
    const owner = contract.name.copyBytes(0, dot);
    if (dot < contract.name.byteLength && interfaces.has(owner)) methods.push(copy contract);
    else functions.push(copy contract);
  }
  if (methods.length > 0) contracts.functions = functions;
  return methods;
}

// Windows' two counted texts, which Z passes as a String: "hstring", "bstr", or
// "" for any other type.
function countedText(in nativeType: String, in resolved: String): String {
  const name = withoutLeadingConst(nativeType);
  if (name == "HSTRING" && pointerStarCount(resolved) == 1) return "hstring";
  const characters = withoutLeadingConst(resolved);
  if (name == "BSTR" && compactNativeType(characters) == "wchar_t*") return "bstr";
  return "";
}

// The counted text that an output of this type gives back.
function givenText(in nativeType: String, in resolved: String): String {
  const text = withoutPointer(nativeType);
  const characters = withoutPointer(resolved);
  return countedText(text, characters);
}

// It would drop the text that Z passes, and Z drops that itself.
const stringIsDropped = "an HSTRING is a String in Z, which drops it; WindowsDeleteString cannot be called";

// Z makes, reads, and drops a counted text with Windows' own functions, by the
// names that the header declares.
function requireTextFunctions(in declarations: RawForeignModuleDeclarations, in kind: String): void throws String {
  const hstring = kind == "hstring";
  const type = hstring ? "HSTRING" : "BSTR";
  const make = hstring ? "WindowsCreateString" : "SysAllocStringLen";
  const read = hstring ? "WindowsGetStringRawBuffer" : "SysStringLen";
  const drop = hstring ? "WindowsDeleteString" : "SysFreeString";
  let declared: usize = 0;
  for (const function_ of declarations.functions) {
    if (function_.qualifiedName == make || function_.qualifiedName == read || function_.qualifiedName == drop) {
      declared = declared + 1;
    }
  }
  if (declared == 3) return;
  throw `its ${type} is a String in Z, which needs ${make}, ${read}, and ${drop}, and the header does not declare them all`;
}

// The interface a resolved type points to, or "".
function pointedInterface(in types: Array<NativeForeignTypeContract>, in interfaces: Map<String, usize>, in resolved: String): String {
  const pointed = withoutPointer(resolved);
  const unqualified = withoutLeadingConst(pointed);
  if (!stringStartsWith(unqualified, "struct ")) return "";
  const name = unqualified.copyBytes(7, unqualified.byteLength);
  const known = interfaces.get(name);
  const place: usize = match (in known) {
    some(index) => index;
    none => types.length;
  };
  return place < types.length ? copy types[place].name : "";
}

// A pointer that Z can only pass on, such as HWND: its name, or "".
function passedHandleName(
  in nativeType: String,
  in resolved: String,
  inout types: Array<NativeForeignTypeContract>
): String {
  const handle = typedefHandleCanonical(nativeType, resolved);
  if (handle.byteLength == 0) return "";
  const recorded = attempt appendBorrowedHandleType(nativeType, resolved, inout types);
  match (recorded) {
    success => {}
    failure(_) => return "";
  }
  return handleSourceTypeName(types, nativeType, resolved, false);
}

// BOOL, as Windows' own headers or MinGW's spell it. It is an `int` in C.
function isWindowsBoolean(in nativeType: String): boolean {
  return nativeType == "BOOL" || nativeType == "WINBOOL";
}

// The type of the id that a parameter takes, or "". Windows' headers pass the id
// of an interface, a class, or a folder as a constant pointer to a constant
// GUID. A pointer without that last `const` may be to an array of them.
function identityTypeName(in declarations: RawForeignModuleDeclarations, in parameter: RawForeignParameter): String {
  const resolved = resolvedParameterType(parameter);
  if (compactNativeType(resolved) != "conststruct_GUID*const") return "";
  // Its typedefs, such as IID and CLSID, are one type in Z.
  for (const type of declarations.types) {
    if (type.kind != "record") continue;
    const record = match (in type.canonicalNativeName) {
      some(name) => copy name;
      none => "";
    };
    if (record == "_GUID") return copy type.qualifiedName;
  }
  return "";
}

// The type parameter of a call that gives the interface its caller names.
export const askedInterface: String = "T";

// Whether the last two parameters are an interface's id and the place for the
// object that has it. The header says nothing else about the object's type.
function asksForInterface(in parameters: Array<RawForeignParameter>, start: usize, count: usize): boolean {
  if (count < 2) return false;
  const asked = compactNativeType(parameters[start + count - 2].nativeType);
  const place = resolvedParameterType(parameters[start + count - 1]);
  return asked == "constIID*const" && compactNativeType(place) == "void**";
}

struct ComResult {
  typeName: String = "";
  kind: String = "";
  nativeType: String = "";
}

// What the last parameter of a COM call gives back, when it is an output: the
// type it points to is not `const`, and a pointer to an interface is an input.
// shortcut: a header doesn't say that a last pointer is an array, so one of
// numbers or structs reads as a single value. Contracts for methods would.
function comResult(
  in declarations: RawForeignModuleDeclarations,
  in interfaces: Map<String, usize>,
  in parameter: RawForeignParameter,
  inout types: Array<NativeForeignTypeContract>
): Option<ComResult> {
  const resolved = resolvedParameterType(parameter);
  if (stringStartsWith(resolved, "const ")) return Option.none;
  const output = withoutPointer(resolved);
  const single = pointedInterface(types, interfaces, resolved);
  if (output.byteLength == 0 || output == "void" || single.byteLength > 0) {
    return Option.none;
  }
  const written = withoutPointer(parameter.nativeType);
  const nativeType = written.byteLength > 0 ? copy written : copy output;
  // One character or byte is the start of a buffer that the caller owns.
  if (output == "wchar_t" || output == "char" || output == "signed char" || output == "unsigned char") return Option.none;
  const counted = countedText(nativeType, output);
  if (counted.byteLength > 0) {
    const callable = attempt requireTextFunctions(declarations, counted);
    return match (callable) {
      success => Option.some(ComResult({ typeName: "String", kind: counted, nativeType }));
      failure(_) => Option<ComResult>.none;
    };
  }
  if (compactNativeType(output) == "wchar_t*") {
    // It may be a BSTR, which is freed another way.
    if (written.byteLength == 0) return Option.none;
    return Option.some(ComResult({ typeName: "String", kind: "text", nativeType }));
  }
  if (isWindowsBoolean(nativeType)) return Option.some(ComResult({ typeName: "boolean", kind: "boolean", nativeType }));
  const object = pointedInterface(types, interfaces, output);
  if (object.byteLength > 0) return Option.some(ComResult({ typeName: object, kind: "object", nativeType }));
  const handle = passedHandleName(nativeType, output, inout types);
  if (handle.byteLength > 0) {
    return Option.some(ComResult({ typeName: `view ${handle}`, kind: "object", nativeType }));
  }
  const canonical = Option.some(copy output);
  const mapped = attempt foreignValueTypeName(declarations, types, nativeType, canonical);
  return match (mapped) {
    success(typeName) => Option.some(ComResult({ typeName, kind: "value", nativeType }));
    failure(_) => Option<ComResult>.none;
  };
}

function resolvedParameterType(in parameter: RawForeignParameter): String {
  return match (in parameter.resolvedNativeType) {
    some(text) => copy text;
    none => copy parameter.nativeType;
  };
}

function statusTypeName(in types: Array<NativeForeignTypeContract>): String {
  return match (normalizedForeignTypeIndex(types, "HRESULT")) {
    some(_) => "HRESULT";
    none => "i32";
  };
}

// The struct that a constant pointer leads to, or "". A header's `REF…` types
// add a last `const`, which says nothing about the struct.
function lentRecordName(
  in declarations: RawForeignModuleDeclarations,
  in parameter: RawForeignParameter,
  in types: Array<NativeForeignTypeContract>
): String {
  // A method's parameter has only its resolved type.
  let resolved = resolvedParameterType(parameter);
  if (stringEndsWith(resolved, "*const")) resolved = resolved.copyBytes(0, resolved.byteLength - 5);
  let raw = copy parameter;
  raw.canonicalNativeType = Option.some(resolved);
  match (parameterRecordPointer(declarations, raw)) {
    some(pointer) => {
      if (pointer.mutablePointer) return "";
      const name = copy declarations.types[pointer.typeIndex].qualifiedName;
      return match (normalizedForeignTypeIndex(types, name)) {
        some(index) => types[index].kind == "record" ? copy name : "";
        none => "";
      };
    }
    none => return "";
  }
}

// Why Z leaves out a COM method that takes `parameter`.
function untypedArgument(in parameter: RawForeignParameter, position: usize): String {
  const name = match (in parameter.name) {
    some(written) => `"${written}"`;
    none => `${position + 1}`;
  };
  return `argument ${name} (${parameter.nativeType}) has no type in Z`;
}

// What the line for a handler's Invoke says of each argument that C can leave
// out. The caller gives them, so nothing else about them can be written.
function handlerArgumentKinds(
  in line: RawForeignFunctionContract,
  in declarations: RawForeignModuleDeclarations,
  in interfaces: Map<String, usize>,
  in invoke: RawForeignCxxMember,
  inout types: Array<NativeForeignTypeContract>
): Array<String> throws String {
  let kinds = Array<String>();
  let afterStatus = false;
  let position: usize = 0;
  while (position < line.parameters.length && position < invoke.parameterCount) {
    const declared = view line.parameters[position];
    const parameter = view declarations.cxxMemberParameters[invoke.parameterStart + position];
    position = position + 1;
    const resolved = resolvedParameterType(parameter);
    const object = pointedInterface(types, interfaces, resolved);
    let pointer = object.byteLength > 0;
    const counted = countedText(parameter.nativeType, resolved);
    if (!pointer && counted.byteLength == 0) {
      const handle = passedHandleName(parameter.nativeType, resolved, inout types);
      pointer = handle.byteLength > 0;
    }
    if (parameter.nativeType == "HRESULT") afterStatus = true;
    if (!pointer) {
      if (declared.nullable || declared.nullOnly) {
        throw `argument "${declared.name}" of a handler cannot be null in Z; write ${declared.name}: _, and null text comes as an empty one`;
      }
      kinds.push("");
      continue;
    }
    if (declared.nullOnly) {
      throw `argument "${declared.name}" of a handler comes from its caller; write in ${declared.name}: _ | null`;
    }
    if (object.byteLength > 0 && afterStatus && !declared.nullable) {
      throw `argument "${declared.name}" is missing when the status is a failure; write in ${declared.name}: _ | null`;
    }
    kinds.push(declared.nullable ? "maybe" : "object");
  }
  return kinds;
}

// The type of the closure that `interfaceName` stands for, when Invoke is the
// interface's only method, or "". `handler` gets what generated C needs.
function comHandlerType(
  in declarations: RawForeignModuleDeclarations,
  in interfaces: Map<String, usize>,
  in interfaceName: String,
  inout types: Array<NativeForeignTypeContract>,
  inout handler: ModuleComHandler
): String throws String {
  let index: usize = 0;
  while (index < declarations.types.length
    && (declarations.types[index].kind != "interface" || declarations.types[index].qualifiedName != interfaceName)) {
    index = index + 1;
  }
  if (index == declarations.types.length || declarations.types[index].memberCount != 1) return "";
  const invoke = view declarations.cxxMembers[declarations.types[index].memberStart];
  if (invoke.name != "Invoke" || invoke.returnNativeType != "HRESULT") return "";
  handler.interfaceName = copy declarations.types[index].nativeName;
  const known = interfaces.get(handler.interfaceName);
  const place: usize = match (in known) {
    some(found) => found;
    none => types.length;
  };
  let told = Array<String>();
  if (place < types.length) {
    handler.identity = copy types[place].test;
    told = copy types[place].handlerArguments;
  }
  let modes = Array<String>();
  let parameterTypes = Array<String>();
  // What comes with a failed status is missing.
  let afterStatus = false;
  let position: usize = 0;
  while (position < invoke.parameterCount) {
    const parameter = view declarations.cxxMemberParameters[invoke.parameterStart + position];
    const resolved = resolvedParameterType(parameter);
    const object = pointedInterface(types, interfaces, resolved);
    let typeName = "";
    let kind = "value";
    const counted = countedText(parameter.nativeType, resolved);
    if (counted.byteLength > 0) {
      try requireTextFunctions(declarations, counted);
      typeName = "String";
      kind = counted;
    } else if (compactNativeType(resolved) == "constwchar_t*") {
      typeName = "String";
      kind = "text";
    } else if (isWindowsBoolean(parameter.nativeType)) {
      typeName = "boolean";
      kind = "boolean";
    } else if (parameter.nativeType == "HRESULT") {
      typeName = statusTypeName(types);
      afterStatus = true;
    } else if (object.byteLength > 0) {
      // An event without details passes null for them, as a bare IUnknown.
      kind = afterStatus || object == "IUnknown" ? "maybe" : "object";
      if (position < told.length) kind = copy told[position];
      typeName = kind == "maybe" ? `view ${object} | null` : `view ${object}`;
    } else {
      const handle = passedHandleName(parameter.nativeType, resolved, inout types);
      if (handle.byteLength > 0) {
        if (position < told.length) kind = copy told[position];
        typeName = kind == "object" ? `view ${handle}` : `view ${handle} | null`;
      } else {
        const value = attempt foreignValueTypeName(declarations, types, parameter.nativeType, parameter.canonicalNativeType);
        match (value) {
          success(name) => { typeName = name; }
          failure(_) => throw `its handler's ${untypedArgument(parameter, position)}`;
        }
      }
    }
    handler.parameters.push(`${kind}:${parameter.nativeType}`);
    parameterTypes.push(typeName);
    modes.push("value");
    position = position + 1;
  }
  const signature = ModuleFunctionSignature({
    asynchronous: false,
    executorAffinity: "",
    threadContract: "",
    typeParameters: Array<String>(),
    typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
    parameterModes: modes,
    parameterTypes,
    viewParameter: Option<usize>.none,
    invalidatesParameters: Array<usize>(),
    invalidatesLifetimes: Array<String>(),
    returnType: "void",
    errorType: statusTypeName(types),
  });
  return nativeFunctionTypeName(signature);
}

function comParameter(
  in declarations: RawForeignModuleDeclarations,
  in interfaces: Map<String, usize>,
  in parameter: RawForeignParameter,
  position: usize,
  // A line says that a constant pointer leads to one struct, not to an array.
  lends: boolean,
  inout types: Array<NativeForeignTypeContract>,
  inout call: ModuleComCall
): NativeForeignParameterContract throws String {
  const name = match (in parameter.name) {
    some(written) => copy written;
    none => `argument${position}`;
  };
  const resolved = resolvedParameterType(parameter);
  let typeName = "";
  let capability = "value";
  let kind = "value";
  const counted = countedText(parameter.nativeType, resolved);
  const identity = identityTypeName(declarations, parameter);
  if (counted.byteLength > 0) {
    try requireTextFunctions(declarations, counted);
    typeName = "cstring";
    kind = counted;
  } else if (compactNativeType(resolved) == "constwchar_t*") {
    typeName = "cstring";
    kind = "text";
  } else if (isWindowsBoolean(parameter.nativeType)) typeName = "boolean";
  else if (identity.byteLength > 0) {
    typeName = copy identity;
    capability = "in";
    kind = "address";
  } else {
    const object = pointedInterface(types, interfaces, resolved);
    const record = lentRecordName(declarations, parameter, types);
    let handler = ModuleComHandler({
      argument: position, interfaceName: "", identity: "", parameters: Array<String>(),
    });
    if (object.byteLength > 0) typeName = try comHandlerType(declarations, interfaces, object, inout types, inout handler);
    if (typeName.byteLength > 0) {
      kind = "handler";
      call.handlers.push(handler);
    } else if (object.byteLength > 0) typeName = object;
    // `LPCRECT` names a pointer to a struct, not a handle.
    else if (record.byteLength == 0) typeName = passedHandleName(parameter.nativeType, resolved, inout types);
    // Any other pointer is a handle once a declaration owns one.
    if (typeName.byteLength == 0) {
      const pointer = withoutLeadingConst(parameter.nativeType);
      const plain = withoutLeadingConst(resolved);
      typeName = handleSourceTypeName(types, pointer, plain, false);
    }
    if (typeName.byteLength > 0 && kind != "handler") capability = "in";
    else if (kind == "handler") capability = "move";
    else {
      const value = attempt foreignValueTypeName(declarations, types, parameter.nativeType, parameter.canonicalNativeType);
      match (value) {
        success(mapped) => { typeName = mapped; }
        failure(_) => {
          // A text that the method gives back, which nothing here can drop.
          const given = givenText(parameter.nativeType, resolved);
          if (given.byteLength > 0) try requireTextFunctions(declarations, given);
          if (record.byteLength == 0) throw `its ${untypedArgument(parameter, position)}`;
          if (!lends) {
            throw `its argument "${name}" (${parameter.nativeType}) may be one ${record} or an array of them; a .zd line with in ${name}: _ says it is one`;
          }
          typeName = copy record;
          capability = "in";
          kind = "address";
        }
      }
    }
  }
  const abiMode = kind == "address" ? "in" : capability == "in" ? "inValue" : "value";
  call.arguments.push(kind);
  return NativeForeignParameterContract({
    name,
    capability: copy capability,
    abiMode,
    typeName,
    nullOnly: false,
    fixedValue: "",
  });
}

// A parameter of a COM call that a contract line describes.
// An output whose handle the program owns: `out made: _ | null { deinit drop; }`.
function ownedComOutput(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  in called: String,
  in declared: RawForeignContractParameter,
  in parameter: RawForeignParameter,
  position: usize,
  inout types: Array<NativeForeignTypeContract>,
  inout call: ModuleComCall
): NativeForeignParameterContract throws String {
  const resolved = resolvedParameterType(parameter);
  const text = givenText(parameter.nativeType, resolved);
  if (text.byteLength > 0) {
    throw `output "${declared.name}" of "${called}" is a String, which Z already drops; leave deinit off`;
  }
  if (declared.capability == "out" && !declared.nullable) {
    throw `output "${declared.name}" is missing when the call fails; write out ${declared.name}: _ | null { deinit ${declared.release}; }`;
  }
  // A method's parameter has only its resolved type.
  let raw = copy parameter;
  const known = optionalNativeType(raw.canonicalNativeType);
  if (known.byteLength == 0) raw.canonicalNativeType = Option.some(resolved);
  let nativeType = "";
  let canonical = "";
  try recordOwnedOutput(contracts, declarations, called, declared, raw, inout nativeType, inout canonical, inout types);
  const typeName = handleSourceTypeName(types, nativeType, canonical, true);
  call.arguments.push("output");
  call.outputs.push(ModuleComOutput({ argument: position, kind: "object", nativeType }));
  return NativeForeignParameterContract({
    name: copy declared.name, capability: "out", abiMode: "out", typeName, nullOnly: false, fixedValue: "",
  });
}

function describedComParameter(
  in contracts: RawForeignContractSet,
  in called: String,
  in declared: RawForeignContractParameter,
  in declarations: RawForeignModuleDeclarations,
  in interfaces: Map<String, usize>,
  in parameter: RawForeignParameter,
  position: usize,
  inout types: Array<NativeForeignTypeContract>,
  inout call: ModuleComCall
): NativeForeignParameterContract throws String {
  match (in parameter.name) {
    some(written) => {
      if (written != declared.name) {
        throw `Z declaration parameter "${declared.name}" does not match Clang parameter "${written}"`;
      }
    }
    none => {}
  }
  if (declared.release.byteLength > 0) {
    return try ownedComOutput(contracts, declarations, called, declared, parameter, position, inout types, inout call);
  }
  if (declared.fixedValue.byteLength > 0
    || declared.literal.byteLength > 0 || declared.handleType.byteLength > 0) {
    throw `parameter "${declared.name}" of a COM call is written with _, null, | null, in, out, move, or deinit on an output, and nothing else yet`;
  }
  if (declared.nullOnly) {
    const resolved = resolvedParameterType(parameter);
    if (pointerStarCount(resolved) == 0) {
      throw `null-only foreign parameter "${declared.name}" requires a C pointer parameter`;
    }
    call.arguments.push("null");
    return NativeForeignParameterContract({
      name: copy declared.name, capability: "value", abiMode: "value", typeName: "null", nullOnly: true, fixedValue: "",
    });
  }
  if (declared.capability == "out") {
    const output = match (comResult(declarations, interfaces, parameter, inout types)) {
      some(found) => found;
      none => throw `parameter "${declared.name}" is not an output that Z can read, found ${parameter.nativeType}`;
    };
    const object = output.kind == "object";
    if (object && !declared.nullable) {
      throw `output "${declared.name}" is missing when the call fails; write out ${declared.name}: _ | null`;
    }
    if (!object && declared.nullable) throw `output "${declared.name}" is a ${output.typeName}, which cannot be null`;
    call.arguments.push("output");
    call.outputs.push(ModuleComOutput({ argument: position, kind: copy output.kind, nativeType: copy output.nativeType }));
    return NativeForeignParameterContract({
      name: copy declared.name,
      capability: "out",
      abiMode: "out",
      typeName: object ? `${output.typeName} | null` : copy output.typeName,
      nullOnly: false,
      fixedValue: "",
    });
  }
  const lends = declared.capability == "in";
  let mapped = try comParameter(declarations, interfaces, parameter, position, lends, inout types, inout call);
  // C reads text and an id through a pointer, and a line may leave `in` off.
  const text = mapped.typeName == "cstring";
  const address = mapped.abiMode == "in";
  if (declared.capability != mapped.capability && !(text && lends)
    && !(address && declared.capability == "value")) {
    throw mapped.capability == "value"
      ? `parameter "${declared.name}" is passed by value; write ${declared.name}: _`
      : `parameter "${declared.name}" requires the ${mapped.capability} capability`;
  }
  if (declared.nullable) {
    if (mapped.capability != "in" || address) {
      throw `parameter "${declared.name}" cannot be sometimes null; write ${declared.name}: null when it always is`;
    }
    mapped.typeName = `${mapped.typeName} | null`;
  }
  mapped.name = copy declared.name;
  return mapped;
}

// A COM call that a contract line describes. A line that leaves the output off
// keeps what Z makes of it. One that names it with `out` describes C's own
// function, whose result is the code.
function describedComFunction(
  in contracts: RawForeignContractSet,
  in contract: RawForeignFunctionContract,
  in declarations: RawForeignModuleDeclarations,
  in interfaces: Map<String, usize>,
  in name: String,
  in nativeName: String,
  in slot: String,
  in returned: String,
  in returnedCanonical: Option<String>,
  parameterStart: usize,
  parameterCount: usize,
  in parameters: Array<RawForeignParameter>,
  inout types: Array<NativeForeignTypeContract>
): NativeForeignFunctionContract throws String {
  if (nativeName == "WindowsDeleteString") throw copy stringIsDropped;
  if (contract.callbacks.length > 0 || contract.buffers.length > 0 || contract.resultOwnership.byteLength > 0
    || contract.resultRelease.byteLength > 0 || contract.invalidates.length > 0) {
    throw `a line for the COM call "${contract.name}" has no block: COM's rules say who owns an object, and what a handler or an array needs cannot be written yet`;
  }
  if (contract.successValues.length > 0) {
    throw `every code below zero fails a COM call; write void throws _; for "${contract.name}", or : HRESULT to get the code`;
  }
  if (contract.returnKind == "view-cstring") throw `the COM call "${contract.name}" does not return C text`;
  let namesOutput = false;
  for (const declared of contract.parameters) {
    if (declared.capability == "out") namesOutput = true;
  }
  const answers = returned == "HRESULT";
  const asks = answers && asksForInterface(parameters, parameterStart, parameterCount);
  // How many of C's parameters the result stands for.
  const covered: usize = asks ? 2 : 1;
  let result = ComResult({});
  if (asks) result = ComResult({ typeName: copy askedInterface, kind: "object", nativeType: "void *" });
  else if (answers && parameterCount > 0) {
    match (comResult(declarations, interfaces, parameters[parameterStart + parameterCount - 1], inout types)) {
      some(output) => { result = output; }
      none => {}
    }
  }
  const listed = contract.parameters.length;
  if (asks && listed + covered > parameterCount) {
    throw `a line for "${contract.name}" leaves off its last two parameters: the interface that a call names stands for them`;
  }
  const givesResult = result.kind.byteLength > 0 && (asks || !namesOutput) && listed + covered == parameterCount;
  if (listed != parameterCount && !givesResult) {
    throw `Z declaration for "${contract.name}" has ${listed} parameters but Clang reports ${parameterCount}`;
  }
  if (!givesResult && result.kind.byteLength > 0 && contract.parameters[listed - 1].capability != "out") {
    throw `"${contract.parameters[listed - 1].name}" is the output of "${contract.name}"; name it with out, or leave it off to get it as the result`;
  }
  let call = ModuleComCall({ slot: copy slot, status: answers, asks });
  let returnType = "void";
  const written = view contract.returnTypeName;
  if (givesResult) {
    if (contract.returnKind == "status" || written.byteLength > 0) {
      throw `"${contract.name}" gives its output as the result, so its line ends with _; to get the code, name the output with out`;
    }
    returnType = copy result.typeName;
    call.result = copy result.kind;
    call.resultType = copy result.nativeType;
    if (contract.returnNullable) {
      if (result.kind != "object") throw `the result of "${contract.name}" is a ${result.typeName}, which cannot be null`;
      returnType = `${returnType} | null`;
      call.result = "maybe";
    }
  } else {
    if (contract.returnNullable) throw `the result of "${contract.name}" cannot be null`;
    if (written.byteLength > 0 && (written != "HRESULT" || !answers)) {
      throw `"${contract.name}" returns ${returned}; write _ for its result`;
    }
    if (!answers) {
      if (contract.returnKind == "status") throw `"${contract.name}" returns ${returned}, not an HRESULT, so it cannot fail`;
      returnType = isWindowsBoolean(returned)
        ? "boolean"
        : try foreignValueTypeName(declarations, types, returned, returnedCanonical);
      if (returnType != "void") call.result = isWindowsBoolean(returned) ? "boolean" : "value";
    } else if (contract.returnKind != "status" && (namesOutput || written.byteLength > 0)) {
      call.status = false;
      call.result = "value";
      returnType = statusTypeName(types);
    }
  }
  let mapped = Array<NativeForeignParameterContract>();
  let index: usize = 0;
  while (index < listed) {
    mapped.push(try describedComParameter(contracts, contract.name, contract.parameters[index], declarations, interfaces,
      parameters[parameterStart + index], index, inout types, inout call));
    index = index + 1;
  }
  return comContract(name, nativeName, returnType, contract.executorAffinity, mapped, call, types);
}

// Whether a line for a plain function follows COM's rules: it leaves the output
// off, or gives a failure without naming the codes that succeed.
function isComLine(
  in contract: RawForeignFunctionContract,
  in declarations: RawForeignModuleDeclarations,
  in interfaces: Map<String, usize>,
  overloadIndex: usize,
  inout types: Array<NativeForeignTypeContract>
): boolean {
  const overload = view declarations.overloads[overloadIndex];
  if (overload.returnNativeType != "HRESULT" || declarations.cPlusPlus || overload.variadic) return false;
  if (asksForInterface(declarations.parameters, overload.parameterStart, overload.parameterCount)) return true;
  if (contract.returnKind == "status") return contract.successValues.length == 0;
  if (contract.parameters.length + 1 != overload.parameterCount) return false;
  const last = view declarations.parameters[overload.parameterStart + overload.parameterCount - 1];
  return match (comResult(declarations, interfaces, last, inout types)) {
    some(_) => true;
    none => false;
  };
}

function comContract(
  in name: String,
  in nativeName: String,
  in returnType: String,
  in executorAffinity: String,
  parameters: Array<NativeForeignParameterContract>,
  call: ModuleComCall,
  in types: Array<NativeForeignTypeContract>
): NativeForeignFunctionContract {
  return NativeForeignFunctionContract({
    name: copy name,
    nativeName: copy nativeName,
    returnType: copy returnType,
    errorType: call.status ? Option.some(statusTypeName(types)) : Option<String>.none,
    successValues: Array<String>(),
    parameters,
    callbacks: Array<NativeForeignCallbackContract>(),
    borrowedFromParameter: Option<usize>.none,
    invalidatesParameters: Array<usize>(),
    invalidatesLifetimes: Array<String>(),
    executorAffinity: copy executorAffinity,
    comCall: call,
  });
}

// A call that follows COM's rules: a negative HRESULT is thrown, and the last
// parameter, when it is an output, is the result.
function comFunction(
  in declarations: RawForeignModuleDeclarations,
  in interfaces: Map<String, usize>,
  in name: String,
  in nativeName: String,
  in slot: String,
  in returned: String,
  in returnedCanonical: Option<String>,
  parameterStart: usize,
  parameterCount: usize,
  in parameters: Array<RawForeignParameter>,
  inout types: Array<NativeForeignTypeContract>
): NativeForeignFunctionContract throws String {
  if (nativeName == "WindowsDeleteString") throw copy stringIsDropped;
  const status = returned == "HRESULT";
  let call = ModuleComCall({ slot: copy slot, status });
  let count = parameterCount;
  let returnType = "void";
  if (status) {
    if (asksForInterface(parameters, parameterStart, count)) {
      returnType = copy askedInterface;
      call.asks = true;
      call.result = "object";
      call.resultType = "void *";
      count = count - 2;
    } else if (count > 0) {
      const result = comResult(declarations, interfaces, parameters[parameterStart + count - 1], inout types);
      match (result) {
        some(output) => {
          returnType = copy output.typeName;
          call.result = copy output.kind;
          call.resultType = copy output.nativeType;
          count = count - 1;
        }
        none => {}
      }
    }
  } else if (isWindowsBoolean(returned)) {
    returnType = "boolean";
    call.result = "boolean";
  } else {
    const answer = attempt foreignValueTypeName(declarations, types, returned, returnedCanonical);
    match (answer) {
      success(typeName) => { returnType = typeName; }
      failure(_) => throw `its result (${returned}) has no type in Z`;
    }
    if (returnType != "void") call.result = "value";
  }
  let mapped = Array<NativeForeignParameterContract>();
  let index: usize = 0;
  while (index < count) {
    mapped.push(try comParameter(declarations, interfaces, parameters[parameterStart + index], index, false, inout types, inout call));
    index = index + 1;
  }
  return comContract(name, nativeName, returnType, "", mapped, call, types);
}

// The line for a method: the interface's own, or that of the nearest one it
// extends, whose table holds the same function. `lines.length` when none has.
function comLineFor(
  in lines: Array<RawForeignFunctionContract>,
  in places: Map<String, usize>,
  in interfaces: Map<String, usize>,
  in types: Array<NativeForeignTypeContract>,
  in interfaceName: String,
  in method: String
): usize {
  if (lines.length == 0) return 0;
  let owner = copy interfaceName;
  while (owner.byteLength > 0) {
    const name = `${owner}.${method}`;
    const found = places.get(name);
    const line: usize = match (in found) {
      some(position) => position;
      none => lines.length;
    };
    if (line < lines.length) return line;
    const known = interfaces.get(owner);
    const place: usize = match (in known) {
      some(index) => index;
      none => types.length;
    };
    if (place == types.length) return lines.length;
    owner = copy types[place].parent;
  }
  return lines.length;
}

// The methods of each interface, its parents' included. One that takes or
// gives something Z has no type for is left out, unless a line describes it.
function collectInterfaceMethods(
  in contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  in interfaces: Map<String, usize>,
  in lines: Array<RawForeignFunctionContract>,
  inout types: Array<NativeForeignTypeContract>,
  inout place: ContractPlace
): void throws String {
  let places = Map<String, usize>();
  let named = Array<boolean>();
  for (const line of lines) {
    places.set(copy line.name, named.length);
    named.push(false);
  }
  // A method that takes a handler needs to know what the handler's line says.
  for (const declaration of declarations.types) {
    if (lines.length == 0 || declaration.kind != "interface" || declaration.memberCount != 1) continue;
    const invoke = view declarations.cxxMembers[declaration.memberStart];
    if (invoke.name != "Invoke" || invoke.returnNativeType != "HRESULT") continue;
    const line = comLineFor(lines, places, interfaces, types, declaration.nativeName, "Invoke");
    if (line == lines.length) continue;
    place = ContractPlace({ line: lines[line].line, column: lines[line].column });
    const kinds = try handlerArgumentKinds(lines[line], declarations, interfaces, invoke, inout types);
    const known = interfaces.get(declaration.nativeName);
    const handler: usize = match (in known) {
      some(found) => found;
      none => types.length;
    };
    if (handler < types.length) types[handler].handlerArguments = kinds;
  }
  for (const declaration of declarations.types) {
    if (declaration.kind != "interface") continue;
    let leftOut = Array<ModuleLeftOutMethod>();
    let methods = Array<NativeForeignFunctionContract>();
    let index: usize = 0;
    while (index < declaration.memberCount) {
      const member = view declarations.cxxMembers[declaration.memberStart + index];
      index = index + 1;
      const line = comLineFor(lines, places, interfaces, types, declaration.nativeName, member.name);
      if (line < lines.length) {
        named[line] = true;
        place = ContractPlace({ line: lines[line].line, column: lines[line].column });
        if (member.variadic) throw `"${lines[line].name}" takes any number of C arguments, which a COM line cannot describe`;
        methods.push(try describedComFunction(contracts, lines[line], declarations, interfaces, member.name, member.nativeName,
          member.nativeName, member.returnNativeType, member.returnCanonicalNativeType, member.parameterStart,
          member.parameterCount, declarations.cxxMemberParameters, inout types));
        continue;
      }
      if (member.variadic) {
        leftOut.push(ModuleLeftOutMethod({ name: copy member.name, reason: "it takes any number of C arguments" }));
        continue;
      }
      const method = attempt comFunction(declarations, interfaces, member.name, member.nativeName, member.nativeName,
        member.returnNativeType, member.returnCanonicalNativeType, member.parameterStart, member.parameterCount,
        declarations.cxxMemberParameters, inout types);
      match (method) {
        success(contract) => methods.push(contract);
        failure(reason) => leftOut.push(ModuleLeftOutMethod({ name: copy member.name, reason }));
      }
    }
    const known = interfaces.get(declaration.nativeName);
    const owner: usize = match (in known) {
      some(found) => found;
      none => types.length;
    };
    if (owner < types.length) {
      types[owner].methods = methods;
      types[owner].leftOutMethods = leftOut;
    }
  }
  let unnamed: usize = 0;
  while (unnamed < lines.length) {
    if (!named[unnamed]) {
      place = ContractPlace({ line: lines[unnamed].line, column: lines[unnamed].column });
      throw `the header has no COM method "${lines[unnamed].name}"`;
    }
    unnamed = unnamed + 1;
  }
}

export function normalizeForeignContracts(
  contracts: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  in expectedModuleSpecifier: String
): NativeForeignContractSet throws String {
  let place = ContractPlace({});
  return try normalizeForeignContractsAt(contracts, declarations, expectedModuleSpecifier, inout place);
}

// As normalizeForeignContracts, leaving in `place` the declaration that failed.
export function normalizeForeignContractsAt(
  written: RawForeignContractSet,
  in declarations: RawForeignModuleDeclarations,
  in expectedModuleSpecifier: String,
  inout place: ContractPlace
): NativeForeignContractSet throws String {
  let contracts = move written;
  const comLines = takeComLines(inout contracts, declarations);
  if (contracts.moduleSpecifier != expectedModuleSpecifier) {
    throw `Z declaration module "${contracts.moduleSpecifier}" does not match imported header "${expectedModuleSpecifier}"`;
  }
  let types = Array<NativeForeignTypeContract>();
  for (const declaration of declarations.types) {
    if (
      declaration.kind != "enum"
      && declaration.kind != "scalar"
    ) continue;
    types.push(normalizedForeignType(
      declaration,
      "",
      Array<NativeForeignFieldContract>(),
      false,
      contracts
    ));
  }
  let recordAdded = true;
  while (recordAdded) {
    recordAdded = false;
    for (const declaration of declarations.types) {
      if (
        declaration.kind != "record"
        || (
          declaration.layout != "struct"
          && declaration.layout != "union"
        )
      ) continue;
      match (normalizedForeignTypeIndex(types, declaration.qualifiedName)) {
        some(_) => continue;
        none => {}
      }
      const resourceRelease = try resourceReleaseForType(
        contracts,
        declaration
      );
      let fields = Array<NativeForeignFieldContract>();
      let compatible = true;
      let hiddenField = false;
      let fieldIndex: usize = 0;
      while (fieldIndex < declaration.fieldCount) {
        const rawField = view declarations.fields[
          declaration.fieldStart + fieldIndex
        ];
        const represented = appendRepresentableForeignField(
          declarations,
          types,
          rawField.name,
          rawField.typeName,
          inout fields
        );
        if (!represented && declaration.layout == "struct") {
          if (resourceRelease.byteLength == 0) {
            hiddenField = true;
          }
        }
        fieldIndex = fieldIndex + 1;
      }
      if (!compatible) continue;
      types.push(normalizedForeignType(
        declaration,
        resourceRelease,
        fields,
        declaration.layout == "struct"
          && resourceRelease.byteLength == 0
          && hiddenField,
        contracts
      ));
      recordAdded = true;
    }
  }
  // C++ value types: their members may name any type normalized above or
  // another value type, so members are mapped once every value type exists.
  let firstValueType = types.length;
  for (const declaration of declarations.types) {
    if (declaration.kind != "value") continue;
    let valueType = normalizedForeignType(
      declaration,
      "",
      Array<NativeForeignFieldContract>(),
      false,
      contracts
    );
    match (in declaration.executorAffinity) {
      some(affinity) => {
        if (valueType.executorAffinity.byteLength == 0) {
          valueType.executorAffinity = affinity == "main"
            ? "thread.main"
            : affinity.copyBytes(0, affinity.byteLength);
        }
      }
      none => {}
    }
    valueType.lifecycleCopy = declaration.lifecycleCopy;
    valueType.lifecycleMove = declaration.lifecycleMove;
    valueType.threadTransfer = declaration.threadTransfer;
    valueType.threadShare = declaration.threadShare;
    valueType.threadDeinit = declaration.threadDeinit;
    types.push(move valueType);
  }
  let cxxValueIndex = firstValueType;
  for (const declaration of declarations.types) {
    if (declaration.kind != "value") continue;
    const members = normalizedCxxMembers(declarations, types, declaration);
    types[cxxValueIndex].members = move members;
    cxxValueIndex = cxxValueIndex + 1;
  }
  const interfaces = collectInterfaceTypes(declarations, inout types);
  try refuseInterfaceContracts(contracts, interfaces, inout place);
  try collectInterfaceMethods(contracts, declarations, interfaces, comLines, inout types, inout place);
  place = ContractPlace({});
  try validateValueLifecycleContracts(contracts, declarations, inout place);
  try validateResourceContracts(contracts, declarations, types, inout place);
  try collectSharedHandleTypes(contracts, declarations, inout types, inout place);
  try collectChildHandleTypes(contracts, declarations, false, inout types, inout place);
  try collectOwnedHandleTypes(contracts, declarations, inout types, inout place);
  try collectBorrowedHandleTypes(contracts, declarations, inout types, inout place);
  try collectCallbackHandleTypes(contracts, declarations, inout types, inout place);
  try collectParameterHandleTypes(contracts, declarations, inout types, inout place);
  try collectChildHandleTypes(contracts, declarations, true, inout types, inout place);
  hideHandleFields(inout types);
  try attachFieldProjectionContracts(contracts, declarations, inout types, inout place);
  try attachPartialStructs(contracts, declarations, inout types, inout place);
  // Carbon alone has some 22,000 constants, so look their types up by name
  // rather than scanning every type for each one. The first match wins.
  let constantTypeIndices = Map<String, usize>();
  let indexedType: usize = 0;
  while (indexedType < declarations.types.length) {
    if (
      (
        declarations.types[indexedType].kind == "enum"
        || declarations.types[indexedType].kind == "scalar"
        || declarations.types[indexedType].kind == "record"
      )
      && !constantTypeIndices.has(declarations.types[indexedType].typeName)
    ) {
      constantTypeIndices.set(
        copy declarations.types[indexedType].typeName,
        indexedType
      );
    }
    indexedType = indexedType + 1;
  }
  let constantInterfaceIndices = Map<String, usize>();
  let indexedInterface: usize = 0;
  while (indexedInterface < declarations.objectiveCInterfaces.length) {
    if (
      !constantInterfaceIndices.has(
        declarations.objectiveCInterfaces[indexedInterface].typeName
      )
    ) {
      constantInterfaceIndices.set(
        copy declarations.objectiveCInterfaces[indexedInterface].typeName,
        indexedInterface
      );
    }
    indexedInterface = indexedInterface + 1;
  }
  let constants = Array<NativeForeignConstantContract>();
  for (const declaration of declarations.constants) {
    let typeName = "";
    const typeIndex = indexedForeignType(
      constantTypeIndices,
      declaration.typeName,
      declarations.types.length
    );
    const interfaceIndex = indexedForeignType(
      constantInterfaceIndices,
      declaration.typeName,
      declarations.objectiveCInterfaces.length
    );
    if (typeIndex < declarations.types.length) {
      typeName = declarations.types[typeIndex].qualifiedName.copyBytes(
        0,
        declarations.types[typeIndex].qualifiedName.byteLength
      );
    } else if (interfaceIndex < declarations.objectiveCInterfaces.length) {
      typeName = declarations.objectiveCInterfaces[interfaceIndex].exportName
        .copyBytes(
          0,
          declarations.objectiveCInterfaces[interfaceIndex].exportName
            .byteLength
        );
    }
    if (typeName.byteLength == 0) {
      const scalar = attempt scalarTypeName(declaration.typeName);
      match (scalar) {
        success(name) => typeName = move name;
        failure(_) => continue;
      }
    }
    constants.push(NativeForeignConstantContract({
      name: declaration.name.copyBytes(0, declaration.name.byteLength),
      nativeName: declaration.nativeName.copyBytes(
        0,
        declaration.nativeName.byteLength
      ),
      typeName,
      stored: declaration.sourceKind == "variable" || declaration.sourceKind == "extern",
    }));
  }
  try attachDiscriminatedUnionContracts(
    contracts,
    declarations,
    constants,
    inout types,
    inout place
  );
  let functions = Array<NativeForeignFunctionContract>();
  for (const contract of contracts.functions) {
    place = ContractPlace({ line: contract.line, column: contract.column });
    if (rawObjCMethodContractExists(declarations, contract)) {
      if (contract.returnKind == "status" && contract.successValues.length == 0) throw copy missingSuccess;
      try validateObjCMethodContract(declarations, contract, inout place);
      continue;
    }
    const functionIndex = try findRawFunction(declarations, contract.name);
    if (declarations.functions[functionIndex].overloadCount != 1) {
      throw `native Z declaration scalar tier requires exactly one overload for "${contract.name}"`;
    }
    const overloadIndex = declarations.functions[functionIndex].overloadStart;
    if (isComLine(contract, declarations, interfaces, overloadIndex, inout types)) {
      const called = view declarations.overloads[overloadIndex];
      functions.push(try describedComFunction(contracts, contract, declarations, interfaces, contract.name, called.nativeName, "",
        called.returnNativeType, called.returnCanonicalNativeType, called.parameterStart, called.parameterCount,
        declarations.parameters, inout types));
      continue;
    }
    if (contract.returnKind == "status" && contract.successValues.length == 0) throw copy missingSuccess;
    if (
      contract.parameters.length
      != declarations.overloads[overloadIndex].parameterCount
    ) {
      throw `Z declaration for "${contract.name}" has ${contract.parameters.length} parameters but Clang reports ${declarations.overloads[overloadIndex].parameterCount}`;
    }
    let callbacks = Array<NativeForeignCallbackContract>();
    for (const callback of contract.callbacks) {
      if (callback.target.byteLength > 0) throw "target and inline callback type facts require an Objective-C SEL method parameter";
      const callbackIndex = try contractParameterIndex(
        contract.parameters,
        callback.parameter
      );
      const contextIndex = try contractParameterIndex(
        contract.parameters,
        callback.context
      );
      if (callbackIndex == contextIndex) {
        throw `native callback "${callback.parameter}" cannot also be its own context parameter`;
      }
      const callbackParameter = view contract.parameters[callbackIndex];
      let releaseIndex = Option<usize>.none;
      let lifetime = "call";
      if (callback.release.byteLength > 0) {
        const index = try contractParameterIndex(
          contract.parameters,
          callback.release
        );
        if (index == callbackIndex || index == contextIndex) {
          throw `native callback "${callback.parameter}" requires distinct callback, context, and deinit parameters`;
        }
        if (callbackParameter.capability != "move") {
          throw `escaping native callback "${callback.parameter}" requires the move capability`;
        }
        releaseIndex = Option.some(index);
        lifetime = "escaping";
      } else {
        if (callbackParameter.capability != "in") {
          throw `call-scoped native callback "${callback.parameter}" requires the in capability`;
        }
        if (callback.thread.byteLength > 0) {
          throw `call-scoped native callback "${callback.parameter}" cannot declare a thread; it runs during the call, on the caller's thread`;
        }
      }
      const overload = view declarations.overloads[overloadIndex];
      const rawCallback = view declarations.parameters[
        overload.parameterStart + callbackIndex
      ];
      const rawCallbackType = callbackNativeType(rawCallback);
      const rawCallbackTypeResolved = callbackRawResolvedType(rawCallback);
      const callbackShape = try nativeCallbackShape(
        declarations,
        types,
        `callback "${callback.parameter}" on "${contract.name}"`,
        rawCallbackType,
        rawCallbackTypeResolved,
        callback.thread,
        true,
        callback.typeLine,
        callback.typeLineNames,
        callback.context
      );
      const rawContext = view declarations.parameters[
        overload.parameterStart + contextIndex
      ];
      const rawContextType = callbackNativeType(rawContext);
      const compactContextType = compactNativeType(rawContextType);
      if (compactContextType != "void*") {
        throw `native callback context "${callback.context}" must be void *, found ${rawContext.nativeType}`;
      }
      let releaseAdapter = "";
      match (in releaseIndex) {
        some(index) => {
          const rawRelease = view declarations.parameters[
            overload.parameterStart + index
          ];
          const releaseType = callbackNativeType(rawRelease);
          const releaseResolved = callbackRawResolvedType(rawRelease);
          releaseAdapter = try nativeReleaseAdapter(
            releaseType,
            releaseResolved,
            callback.release
          );
        }
        none => {}
      }
      callbacks.push(NativeForeignCallbackContract({
        parameterIndex: callbackIndex,
        contextIndex,
        releaseIndex,
        functionType: callbackShape.functionType.copyBytes(
          0,
          callbackShape.functionType.byteLength
        ),
        lifetime,
        thread: callback.thread.byteLength > 0
          ? callback.thread.copyBytes(0, callback.thread.byteLength)
          : "caller",
        cardinality: callback.cardinality.copyBytes(
          0,
          callback.cardinality.byteLength
        ),
        adapter: callbackShape.adapter.copyBytes(0, callbackShape.adapter.byteLength),
        releaseAdapter,
      }));
    }
    let parameters = Array<NativeForeignParameterContract>();
    let parameterIndex: usize = 0;
    while (parameterIndex < contract.parameters.length) {
      const rawParameterIndex = declarations.overloads[
        overloadIndex
      ].parameterStart + parameterIndex;
      match (in declarations.parameters[rawParameterIndex].name) {
        some(nativeName) => {
          if (nativeName != contract.parameters[parameterIndex].name) {
            throw `Z declaration parameter "${contract.parameters[parameterIndex].name}" does not match Clang parameter "${nativeName}"`;
          }
        }
        none => {}
      }
      const declared = view contract.parameters[parameterIndex];
      match (try nativeBufferParameter(declarations, contract, declared.name, rawParameterIndex)) {
        some(parameter) => {
          parameters.push(move parameter);
          parameterIndex = parameterIndex + 1;
          continue;
        }
        none => {}
      }
      if (declared.literal.byteLength > 0) {
        const textType = attempt foreignValueTypeName(
          declarations,
          types,
          declarations.parameters[rawParameterIndex].nativeType,
          declarations.parameters[rawParameterIndex].canonicalNativeType
        );
        const text = match (textType) {
          success(typeName) => typeName == "cstring";
          failure(_) => false;
        };
        if (!text) {
          throw `string-literal parameter "${declared.name}" requires C text, found ${declarations.parameters[rawParameterIndex].nativeType}`;
        }
        parameters.push(NativeForeignParameterContract({
          name: declared.name.copyBytes(0, declared.name.byteLength),
          capability: "value",
          abiMode: "value",
          typeName: "cstring",
          nullOnly: false,
          fixedValue: "",
          literal: declared.literal.copyBytes(0, declared.literal.byteLength),
        }));
        parameterIndex = parameterIndex + 1;
        continue;
      }
      if (declared.handleType.byteLength > 0) {
        const rawInstance = view declarations.parameters[rawParameterIndex];
        const resolvedInstance = callbackRawResolvedType(rawInstance);
        if (compactNativeType(resolvedInstance) != "void*") {
          throw `handle-typed parameter "${declared.name}" requires a C void * parameter, found ${rawInstance.nativeType}`;
        }
        const handleIndex = match (handleTypeIndexByName(types, declared.handleType)) {
          some(index) => index;
          none => throw `parameter type "${declared.handleType}" is not a handle type this module's declarations use`;
        };
        const handleName = types[handleIndex].name.copyBytes(0, types[handleIndex].name.byteLength);
        parameters.push(NativeForeignParameterContract({
          name: declared.name.copyBytes(0, declared.name.byteLength),
          capability: "in",
          abiMode: "inValue",
          typeName: declared.nullable ? `${handleName} | null` : handleName,
          nullOnly: false,
          fixedValue: "",
        }));
        parameterIndex = parameterIndex + 1;
        continue;
      }
      match (nativeCallbackIndexForParameter(callbacks, parameterIndex)) {
        some(callbackIndex) => {
          const callback = view callbacks[callbackIndex];
          parameters.push(NativeForeignParameterContract({
            name: contract.parameters[parameterIndex].name.copyBytes(
              0,
              contract.parameters[parameterIndex].name.byteLength
            ),
            capability: contract.parameters[parameterIndex]
              .capability.copyBytes(
                0,
                contract.parameters[parameterIndex].capability.byteLength
              ),
            abiMode: "callback",
            typeName: callback.functionType.copyBytes(
              0,
              callback.functionType.byteLength
            ),
            nullOnly: false,
            fixedValue: "",
          }));
          parameterIndex = parameterIndex + 1;
          continue;
        }
        none => {}
      }
      match (nativeCallbackIndexForContext(callbacks, parameterIndex)) {
        some(callbackIndex) => {
          parameters.push(NativeForeignParameterContract({
            name: contract.parameters[parameterIndex].name.copyBytes(
              0,
              contract.parameters[parameterIndex].name.byteLength
            ),
            capability: "value",
            abiMode: "callbackContext",
            typeName: callbacks[callbackIndex].functionType.copyBytes(
              0,
              callbacks[callbackIndex].functionType.byteLength
            ),
            nullOnly: false,
            fixedValue: "",
          }));
          parameterIndex = parameterIndex + 1;
          continue;
        }
        none => {}
      }
      match (nativeCallbackIndexForRelease(callbacks, parameterIndex)) {
        some(callbackIndex) => {
          parameters.push(NativeForeignParameterContract({
            name: contract.parameters[parameterIndex].name.copyBytes(
              0,
              contract.parameters[parameterIndex].name.byteLength
            ),
            capability: "value",
            abiMode: "callbackRelease",
            typeName: callbacks[callbackIndex].functionType.copyBytes(
              0,
              callbacks[callbackIndex].functionType.byteLength
            ),
            nullOnly: false,
            fixedValue: "",
          }));
          parameterIndex = parameterIndex + 1;
          continue;
        }
        none => {}
      }
      const rawDirectCallback = view declarations.parameters[
        rawParameterIndex
      ];
      const rawDirectCallbackType = callbackNativeType(rawDirectCallback);
      const rawDirectCallbackTypeResolved = callbackRawResolvedType(rawDirectCallback);
      const directCallback = attempt nativeCallbackShape(
        declarations,
        types,
        "",
        rawDirectCallbackType,
        rawDirectCallbackTypeResolved,
        "",
        false,
        Option<ModuleFunctionSignature>.none,
        Array<String>(),
        ""
      );
      match (directCallback) {
        success(shape) => {
          if (contract.parameters[parameterIndex].capability != "in") {
            throw `direct native callback "${contract.parameters[parameterIndex].name}" requires the in capability`;
          }
          parameters.push(NativeForeignParameterContract({
            name: contract.parameters[parameterIndex].name.copyBytes(
              0,
              contract.parameters[parameterIndex].name.byteLength
            ),
            capability: "in",
            abiMode: "callbackDirect",
            typeName: shape.functionType.copyBytes(
              0,
              shape.functionType.byteLength
            ),
            nullOnly: false,
            fixedValue: "",
          }));
          parameterIndex = parameterIndex + 1;
          continue;
        }
        failure(_) => {}
      }
      if (contract.parameters[parameterIndex].nullOnly) {
        if (
          canonicalPointerDepth(
            declarations.parameters[rawParameterIndex].nativeType,
            declarations.parameters[rawParameterIndex].canonicalNativeType
          ) == 0
        ) {
          throw `null-only foreign parameter "${contract.parameters[parameterIndex].name}" requires a C pointer parameter`;
        }
        parameters.push(NativeForeignParameterContract({
          name: contract.parameters[parameterIndex].name.copyBytes(
            0,
            contract.parameters[parameterIndex].name.byteLength
          ),
          capability: "value",
          abiMode: "value",
          typeName: "null",
          nullOnly: true,
          fixedValue: "",
        }));
        parameterIndex = parameterIndex + 1;
        continue;
      }
      if (contract.parameters[parameterIndex].fixedValue.byteLength > 0) {
        parameters.push(NativeForeignParameterContract({
          name: copy contract.parameters[parameterIndex].name,
          capability: "value",
          abiMode: "value",
          typeName: "",
          nullOnly: false,
          fixedValue: try fixedArgument(contract.parameters[parameterIndex], declarations, rawParameterIndex),
        }));
        parameterIndex = parameterIndex + 1;
        continue;
      }
      const fills = filledBridge(declarations.parameters[rawParameterIndex]);
      if (fills.byteLength > 0) {
        parameters.push(try declaredFilledParameter(
          declarations, types, contract, contract.parameters[parameterIndex], declarations.parameters[rawParameterIndex]
        ));
        parameterIndex = parameterIndex + 1;
        continue;
      }
      if (contract.parameters[parameterIndex].ownership.byteLength > 0) {
        throw `"${contract.parameters[parameterIndex].name}" isn't an object that C hands back; remove ${contract.parameters[parameterIndex].ownership};`;
      }
      if (
        pointsToWideText(declarations.parameters[rawParameterIndex])
        && (contract.parameters[parameterIndex].capability == "in" || contract.parameters[parameterIndex].capability == "value")
        && !contract.parameters[parameterIndex].nullable
        && contract.callbacks.length == 0
      ) {
        // shortcut: not beside a closure, until generated functions take closures
        parameters.push(wideTextParameter(contract.parameters[parameterIndex].name, contract.parameters[parameterIndex].capability));
        parameterIndex = parameterIndex + 1;
        continue;
      }
      const borrowedTextInput = attempt foreignValueTypeName(
        declarations,
        types,
        declarations.parameters[rawParameterIndex].nativeType,
        declarations.parameters[rawParameterIndex].canonicalNativeType
      );
      match (borrowedTextInput) {
        success(typeName) => {
          if (
            contract.parameters[parameterIndex].capability == "in"
            && typeName == "cstring"
          ) {
            // `in` is the Z source capability for borrowed text, but a C
            // character pointer is already passed directly at the ABI. Keep
            // the source-level loan while lowering the native argument as a
            // value, matching Stage 0 and header-only inference.
            parameters.push(NativeForeignParameterContract({
              name: contract.parameters[parameterIndex].name.copyBytes(
                0,
                contract.parameters[parameterIndex].name.byteLength
              ),
              capability: "in",
              abiMode: "value",
              typeName: "cstring",
              nullOnly: false,
              fixedValue: "",
            }));
            parameterIndex = parameterIndex + 1;
            continue;
          }
        }
        failure(_) => {}
      }
      match (foreignObjCValueTypeNameWithCanonical(
        declarations,
        declarations.parameters[rawParameterIndex].nativeType,
        declarations.parameters[rawParameterIndex].canonicalNativeType
      )) {
        some(typeName) => {
          if (contract.parameters[parameterIndex].capability != "in") {
            throw `Objective-C object parameter "${contract.parameters[parameterIndex].name}" requires the in capability`;
          }
          parameters.push(NativeForeignParameterContract({
            name: contract.parameters[parameterIndex].name.copyBytes(
              0,
              contract.parameters[parameterIndex].name.byteLength
            ),
            capability: "in",
            abiMode: "value",
            typeName,
            nullOnly: false,
            fixedValue: "",
            cxxType: bridgedArgumentType(declarations.parameters[rawParameterIndex]),
          }));
          parameterIndex = parameterIndex + 1;
          continue;
        }
        none => {}
      }
      const untypedCanonical = optionalNativeType(declarations.parameters[rawParameterIndex].canonicalNativeType);
      const heldName = handleSourceTypeName(
        types, declarations.parameters[rawParameterIndex].nativeType, untypedCanonical, false);
      const untypedHandle = heldName.byteLength > 0
        && untypedHandleTypedef(declarations.parameters[rawParameterIndex].nativeType, untypedCanonical);
      const scalarPointer = untypedHandle ? Option<NativeScalarPointerShape>.none : resolvedScalarPointerShape(
        declarations,
        declarations.parameters[rawParameterIndex].nativeType,
        declarations.parameters[rawParameterIndex].canonicalNativeType
      );
      match (scalarPointer) {
        some(shape) => {
          const capability = view contract.parameters[parameterIndex]
            .capability;
          if (
            capability == "in"
            || capability == "inout"
            || capability == "out"
          ) {
            if (contract.parameters[parameterIndex].release.byteLength > 0) {
              throw `scalar pointer parameter "${contract.parameters[parameterIndex].name}" cannot declare deinit`;
            }
            if (capability == "in" && !shape.constant) {
              throw `in scalar parameter "${contract.parameters[parameterIndex].name}" requires a const native pointer, found ${declarations.parameters[rawParameterIndex].nativeType}`;
            }
            if (capability != "in" && shape.constant) {
              throw `${capability} scalar parameter "${contract.parameters[parameterIndex].name}" requires a mutable native pointer, found ${declarations.parameters[rawParameterIndex].nativeType}`;
            }
            const bufferIndex = try lengthOutputBuffer(contract, contract.parameters[parameterIndex].name);
            const startsAtLength = bufferIndex < contract.parameters.length;
            let pointeeType = distinctPointeeType(
              declarations.parameters[rawParameterIndex], shape.typeName, declarations.cPlusPlus);
            if (startsAtLength && pointeeType.byteLength == 0) {
              const resolved = callbackRawResolvedType(declarations.parameters[rawParameterIndex]);
              pointeeType = pointedNumber(resolved);
            }
            parameters.push(NativeForeignParameterContract({
              name: contract.parameters[parameterIndex].name.copyBytes(
                0,
                contract.parameters[parameterIndex].name.byteLength
              ),
              startsAtLength,
              bufferIndex: startsAtLength ? bufferIndex : 0,
              capability: capability.copyBytes(0, capability.byteLength),
              abiMode: capability.copyBytes(0, capability.byteLength),
              typeName: shape.typeName.copyBytes(
                0,
                shape.typeName.byteLength
              ),
              nullOnly: false,
              fixedValue: "",
              pointeeType,
            }));
            parameterIndex = parameterIndex + 1;
            continue;
          }
        }
        none => {}
      }
      let parameterNative = copy declarations.parameters[rawParameterIndex].nativeType;
      let parameterCanonical = optionalNativeType(
        declarations.parameters[rawParameterIndex].canonicalNativeType
      );
      if (contract.parameters[parameterIndex].release.byteLength > 0) {
        spellOutNamedOutput(
          declarations.parameters[rawParameterIndex],
          inout parameterNative,
          inout parameterCanonical
        );
      }
      // C fills in or changes the struct itself, even where other functions
      // take the same pointer as a handle.
      let changesRecord = false;
      if (
        contract.parameters[parameterIndex].release.byteLength == 0
        && (contract.parameters[parameterIndex].capability == "out"
          || contract.parameters[parameterIndex].capability == "inout")
      ) {
        match (parameterRecordPointer(declarations, declarations.parameters[rawParameterIndex])) {
          some(_) => changesRecord = true;
          none => {}
        }
      }
      const handleParameter = changesRecord
        ? Option<NativeForeignParameterContract>.none
        : try normalizedHandleParameter(
          contract.parameters[parameterIndex],
          parameterNative,
          parameterCanonical,
          types
        );
      match (handleParameter) {
        some(parameter) => {
          parameters.push(move parameter);
          parameterIndex = parameterIndex + 1;
          continue;
        }
        none => {}
      }
      if (contract.parameters[parameterIndex].nullable) {
        throw `native Z declaration parameter "${contract.parameters[parameterIndex].name}" cannot be nullable in this tier`;
      }
      if (contract.parameters[parameterIndex].release.byteLength > 0) {
        throw `native Z declaration parameter "${contract.parameters[parameterIndex].name}" declares deinit but does not produce a supported opaque handle`;
      }
      const capability = view contract.parameters[parameterIndex].capability;
      let abiMode = capability.copyBytes(0, capability.byteLength);
      let typeName = "";
      if (capability == "value") {
        typeName = try foreignValueTypeName(
          declarations,
          types,
          declarations.parameters[rawParameterIndex].nativeType,
          declarations.parameters[rawParameterIndex].canonicalNativeType
        );
        match (normalizedForeignTypeIndex(types, typeName)) {
          some(typeIndex) => {
            if (types[typeIndex].layout == "union") {
              throw `record value ${typeName} requires a scalar-field struct layout`;
            }
            if (types[typeIndex].resourceRelease.byteLength > 0) {
              throw `native value-resource parameter "${contract.parameters[parameterIndex].name}" requires explicit in, inout, out, or move capability`;
            }
          }
          none => {}
        }
      } else {
        let valueTypeIndex = declarations.types.length;
        match (foreignRecordTypeIndex(
          declarations,
          declarations.parameters[rawParameterIndex].nativeType
        )) {
          some(typeIndex) => valueTypeIndex = typeIndex;
          none => match (
            in declarations.parameters[rawParameterIndex].canonicalNativeType
          ) {
            some(canonical) => match (foreignRecordTypeIndex(
              declarations,
              canonical
            )) {
              some(typeIndex) => valueTypeIndex = typeIndex;
              none => {}
            }
            none => {}
          }
        }
        if (valueTypeIndex < declarations.types.length) {
          typeName = declarations.types[valueTypeIndex].qualifiedName.copyBytes(
            0,
            declarations.types[valueTypeIndex].qualifiedName.byteLength
          );
          let resource = false;
          match (normalizedForeignTypeIndex(types, typeName)) {
            some(typeIndex) => {
              resource = types[typeIndex].resourceRelease.byteLength > 0;
            }
            none => {}
          }
          if (!resource || (capability != "in" && capability != "move")) {
            let expectedShape = "value-resource capability";
            if (capability == "inout" || capability == "out") {
              expectedShape = "pointer";
            }
            throw `native Z declaration ${capability} parameter "${contract.parameters[parameterIndex].name}" requires a matching C record ${expectedShape}`;
          }
          if (capability == "in") abiMode = "inValue";
        } else {
          const untypedSpelling = optionalNativeType(
            declarations.parameters[rawParameterIndex].canonicalNativeType
          );
          const untyped = untypedSpelling == "void *"
            || untypedSpelling == "const void *"
            || declarations.parameters[rawParameterIndex].nativeType == "void *"
            || declarations.parameters[rawParameterIndex].nativeType == "const void *";
          if (capability == "move" && untyped) {
            throw `native Z declaration move parameter "${contract.parameters[parameterIndex].name}" of "${contract.name}" is an untyped C pointer; name a release like this with deinit and leave it undeclared`;
          }
          let pointerTypeIndex = declarations.types.length;
          let mutablePointer = false;
          match (parameterRecordPointer(declarations, declarations.parameters[rawParameterIndex])) {
            some(value) => {
              pointerTypeIndex = value.typeIndex;
              mutablePointer = value.mutablePointer;
            }
            none => throw `native Z declaration ${capability} parameter "${contract.parameters[parameterIndex].name}" requires a C record pointer or classified value resource`;
          }
          if (
            capability != "in"
            && capability != "inout"
            && capability != "out"
          ) {
            throw `native Z declaration parameter "${contract.parameters[parameterIndex].name}" has unsupported capability ${capability}`;
          }
          if (capability != "in" && !mutablePointer) {
            throw `native Z declaration ${capability} parameter "${contract.parameters[parameterIndex].name}" requires a mutable C record pointer`;
          }
          typeName = declarations.types[pointerTypeIndex].qualifiedName.copyBytes(
            0,
            declarations.types[pointerTypeIndex].qualifiedName.byteLength
          );
        }
        match (normalizedForeignTypeIndex(types, typeName)) {
          some(typeIndex) => {
            if (types[typeIndex].kind != "record") {
              throw "native Z declaration record pointer resolved to a non-record type";
            }
          }
          none => throw `native Z declaration record parameter "${contract.parameters[parameterIndex].name}" requires a scalar-field struct layout`;
        }
      }
      const cxxType = capability == "value" && abiMode == "value"
        ? exactCxxInteger(declarations, declarations.parameters[rawParameterIndex], typeName)
        : "";
      parameters.push(NativeForeignParameterContract({
        name: contract.parameters[parameterIndex].name.copyBytes(
          0,
          contract.parameters[parameterIndex].name.byteLength
        ),
        capability: capability.copyBytes(0, capability.byteLength),
        abiMode,
        typeName,
        nullOnly: false,
        fixedValue: "",
        cxxType,
      }));
      parameterIndex = parameterIndex + 1;
    }
    if (contract.buffers.length > 0) {
      // Such a call goes through a generated function that takes only the
      // arguments a caller writes.
      if (declarations.overloads[overloadIndex].variadic) {
        throw `"${contract.name}" takes any number of C arguments, which cannot be combined with a byte buffer yet`;
      }
      for (const parameter of parameters) {
        if (stringStartsWith(parameter.abiMode, "callback")) {
          throw `callback "${parameter.name}" of "${contract.name}" cannot be combined with a byte buffer yet`;
        }
      }
    }
    let nativeReturnType = "";
    let borrowedHandleResult = false;
    let sharedHandleResult = false;
    let resultAcquire = "";
    let returnsSharedHandle = false;
    const counts = countsReferences(declarations, declarations.overloads[overloadIndex]);
    if (counts.byteLength > 0) throw counts;
    const returnBridge = contract.returnKind == "status" || contract.returnKind == "view-cstring"
      ? "" : bridgeWord(declarations.overloads[overloadIndex].returnCanonicalNativeType);
    const sharedReturnCanonical = optionalNativeType(
      declarations.overloads[overloadIndex].returnCanonicalNativeType
    );
    match (sharedHandleTypeIndex(
      types,
      declarations.overloads[overloadIndex].returnNativeType,
      sharedReturnCanonical
    )) {
      some(_) => returnsSharedHandle = true;
      none => {}
    }
    let borrowedFromParameter = Option<usize>.none;
    let invalidatesParameters = Array<usize>();
    let invalidatesLifetimes = Array<String>();
    if (contract.resultBorrowedFrom.byteLength > 0) {
      let ownerIndex: usize = 0;
      while (
        ownerIndex < contract.parameters.length
        && contract.parameters[ownerIndex].name != contract.resultBorrowedFrom
      ) {
        ownerIndex = ownerIndex + 1;
      }
      if (ownerIndex == contract.parameters.length) {
        throw `borrowed result from "${contract.name}" names unknown owner parameter "${contract.resultBorrowedFrom}"`;
      }
      if (
        parameters[ownerIndex].capability != "in"
        || parameters[ownerIndex].abiMode != "inValue"
      ) {
        throw `borrowed result owner "${contract.resultBorrowedFrom}" must be a non-null opaque C handle`;
      }
      borrowedFromParameter = Option.some(ownerIndex);
    }
    if (
      contract.returnKind == "view-cstring"
      && contract.resultBorrowedFrom.byteLength == 0
    ) {
      let inferredOwner = contract.parameters.length;
      let inferredCount: usize = 0;
      let candidateIndex: usize = 0;
      while (candidateIndex < contract.parameters.length) {
        const rawParameter = view declarations.parameters[
          declarations.overloads[overloadIndex].parameterStart + candidateIndex
        ];
        if (
          contract.parameters[candidateIndex].capability == "in"
          && !contract.parameters[candidateIndex].nullable
          && canonicalPointerDepth(
            rawParameter.nativeType,
            rawParameter.canonicalNativeType
          ) == 1
        ) {
          inferredOwner = candidateIndex;
          inferredCount = inferredCount + 1;
        }
        candidateIndex = candidateIndex + 1;
      }
      if (inferredCount != 1) {
        throw `borrowed text result from "${contract.name}" requires exactly one immutable pointer owner or an explicit borrowed from fact`;
      }
      borrowedFromParameter = Option.some(inferredOwner);
    }
    for (const invalidatedOwner of contract.invalidates) {
      let ownerIndex: usize = 0;
      while (
        ownerIndex < contract.parameters.length
        && contract.parameters[ownerIndex].name != invalidatedOwner
      ) {
        ownerIndex = ownerIndex + 1;
      }
      if (ownerIndex == contract.parameters.length) {
        if (!foreignLifetimeExists(contracts, invalidatedOwner)) {
          throw `invalidation on "${contract.name}" names unknown owner parameter or foreign lifetime "${invalidatedOwner}"`;
        }
        invalidatesLifetimes.push(
          `foreign:${contracts.moduleSpecifier}:${invalidatedOwner}`
        );
        continue;
      }
      if (
        parameters[ownerIndex].capability != "in"
        || parameters[ownerIndex].abiMode != "inValue"
      ) {
        throw `invalidated owner "${invalidatedOwner}" must be a non-null opaque C handle`;
      }
      invalidatesParameters.push(ownerIndex);
    }
    if (contract.returnKind == "status") {
      nativeReturnType = try statusScalarTypeName(
        declarations,
        declarations.overloads[overloadIndex].returnNativeType,
        declarations.overloads[overloadIndex].returnCanonicalNativeType
      );
    } else if (contract.returnKind == "view-cstring") {
      if (!isCharacterPointerReturn(
        declarations.overloads[overloadIndex].returnNativeType,
        declarations.overloads[overloadIndex].returnCanonicalNativeType
      )) {
        throw `native borrowed text producer "${contract.name}" must return a character pointer`;
      }
      if (
        contract.resultOwnership.byteLength > 0
        && contract.resultOwnership != "borrowed"
      ) {
        throw `native borrowed text producer "${contract.name}" cannot declare ${contract.resultOwnership} ownership`;
      }
      if (contract.resultRelease.byteLength > 0) {
        throw `native borrowed text producer "${contract.name}" cannot declare a deinitializer`;
      }
      nativeReturnType = "cstring";
    } else if (returnBridge.byteLength > 0) {
      const returned = namedNativeType(declarations.overloads[overloadIndex].returnNativeType);
      if (contract.resultBorrowedFrom.byteLength > 0 || contract.resultOwnership == "unclaimed") {
        throw `"${contract.name}" returns a ${returned}, whose ownership is either owned; or borrowed;`;
      }
      if (returnBridge != "__bridge_unstated") {
        const stated = returnBridge == "__bridge_transfer" ? "owned" : "borrowed";
        if (contract.resultOwnership.byteLength > 0 && contract.resultOwnership != stated) {
          throw `the header says that the ${returned} from "${contract.name}" is ${stated}; remove ${contract.resultOwnership};`;
        }
        resultAcquire = copy returnBridge;
      } else if (contract.resultOwnership.byteLength > 0) {
        resultAcquire = contract.resultOwnership == "owned" ? "__bridge_transfer" : "__bridge";
      } else {
        throw `"${contract.name}" returns a ${returned}, and the header doesn't say who releases it; write owned; or borrowed;`;
      }
      const object = try foreignValueTypeName(
        declarations,
        types,
        declarations.overloads[overloadIndex].returnNativeType,
        declarations.overloads[overloadIndex].returnCanonicalNativeType
      );
      const present = nullableTargetType(object);
      // A header that says nothing about null leaves it to the line.
      const nullable = contract.returnNullable
        || stringContainsBytes(declarations.overloads[overloadIndex].returnNativeType, "_Nullable");
      nativeReturnType = present.byteLength > 0 ? copy present : copy object;
      if (nullable) nativeReturnType = `${nativeReturnType} | null`;
    } else if (returnsSharedHandle) {
      // C cannot say whether a result carries a reference for the caller, so
      // the declaration must: `owned;` adopts it, `borrowed;` takes another,
      // and `unclaimed;` takes the one a new object has for its first owner.
      if (contract.resultOwnership.byteLength == 0) {
        throw `native shared handle producer "${contract.name}" must declare owned, borrowed, or unclaimed result ownership`;
      }
      if (contract.resultBorrowedFrom.byteLength > 0) {
        throw `native shared handle producer "${contract.name}" takes its own reference and cannot borrow from "${contract.resultBorrowedFrom}"`;
      }
      nativeReturnType = handleSourceTypeName(
        types,
        declarations.overloads[overloadIndex].returnNativeType,
        sharedReturnCanonical,
        contract.returnNullable
      );
      sharedHandleResult = true;
      if (contract.resultOwnership == "borrowed") resultAcquire = "share";
      if (contract.resultOwnership == "unclaimed") {
        match (sharedHandleTypeIndex(types, declarations.overloads[overloadIndex].returnNativeType, sharedReturnCanonical)) {
          some(index) => {
            if (types[index].resourceClaim.byteLength == 0) {
              throw `"${contract.name}" returns an unclaimed ${types[index].name}, but the type names no \`claim\` function`;
            }
            resultAcquire = "claim";
          }
          none => {}
        }
      }
    } else if (contract.resultRelease.byteLength > 0) {
      const returnCanonical = optionalNativeType(
        declarations.overloads[overloadIndex].returnCanonicalNativeType
      );
      nativeReturnType = handleSourceTypeName(
        types,
        declarations.overloads[overloadIndex].returnNativeType,
        returnCanonical,
        contract.returnNullable
      );
      if (nativeReturnType.byteLength == 0) {
        throw `native handle producer "${contract.name}" does not return the pointer governed by deinit ${contract.resultRelease}`;
      }
    } else {
      if (contract.resultOwnership == "borrowed") {
        const returnCanonical = optionalNativeType(
          declarations.overloads[overloadIndex].returnCanonicalNativeType
        );
        nativeReturnType = handleSourceTypeName(
          types,
          declarations.overloads[overloadIndex].returnNativeType,
          returnCanonical,
          contract.returnNullable
        );
        borrowedHandleResult = nativeReturnType.byteLength > 0;
      }
      if (!borrowedHandleResult) {
        if (contract.returnNullable) {
          throw `native Z declaration scalar result "${contract.name}" cannot be nullable`;
        }
        nativeReturnType = try foreignValueTypeName(
          declarations,
          types,
          declarations.overloads[overloadIndex].returnNativeType,
          declarations.overloads[overloadIndex].returnCanonicalNativeType
        );
        match (normalizedForeignTypeIndex(types, nativeReturnType)) {
          some(typeIndex) => {
            if (types[typeIndex].layout == "union") {
              throw `record value ${nativeReturnType} requires a scalar-field struct layout`;
            }
          }
          none => {}
        }
      }
    }
    if (contract.returnTypeName.byteLength > 0) {
      const nullableTarget = nullableTargetType(nativeReturnType);
      const declared = nullableTarget.byteLength > 0 ? copy nullableTarget : copy nativeReturnType;
      if (contract.returnTypeName != declared) {
        try requireNarrowerResult(contract, types, declared);
        nativeReturnType = contract.returnNullable ? `${contract.returnTypeName} | null` : copy contract.returnTypeName;
        resultAcquire = `check${resultAcquire}`;
      }
    }
    let returnType = nativeReturnType.copyBytes(
      0,
      nativeReturnType.byteLength
    );
    let errorType = Option<String>.none;
    let successValues = Array<String>();
    if (contract.returnKind == "status") {
      if (!isIntegerTypeName(nativeReturnType)) {
        throw `native status function "${contract.name}" must return an integer scalar`;
      }
      returnType = "void";
      match (foreignEnumTypeIndex(
        declarations,
        declarations.overloads[overloadIndex].returnNativeType
      )) {
        some(typeIndex) => {
          errorType = Option.some(
            declarations.types[typeIndex].qualifiedName.copyBytes(
              0,
              declarations.types[typeIndex].qualifiedName.byteLength
            )
          );
        }
        none => {
          errorType = Option.some(nativeReturnType.copyBytes(
            0,
            nativeReturnType.byteLength
          ));
        }
      }
      for (const successValue of contract.successValues) {
        if (isDecimalStatusValue(successValue)) {
          successValues.push(
            successValue.copyBytes(0, successValue.byteLength)
          );
        } else {
          const constantIndex = try findRawConstant(
            declarations,
            successValue
          );
          match (foreignEnumTypeIndex(
            declarations,
            declarations.overloads[overloadIndex].returnNativeType
          )) {
            some(typeIndex) => {
              if (
                declarations.constants[constantIndex].typeName
                  != declarations.types[typeIndex].typeName
              ) {
                throw `native success constant "${successValue}" has type ${declarations.constants[constantIndex].typeName}, expected enum ${declarations.types[typeIndex].exportName}`;
              }
            }
            none => {
              if (
                declarations.constants[constantIndex].typeName
                  != nativeReturnType
              ) {
                throw `native success constant "${successValue}" has type ${declarations.constants[constantIndex].typeName}, expected ${nativeReturnType}`;
              }
            }
          }
          successValues.push(
            declarations.constants[constantIndex].nativeName.copyBytes(
              0,
              declarations.constants[constantIndex].nativeName.byteLength
            )
          );
        }
      }
    } else if (contract.returnKind == "view-cstring") {
      returnType = "view cstring";
      if (contract.returnNullable) returnType = `${returnType} | null`;
    } else if (borrowedHandleResult) {
      returnType = `view ${nativeReturnType}`;
    } else if (contract.resultRelease.byteLength == 0 && !sharedHandleResult && returnBridge.byteLength == 0) {
      let resourceRelease = "";
      match (normalizedForeignTypeIndex(types, nativeReturnType)) {
        some(typeIndex) => {
          resourceRelease = types[typeIndex].resourceRelease.copyBytes(
            0,
            types[typeIndex].resourceRelease.byteLength
          );
        }
        none => {}
      }
      if (resourceRelease.byteLength > 0) {
        if (contract.resultOwnership.byteLength == 0) {
          throw `native value-resource producer "${contract.name}" must declare owned or borrowed result ownership`;
        }
        if (contract.resultOwnership == "borrowed") {
          returnType = `view ${nativeReturnType}`;
        } else if (contract.resultOwnership != "owned") {
          throw `native value-resource producer "${contract.name}" has unsupported result ownership ${contract.resultOwnership}`;
        }
      } else if (contract.resultOwnership.byteLength > 0) {
        throw `native function "${contract.name}" declares ${contract.resultOwnership} but its result is not a classified C value resource`;
      }
    }
    functions.push(NativeForeignFunctionContract({
      name: contract.name.copyBytes(0, contract.name.byteLength),
      nativeName: declarations.overloads[overloadIndex].nativeName.copyBytes(
        0,
        declarations.overloads[overloadIndex].nativeName.byteLength
      ),
      returnType,
      errorType,
      successValues,
      parameters,
      callbacks,
      borrowedFromParameter,
      invalidatesParameters,
      invalidatesLifetimes,
      resultAcquire,
      executorAffinity: foreignAffinity(contract.executorAffinity, declarations.overloads[overloadIndex].executorAffinity),
      availability: functionAvailability(
        declarations,
        declarations.overloads[overloadIndex].availabilityStart,
        declarations.overloads[overloadIndex].availabilityCount
      ),
    }));
  }
  place = ContractPlace({});
  try markLiteralOverloads(inout functions);
  let leftOutFunctions = Array<ModuleLeftOutMethod>();
  for (const declaration of declarations.functions) {
    if (rawContractFunctionExists(contracts, declaration.qualifiedName)) continue;
    // A C++ overload set keeps every representable overload under one
    // qualified name; the checker selects among them per call. An overload
    // whose types Z cannot represent is not callable, as in Stage 0.
    let overloads = Array<NativeForeignFunctionContract>();
    let overloadOffset: usize = 0;
    while (overloadOffset < declaration.overloadCount) {
    const overload = view declarations.overloads[
      declaration.overloadStart + overloadOffset
    ];
    overloadOffset = overloadOffset + 1;
    if (overload.returnNativeType == "HRESULT" && !declarations.cPlusPlus && !overload.variadic) {
      const call = attempt comFunction(declarations, interfaces, declaration.qualifiedName, overload.nativeName, "",
        overload.returnNativeType, overload.returnCanonicalNativeType, overload.parameterStart, overload.parameterCount,
        declarations.parameters, inout types);
      match (call) {
        success(contract) => overloads.push(contract);
        failure(_) => {}
      }
      continue;
    }
    const counts = countsReferences(declarations, overload);
    if (counts.byteLength > 0) {
      leftOutFunctions.push(ModuleLeftOutMethod({ name: copy declaration.qualifiedName, reason: counts }));
      continue;
    }
    let inferredParameters = Array<NativeForeignParameterContract>();
    let representable = true;
    let unstated = "";
    let parameterIndex: usize = 0;
    while (parameterIndex < overload.parameterCount) {
      const fills = filledBridge(declarations.parameters[overload.parameterStart + parameterIndex]);
      if (fills.byteLength > 0) {
        const name = match (in declarations.parameters[overload.parameterStart + parameterIndex].name) {
          some(written) => copy written;
          none => `argument${parameterIndex}`;
        };
        if (fills == "__bridge_unstated" && unstated.byteLength == 0) {
          const object = namedNativeType(declarations.parameters[overload.parameterStart + parameterIndex].nativeType);
          unstated = `"${declaration.qualifiedName}" hands back a ${object}, and the header doesn't say who releases it; a .zd line for it says so with out ${name}: _ | null { owned; } or { borrowed; }`;
        }
        inferredParameters.push(try filledParameter(
          declarations, types, declarations.parameters[overload.parameterStart + parameterIndex], name, fills
        ));
        parameterIndex = parameterIndex + 1;
        continue;
      }
      if (pointsToWideText(declarations.parameters[overload.parameterStart + parameterIndex])) {
        const text = view declarations.parameters[overload.parameterStart + parameterIndex];
        const name = match (in text.name) {
          some(written) => copy written;
          none => `argument${parameterIndex}`;
        };
        if (!isWideText(text) && unstated.byteLength == 0) {
          unstated = `parameter "${name}" of "${declaration.qualifiedName}" is ${text.nativeType}, and the header doesn't say that the text ends in a zero; a .zd line for it says so with ${name}: _`;
        }
        inferredParameters.push(wideTextParameter(name, "value"));
        parameterIndex = parameterIndex + 1;
        continue;
      }
      const inferred = attempt foreignInferredParameter(
        declarations,
        types,
        declarations.parameters[overload.parameterStart + parameterIndex],
        parameterIndex
      );
      match (inferred) {
        success(parameter) => inferredParameters.push(parameter);
        failure(_) => {
          representable = false;
          break;
        }
      }
      parameterIndex = parameterIndex + 1;
    }
    if (!representable) continue;
    if (unstated.byteLength > 0) {
      leftOutFunctions.push(ModuleLeftOutMethod({ name: copy declaration.qualifiedName, reason: unstated }));
      continue;
    }
    const returnBridge = bridgeWord(overload.returnCanonicalNativeType);
    if (returnBridge == "__bridge_unstated") {
      const returned = namedNativeType(overload.returnNativeType);
      leftOutFunctions.push(ModuleLeftOutMethod({
        name: copy declaration.qualifiedName,
        reason: `"${declaration.qualifiedName}" returns a ${returned}, and the header doesn't say who releases it; a .zd line for it says so with owned; or borrowed;`,
      }));
      continue;
    }
    const inferredReturn = attempt foreignValueTypeName(
      declarations,
      types,
      overload.returnNativeType,
      overload.returnCanonicalNativeType
    );
    let errorType = Option<String>.none;
    let reported = "";
    match (in inferredReturn) {
      success(returnType) => {
        if (reportsError(overload, inferredParameters, returnType)) {
          const last = inferredParameters.length - 1;
          errorType = Option.some(nullableTargetType(inferredParameters[last].typeName));
          const present = nullableTargetType(returnType);
          reported = present.byteLength > 0 ? copy present : "void";
          // The generated function holds the error itself.
          inferredParameters[last].fixedValue = "&z_error";
        }
      }
      failure(_) => {}
    }
    match (inferredReturn) {
      success(returnType) => overloads.push(NativeForeignFunctionContract({
        name: declaration.qualifiedName.copyBytes(
          0,
          declaration.qualifiedName.byteLength
        ),
        nativeName: overload.nativeName.copyBytes(
          0,
          overload.nativeName.byteLength
        ),
        returnType: reported.byteLength > 0 ? reported : returnType,
        errorType,
        successValues: Array<String>(),
        parameters: inferredParameters,
        callbacks: Array<NativeForeignCallbackContract>(),
        borrowedFromParameter: Option<usize>.none,
        invalidatesParameters: Array<usize>(),
        invalidatesLifetimes: Array<String>(),
        variadic: overload.variadic,
        nativeSignature: overload.nativeSignature.copyBytes(
          0,
          overload.nativeSignature.byteLength
        ),
        resultAcquire: copy returnBridge,
        executorAffinity: foreignAffinity("", overload.executorAffinity),
        availability: functionAvailability(declarations, overload.availabilityStart, overload.availabilityCount),
      }));
      failure(_) => {}
    }
    }
    const overloaded = overloads.length > 1;
    for (const candidate of overloads) {
      let contract = copy candidate;
      contract.overloaded = overloaded;
      functions.push(move contract);
    }
  }
  const objectiveCInterfaces = try normalizedObjCInterfaces(
    declarations,
    contracts,
    inout place
  );
  const objectiveCProtocols = try normalizedObjCProtocols(
    declarations,
    contracts,
    inout place
  );
  let objectiveCAliases = Array<NativeForeignObjCAliasContract>();
  for (const alias of declarations.objectiveCAliases) {
    objectiveCAliases.push(NativeForeignObjCAliasContract({ name: copy alias.exportName, className: copy alias.className }));
  }
  let framework = "";
  match (in declarations.framework) {
    some(name) => framework = name.copyBytes(0, name.byteLength);
    none => {}
  }
  return new NativeForeignContractSet({
    moduleSpecifier: contracts.moduleSpecifier.copyBytes(
      0,
      contracts.moduleSpecifier.byteLength
    ),
    framework,
    cPlusPlus: declarations.cPlusPlus,
    types,
    constants,
    functions,
    leftOutFunctions,
    objectiveCInterfaces,
    objectiveCAliases,
    objectiveCProtocols,
  });
}
