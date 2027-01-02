import { TextBuffer } from "std/text";
import { Map, Set } from "std/collections";
import { NativeClosureEffect, NativeClosureEffects, NativeLoopExit, NativeVariableChange } from "./semantic-flow-state.zs";

export struct ModuleSource {
  path: String;
  source: String;
  packageIdentity: String = "";
  targetPlatform: String = "";
  targetArchitecture: String = "";
  targetMinimumVersion: String = "";
  packageSpecifiers: Array<String>;
}

export enum ModuleResolveErrorKind {
  lexer,
  parser,
  missingModule,
  circularImport,
  missingExport,
  duplicateBinding,
  unknownName,
  unknownType,
  unknownMember,
  typeMismatch,
  invalidOperator,
  invalidMatch,
  unsupportedLowering,
}

// Another place an error involves, such as where a used value moved. It is
// printed after the error, in the error's shape.
export struct ModuleResolveNote {
  path: String;
  line: usize;
  column: usize;
  length: usize;
  message: String;
}

export struct ModuleResolveError {
  kind: ModuleResolveErrorKind;
  code: String = "";
  path: String;
  message: String;
  line: usize;
  column: usize;
  length: usize = 1;
  notes: Array<ModuleResolveNote> = Array<ModuleResolveNote>();
  // A fix to suggest, printed last with no location; empty for none.
  help: String = "";
  // For a fault in the type a generic's caller chose: what the body does here.
  // An instance reports the error at that call, with this as a note.
  instanceNote: String = "";
  // It follows from an error elsewhere, so it is not reported.
  dependent: boolean = false;
  // The error as a header's reader worded it, places included; empty for none.
  worded: String = "";
}

// The error that leaves a declaration out of its module, by offset.
export struct DeclarationFailure {
  offset: usize;
  error: ModuleResolveError;
}

// `message` with each type under the name its own module gives it. The checker
// writes `__z_module_3_Cell` for a type that a module can't name itself.
export function withDeclaredNames(in message: String): String {
  const prefix = "__z_module_";
  let output = TextBuffer();
  let start: usize = 0;
  let index: usize = 0;
  while (index + prefix.byteLength < message.byteLength) {
    let matched: usize = 0;
    while (matched < prefix.byteLength && message.byteAt(index + matched) == prefix.byteAt(matched)) {
      matched = matched + 1;
    }
    let end = index + matched;
    if (matched == prefix.byteLength) {
      while (end < message.byteLength && message.byteAt(end) >= 48 && message.byteAt(end) <= 57) { end = end + 1; }
    }
    if (matched == prefix.byteLength && end < message.byteLength && message.byteAt(end) == 95) {
      output.append(message.copyBytes(start, index));
      index = end + 1;
      start = index;
    } else {
      index = index + 1;
    }
  }
  output.append(message.copyBytes(start, message.byteLength));
  return output.finish();
}

export function moduleResolutionError(
  kind: ModuleResolveErrorKind,
  in path: String,
  in message: String,
  line: usize,
  column: usize
): ModuleResolveError {
  return ModuleResolveError({
    kind,
    code: "",
    path: path.copyBytes(0, path.byteLength),
    message: withDeclaredNames(message),
    line,
    column,
    length: 1,
  });
}

export function codedModuleResolutionError(
  kind: ModuleResolveErrorKind,
  in code: String,
  in path: String,
  in message: String,
  line: usize,
  column: usize,
  length: usize
): ModuleResolveError {
  return ModuleResolveError({
    kind,
    code: code.copyBytes(0, code.byteLength),
    path: path.copyBytes(0, path.byteLength),
    message: withDeclaredNames(message),
    line,
    column,
    length,
  });
}

export struct ResolvedModule {
  path: String;
  packageIdentity: String;
  dependencies: Array<usize>;
  symbols: Array<ModuleSymbol>;
  // The names of `symbols` that no header in `headerImports` gave.
  symbolIndices: Map<String, usize>;
  headerImports: Array<ModuleHeaderImport> = Array<ModuleHeaderImport>();
  // The imports and namespaces in `symbols` that name another Z module, by
  // index. Reading a header adds thousands of symbols, and none of these.
  moduleLinks: Array<usize>;
  // `export { ... } from` entries (reexportSymbol): exports of this module
  // that are not names in it, so no lookup of `symbols` sees them.
  reexports: Array<ModuleSymbol>;
  // The names it would have, were it not for an error in what declares each.
  failedNames: Array<String> = Array<String>();
  semanticEvidence: ModuleSemanticEvidence;
}

// The type a match's subject has, by the match's offset, and whether any of
// its variants carries a payload (`dispatch while` needs one without).
export struct ModuleMatchSubjectType {
  offset: usize;
  typeName: String;
  payloads: boolean;
}

// The enclosing-scope values a closure or an `on thread.main` block uses, by
// its offset, as the resolver's scoped capture analysis found them.
export struct ModuleClosureCaptures {
  offset: usize;
  names: Array<String>;
  // Where each of `names` was declared, as in nameDeclarations.
  declarations: Array<usize> = Array<usize>();
  // Those that can be assigned: `let` bindings and `inout` parameters.
  assignable: Array<String> = Array<String>();
}

// From a local's name to the end of its initializer.
export struct ModuleInitializerScope {
  offset: usize;
  endOffset: usize;
}

// A checked closure: where it starts and its body ends, and its parameters'
// names, checked types and positions. Each name bound inside it, a parameter
// or a local, is scoped to it: lowering resolves names as the check did.
export struct ModuleClosureScope {
  offset: usize;
  endOffset: usize;
  parameterNames: Array<String>;
  parameterTypes: Array<String>;
  parameterInout: Array<boolean>;
  parameterOffsets: Array<usize>;
  parameterLines: Array<usize>;
  parameterColumns: Array<usize>;
}

// A call that omits trailing parameters with defaults, keyed by the offset
// just past its `)`. Each omitted argument is a call of the hidden function
// the declaring module emits for that default, of the parameter's type as
// this module spells it.
export struct ModuleDefaultArguments {
  endOffset: usize;
  helpers: Array<String>;
  types: Array<String>;
  // A COM method: lowering passes its receiver as the first argument.
  passesReceiver: boolean = false;
}

// The hidden function that evaluates a parameter's default: named by the
// declaring module, the owner type ("" for a module function), the function,
// and the parameter's position, so a caller in any module names the same one.
export function parameterDefaultHelperName(
  moduleIndex: usize,
  in ownerName: String,
  in functionName: String,
  parameterIndex: usize
): String {
  if (ownerName.byteLength == 0) return `_z_default_${moduleIndex}___${functionName}___${parameterIndex}`;
  return `_z_default_${moduleIndex}___${ownerName}___${functionName}___${parameterIndex}`;
}

// What the member or call after `?.` gives before it is lifted to Option, by
// that node's offset. Lowering reads the member as this type.
export struct ModuleOptionalAccessType {
  offset: usize;
  typeName: String;
}

// A checked `Type({ ... })` literal of a struct, by the offset of its `(`.
// Program metadata reports these sites; nothing else reads them.
export struct ModuleStructLiteralResolution {
  offset: usize;
  line: usize;
  column: usize;
  targetModuleIndex: usize;
  targetSymbolIndex: usize;
  typeArguments: Array<String>;
  // Each written entry's checked type, in source order: a field's type, or
  // the source type of a leading spread.
  entryTypes: Array<String>;
}

// A static method read as a value, `Type.m`, by the offset of its name: its
// place among the type's methods, and its emitted name.
export struct ModuleStaticMethodValue {
  offset: usize;
  methodIndex: usize;
  name: String;
}

// The errors of a check that goes on past them. Only a module's own evidence
// collects: a trial's, a later loop iteration's, and an instance's stop at
// their first error.
export struct ErrorReport {
  collects: boolean = false;
  errors: Array<ModuleResolveError> = Array<ModuleResolveError>();
  // The offset of the statement, field, or parameter whose names are being
  // resolved, and of each with one that did not: the check of its types reports
  // nothing more on those. A local's written type has its own.
  place: usize = 0;
  unresolved: Array<usize> = Array<usize>();
  // Counts each error the type check met, reported or not: a count that moved
  // while something was checked means it holds one.
  failures: usize = 0;
  // The statement being checked has an error already.
  inKnownError: boolean = false;
}

// Records the first error in the statement, field, or parameter being checked,
// or throws it when the check stops at its first.
export function reportUnresolved(error: ModuleResolveError, inout report: ErrorReport): void throws ModuleResolveError {
  if (!report.collects) throw error;
  for (const offset of report.unresolved) {
    if (offset == report.place) return;
  }
  report.unresolved.push(report.place);
  if (!error.dependent) report.errors.push(error);
}

// A local, parameter, or `this` in scope, its type empty when unknown.
export struct CompletionName {
  name: String;
  typeName: String;
  mutableBinding: boolean;
}

// What the type check knows where an editor asks to complete a name: `marker`
// stands there in the source it checks.
export struct CompletionProbe {
  marker: String = "";
  offset: usize = 0;
  reached: boolean = false;
  names: Array<CompletionName> = Array<CompletionName>();
  // Before the marker's dot, if it has one: the value's type, and the name
  // written there, which may be a type's or a namespace's.
  member: boolean = false;
  optionalAccess: boolean = false;
  receiverType: String = "";
  receiverName: String = "";
  // What bounds the type when it is a type parameter.
  receiverTraits: Array<String> = Array<String>();
}

export struct ModuleSemanticEvidence {
  callResolutions: Array<ModuleCallResolution>;
  // Derived lookup state; callResolutions remains the protocol truth.
  callResolutionIndices: Map<usize, usize> = Map<usize, usize>();
  structLiterals: Array<ModuleStructLiteralResolution> =
    Array<ModuleStructLiteralResolution>();
  bindingResolutions: Array<ModuleBindingResolution>;
  expressionResolutions: Array<ModuleExpressionResolution>;
  matchSubjectTypes: Array<ModuleMatchSubjectType> = Array<ModuleMatchSubjectType>();
  closureCaptures: Array<ModuleClosureCaptures> = Array<ModuleClosureCaptures>();
  closureScopes: Array<ModuleClosureScope> = Array<ModuleClosureScope>();
  // The initializers that bind the name they are for, as in
  // `const n = match (o) { some(n) => n; none => 0; };`.
  initializerScopes: Array<ModuleInitializerScope> = Array<ModuleInitializerScope>();
  defaultArguments: Array<ModuleDefaultArguments> = Array<ModuleDefaultArguments>();
  // Async requirements this module awaits through a trait value, keyed
  // `traitModule:traitSymbol:requirement`; and, once every module is checked,
  // this module's `Type.method` methods that implement one of any module's.
  traitAsyncDispatches: Array<String> = Array<String>();
  traitDispatchedMethods: Array<String> = Array<String>();
  // Each overload-set member of this module's types that satisfies a trait's
  // requirement, as `Type.m__O_...`: a trait value's vtable calls it.
  overloadedTraitMethods: Array<String> = Array<String>();
  // Each `for` loop over an iterator whose `next` is a member of an overload
  // set, by the loop's offset.
  overloadedIteratorSteps: Set<usize> = Set<usize>();
  // Each checked `build.<fact>` and `target.<fact>` read, by the offset of its
  // `build` or `target` name, and whether any `if comptime` was checked: they
  // are folded away before lowering (comptime.zs).
  buildFactReads: Array<usize> = Array<usize>();
  // Each `await f()` or `task f()` that hops to thread.main, by the offset of
  // its `await` or `task`: it becomes the placed call it was checked as.
  awaitedHops: Array<usize> = Array<usize>();
  // Calls through a function value, by call offset: they have no call
  // resolution, which a placed call needs (inferPlacedCallType).
  valueCalls: Set<usize> = Set<usize>();
  // Names read as a module function's value, by offset: a binding in scope,
  // a closure's parameter included, is never one.
  functionValueReads: Set<usize> = Set<usize>();
  // The local or parameter each name in an expression means: the offset of the
  // name in its declaration, by the offset of the use. Several may share a name.
  nameDeclarations: Map<usize, usize> = Map<usize, usize>();
  // The type of each checked expression, by its number: an index into
  // `nodeTypeNames`, where each type is written once.
  nodeTypes: Map<usize, usize> = Map<usize, usize>();
  nodeTypeNames: Array<String> = Array<String>();
  nodeTypeNameIndices: Map<String, usize> = Map<String, usize>();
  // Constants read where they are stored, by offset: a module's own and a
  // header's, but not a macro or a C enum's name, which have no address.
  storedConstantReads: Set<usize> = Set<usize>();
  // Each `move` or `...move` spread in a generic body of a value whose type
  // names one of its type parameters, by offset: every specialization allows
  // it, as a plain copy where the instance's type is copyable.
  typeParameterMoves: Set<usize> = Set<usize>();
  // Each call to an overload set in a generic body, by call offset: the
  // member the body's own check chose, as the symbol index in the set's
  // module or, for a type's set, the index among its methods or its
  // constructors. Every instance of the body calls that member.
  genericOverloadChoices: Map<usize, usize> = Map<usize, usize>();
  // Each name of an overload set read as a function value, by offset: the
  // symbol index, in the set's module, of the member whose function type is
  // the expected type. Lowering names that member.
  overloadValueChoices: Map<usize, usize> = Map<usize, usize>();
  staticMethodValues: Array<ModuleStaticMethodValue> = Array<ModuleStaticMethodValue>();
  targetFactReads: Array<usize> = Array<usize>();
  compileTimeBranches: boolean = false;
  availabilityChecks: Array<ModuleAvailabilityCheck> = Array<ModuleAvailabilityCheck>();
  // Each file an `embed.bytes` in a body reads: a build is out of date once
  // one changes. Module constants name theirs in the syntax.
  embeddedFiles: Array<String> = Array<String>();
  // How often something checked so far needed thread.main and was on it.
  mainThreadUses: usize = 0;
  // Each closure passed as an Objective-C block, by offset: 0 where any thread
  // may call it, 1 where only the thread that made it may, and 2 where that
  // thread must also be the one to let go of what it holds.
  blockThreads: Map<usize, usize> = Map<usize, usize>();
  // Derived lookup state; expressionResolutions remains the protocol truth.
  expressionResolutionIndices: Map<usize, usize> = Map<usize, usize>();
  // Borrowing is determined in the lexical scope, including closure parameters
  // and projected storage. Lowering must not reconstruct it from top-level names.
  borrowedMatchOffsets: Set<usize> = Set<usize>();
  // The statement being checked, counted from 1.
  statement: usize = 0;
  // A match by value that takes a reference of its own from a capture.
  sharedMatchOffsets: Set<usize> = Set<usize>();
  optionalAccessTypes: Array<ModuleOptionalAccessType> =
    Array<ModuleOptionalAccessType>();
  foreignUnionMatches: Array<ModuleForeignUnionMatch> =
    Array<ModuleForeignUnionMatch>();
  objectiveCRegistrations: Array<ModuleObjCRegistrationResolution> =
    Array<ModuleObjCRegistrationResolution>();
  objectiveCAdapters: Array<ModuleObjCAdapterResolution> =
    Array<ModuleObjCAdapterResolution>();
  objectiveCBindings: Array<ModuleObjCBindingResolution> =
    Array<ModuleObjCBindingResolution>();
  objectiveCSelectors: Array<ModuleObjCSelectorResolution> = Array<ModuleObjCSelectorResolution>();
  objectiveCSubclasses: Array<ModuleObjCSubclassPlan> =
    Array<ModuleObjCSubclassPlan>();
  // Checking state, not evidence: the `break` and `continue` states of the
  // loops being checked, innermost last. Each loop takes its own when its
  // body is checked.
  loopExits: Array<NativeLoopExit> = Array<NativeLoopExit>();
  // What the closures being checked do to the variables outside them so far,
  // and the same for each closure already checked (semantic-closure-effects.zs).
  closureEffectLog: Array<NativeClosureEffect> = Array<NativeClosureEffect>();
  closureEffects: Array<NativeClosureEffects> = Array<NativeClosureEffects>();
  // Every change of a variable so far, in the order it runs.
  variableChanges: Array<NativeVariableChange> = Array<NativeVariableChange>();
  report: ErrorReport = ErrorReport({});
  // Set only to answer an editor's completion request.
  completion: CompletionProbe = CompletionProbe({});
}

// Source-owned native classes are not Z ARC aggregates or protocol adapters.
// These checked plans retain exact native entry ABIs and source-body locations.
export struct ModuleObjCSubclassEntry {
  overridesInherited: boolean = false;
  superclassImplemented: boolean = false;
  sourceIndex: usize;
  offset: usize;
  sourceName: String;
  selector: String;
  nativeReturnType: String;
  nativeParameterTypes: Array<String>;
  parameterNames: Array<String>;
  receiverMode: String = "";
}

export struct ModuleObjCSubclassSuperCall {
  offset: usize;
  initializesReceiver: boolean;
  selector: String;
  nativeReturnType: String;
  nativeParameterTypes: Array<String>;
  receiverHandoff: boolean = false;
  optional: boolean = false;
}

// An ordinary Z method: checked receiver capability, deliberately no selector/ABI.
export struct ModuleObjCSubclassHelper {
  offset: usize;
  sourceName: String;
  receiverMode: String;
}

export struct ModuleObjCSubclassField {
  name: String;
  nativeType: String;
  ownedString: boolean;
  strongObject: boolean = false;
  // Managed Z storage is resolved through ordinary lowering, never a native ABI guess.
  managedSourceType: String = "";
  managedCleanup: String = "";
}

export struct ModuleObjCSubclassPlan {
  moduleIndex: usize;
  aggregateIndex: usize;
  sourceName: String;
  nativeName: String;
  superclassNativeName: String;
  executorAffinity: String;
  foreignHeader: String;
  initializer: ModuleObjCSubclassEntry;
  unavailableInitializers: Array<ModuleObjCSubclassEntry>;
  methods: Array<ModuleObjCSubclassEntry>;
  helpers: Array<ModuleObjCSubclassHelper> = Array<ModuleObjCSubclassHelper>();
  superCalls: Array<ModuleObjCSubclassSuperCall>;
  fields: Array<ModuleObjCSubclassField> = Array<ModuleObjCSubclassField>();
}

export struct ModuleObjCProtocolMethodResolution {
  protocolNativeName: String;
  targetName: String;
  selector: String;
  nativeReturnType: String;
  nativeParameterTypes: Array<String>;
}

export struct ModuleObjCRegistrationResolution {
  moduleIndex: usize;
  offset: usize;
  line: usize;
  column: usize;
  foreignHeader: String;
  receiverNativeType: String;
  ownerType: String;
  ownerModuleIndex: usize;
  ownerSymbolIndex: usize;
  protocolNativeNames: Array<String>;
  protocolMethods: Array<ModuleObjCProtocolMethodResolution>;
  addSelector: String;
  addParameterNativeTypes: Array<String>;
  handlerParameter: usize;
  removeSelector: String;
  removeParameterNativeTypes: Array<String>;
  removeArgumentSources: Array<usize>;
}

export struct ModuleObjCAdapterResolution {
  moduleIndex: usize;
  offset: usize;
  line: usize;
  column: usize;
  ownerType: String;
  ownerModuleIndex: usize;
  ownerSymbolIndex: usize;
  protocolType: String;
  protocolNativeNames: Array<String>;
  protocolMethods: Array<ModuleObjCProtocolMethodResolution>;
}

// One `objc.bind(object, { property: owner })` entry: the property's setter
// and the stored owner binding whose adapter it receives.
export struct ModuleObjCBoundProperty {
  setter: String;
  ownerName: String;
  adapter: ModuleObjCAdapterResolution;
}

export struct ModuleObjCBindingResolution {
  moduleIndex: usize;
  offset: usize;
  line: usize;
  column: usize;
  objectNativeType: String;
  properties: Array<ModuleObjCBoundProperty>;
}

export struct ModuleObjCSelectorResolution {
  offset: usize;
  line: usize;
  column: usize;
  targetOffset: usize;
  ownerType: String;
  selector: String;
}

export struct ModuleExpressionResolution {
  offset: usize;
  line: usize;
  column: usize;
  typeName: String;
  targetName: String;
  typeIdentities: Array<ModuleTypeIdentity>;
}

export struct ModuleBindingResolution {
  offset: usize;
  line: usize;
  column: usize;
  name: String;
  mutableBinding: boolean;
  typeName: String;
  typeIdentities: Array<ModuleTypeIdentity>;
}

export struct ModuleTypeIdentity {
  path: String;
  targetModuleIndex: usize;
  targetSymbolIndex: usize;
}

export struct ModuleCallResolution {
  offset: usize;
  line: usize;
  column: usize;
  targetModuleIndex: usize;
  targetSymbolIndex: usize;
  kind: String;
  targetName: String;
  asynchronous: boolean;
  receiverMode: String;
  callableTypeParameterCount: usize;
  typeParameters: Array<String>;
  typeArguments: Array<String>;
  parameterModes: Array<String>;
  parameterTypes: Array<String>;
  returnType: String;
  errorType: String;
  foreignHeader: String;
  foreignSuccessValues: Array<String>;
  foreignArguments: Array<ModuleForeignArgument>;
  objectiveCSelector: String = "";
  // A C++ value-type method call: the member called on the receiver.
  cppMethodName: String = "";
  // The C++ integer type of each argument, or empty where Z's own is exact.
  cppArgumentTypes: Array<String> = Array<String>();
  objectiveCReceiverNativeType: String = "";
  objectiveCNativeReturnType: String = "";
  objectiveCReceiverHandoff: boolean = false;
  objectiveCOptionalSuper: boolean = false;
  objectiveCHandoffParameterObjects: Array<boolean> = Array<boolean>();
  objectiveCParameterNativeTypes: Array<String> = Array<String>();
  objectiveCAsyncCallbackParameter: Option<usize> = Option<usize>.none;
  objectiveCAsyncResultParameter: Option<usize> = Option<usize>.none;
  objectiveCAsyncErrorParameter: Option<usize> = Option<usize>.none;
  // The callee's foreignResultAcquire.
  foreignResultAcquire: String = "";
  comCall: ModuleComCall = ModuleComCall({});
}

// COM's own counting, as generated C defines it (appendComLifecycle). Every
// interface, and only an interface, is released this way.
export const comRelease: String = "z_com_release";
export const comShare: String = "z_com_share";

// A closure that C calls as an object: the object's interface has one method,
// Invoke, and its own reference count keeps the closure.
export struct ModuleComHandler {
  // Which argument the closure is, after the object.
  argument: usize;
  // The interface's C name, and the constant that holds its id, or "".
  interfaceName: String;
  identity: String;
  // A contract line says that C takes null in its place.
  nullable: boolean = false;
  // `kind:C type` for each argument of Invoke. The kinds are `value`,
  // `boolean`, `text`, `object`, and `maybe` for an object that may be null.
  parameters: Array<String>;
}

// An output that a contract line names with `out`: which argument it is, after
// the object, its kind as in `ModuleComCall.result`, and what C fills in.
export struct ModuleComOutput {
  argument: usize;
  kind: String;
  nativeType: String;
}

// How generated C makes a call that follows COM's rules: through the object's
// table, with text as UTF-16, and with the last parameter as the result.
export struct ModuleComCall {
  // The table's function, or "" for a plain function.
  slot: String = "";
  // It returns an HRESULT, and a negative one is thrown.
  status: boolean = false;
  // `value`, `text`, `hstring`, `bstr`, `address`, `handler`, `output` or
  // `null`, for each argument after the object. C reads an `address`, an id or
  // a struct, through a constant pointer.
  arguments: Array<String> = Array<String>();
  handlers: Array<ModuleComHandler> = Array<ModuleComHandler>();
  outputs: Array<ModuleComOutput> = Array<ModuleComOutput>();
  // What it gives: `value`, `boolean`, `text`, `hstring`, `bstr`, `object`,
  // `maybe` for an object that may be null, or "" for nothing.
  result: String = "";
  // The C type of the variable that receives an output parameter.
  resultType: String = "";
  // C's last two parameters are an interface's id and an untyped pointer to the
  // object that has it. The caller names the interface as a type argument.
  asks: boolean = false;
  // The constant that holds the id, once a call has named the interface.
  identity: String = "";
}

// Windows' texts that carry their length, and that only its own functions make
// and drop. A null one is empty.
export function isCountedText(in kind: String): boolean {
  return kind == "hstring" || kind == "bstr";
}

// Whether C takes null for this closure: `argument` counts after the object.
export function comHandlerMayBeNull(in call: ModuleComCall, argument: usize): boolean {
  for (const handler of call.handlers) {
    if (handler.argument == argument) return handler.nullable;
  }
  return false;
}

export function followsComRules(in call: ModuleComCall): boolean {
  return call.status || call.slot.byteLength > 0;
}

export struct ModuleForeignArgument {
  kind: String;
  source: usize;
  value: String;
  mode: String;
  thread: String;
  // A C callback adapter's native signature (NativeForeignCallbackContract).
  adapter: String = "";
  // C calls this callback exactly one time.
  calledOnce: boolean = false;
  // The string argument that chooses this declaration of the function.
  literal: String = "";
  // The C++ integer type the call gives this argument, when it must say so.
  cxxType: String = "";
  // For a callback's context or a byte buffer's length: the function and
  // parameter an error names.
  callbackFunction: String = "";
  callbackParameter: String = "";
  // For a number that starts at a byte buffer's length: that buffer's position.
  room: Option<usize> = Option<usize>.none;
}

export enum ModuleSymbolKind {
  constantSymbol,
  functionSymbol,
  structSymbol,
  classSymbol,
  traitSymbol,
  typeAliasSymbol,
  enumSymbol,
  namespaceSymbol,
  importedSymbol,
  // `export { name } from "module";` in ResolvedModule.reexports:
  // targetModule and importedName name the original declaration.
  reexportSymbol,
}

// A symbol that is being made or changed.
export struct ModuleSymbolDraft {
  // Derived from a checked std import; aliases must keep their intrinsic
  // identity when a public signature is rebased into another module.
  standardTypeName: String = "";
  // A boolean module constant whose value is known at compile time, so an
  // `if comptime` condition may name it (comptime.zs).
  compileTimeBoolean: boolean = false;
  name: String;
  kind: ModuleSymbolKind;
  exported: boolean;
  packageVisible: boolean;
  nativeCExport: boolean;
  targetModule: Option<usize>;
  importedName: String;
  valueType: String;
  functionSignature: Option<SharedFunctionSignature>;
  typeSignature: Option<ModuleTypeSignature>;
  foreignHeader: String;
  foreignSuccessValues: Array<String>;
  foreignArguments: Array<ModuleForeignArgument>;
  offset: usize;
  line: usize;
  column: usize;
  // A header's constant that is stored, so C can be lent its own address.
  foreignStored: boolean = false;
  // Non-empty for one member of a C++ overload set: every symbol sharing this
  // symbol's name is a candidate, and this is the set's qualified C++ name.
  foreignOverloadName: String = "";
  // "constructor" or "static" for a C++ value type's callable member.
  foreignMemberRole: String = "";
  // A Z `overload function`: every function symbol of this module that
  // shares its name is a member of the same set.
  overloaded: boolean = false;
  // For a header's namespace: its functions that a program can't call, and why.
  foreignLeftOutFunctions: Array<ModuleLeftOutMethod> = Array<ModuleLeftOutMethod>();
  // For the same: whether an Apple framework has the header, and the classes of
  // its C types that only other frameworks declare.
  foreignFramework: boolean = false;
  foreignUndeclaredClasses: Array<String> = Array<String>();
}

// One name of a module and what it names. Every module that imports a header
// holds the same entries for it, so what changes one puts another in its place.
export readonly class ModuleSymbol {
  standardTypeName: String;
  compileTimeBoolean: boolean;
  name: String;
  kind: ModuleSymbolKind;
  exported: boolean;
  packageVisible: boolean;
  nativeCExport: boolean;
  targetModule: Option<usize>;
  importedName: String;
  valueType: String;
  functionSignature: Option<SharedFunctionSignature>;
  typeSignature: Option<ModuleTypeSignature>;
  foreignHeader: String;
  foreignSuccessValues: Array<String>;
  foreignArguments: Array<ModuleForeignArgument>;
  offset: usize;
  line: usize;
  column: usize;
  foreignStored: boolean;
  foreignOverloadName: String;
  foreignMemberRole: String;
  overloaded: boolean;
  foreignLeftOutFunctions: Array<ModuleLeftOutMethod>;
  foreignFramework: boolean;
  foreignUndeclaredClasses: Array<String>;
}

export function moduleSymbol(draft: ModuleSymbolDraft): ModuleSymbol {
  const {
    standardTypeName,
    compileTimeBoolean,
    name,
    kind,
    exported,
    packageVisible,
    nativeCExport,
    targetModule,
    importedName,
    valueType,
    functionSignature,
    typeSignature,
    foreignHeader,
    foreignSuccessValues,
    foreignArguments,
    offset,
    line,
    column,
    foreignStored,
    foreignOverloadName,
    foreignMemberRole,
    overloaded,
    foreignLeftOutFunctions,
    foreignFramework,
    foreignUndeclaredClasses,
  } = move draft;
  return new ModuleSymbol({
    standardTypeName,
    compileTimeBoolean,
    name,
    kind,
    exported,
    packageVisible,
    nativeCExport,
    targetModule,
    importedName,
    valueType,
    functionSignature,
    typeSignature,
    foreignHeader,
    foreignSuccessValues,
    foreignArguments,
    offset,
    line,
    column,
    foreignStored,
    foreignOverloadName,
    foreignMemberRole,
    overloaded,
    foreignLeftOutFunctions,
    foreignFramework,
    foreignUndeclaredClasses,
  });
}

export function symbolDraft(in symbol: ModuleSymbol): ModuleSymbolDraft {
  let functionSignature = Option<SharedFunctionSignature>.none;
  match (in symbol.functionSignature) {
    some(shared) => functionSignature = Option.some(shared);
    none => {}
  }
  let typeSignature = Option<ModuleTypeSignature>.none;
  match (in symbol.typeSignature) {
    some(signature) => typeSignature = Option.some(signature);
    none => {}
  }
  return ModuleSymbolDraft({
    standardTypeName: copy symbol.standardTypeName,
    compileTimeBoolean: symbol.compileTimeBoolean,
    name: copy symbol.name,
    kind: symbol.kind,
    exported: symbol.exported,
    packageVisible: symbol.packageVisible,
    nativeCExport: symbol.nativeCExport,
    targetModule: symbol.targetModule,
    importedName: copy symbol.importedName,
    valueType: copy symbol.valueType,
    functionSignature,
    typeSignature,
    foreignHeader: copy symbol.foreignHeader,
    foreignSuccessValues: copy symbol.foreignSuccessValues,
    foreignArguments: copy symbol.foreignArguments,
    offset: symbol.offset,
    line: symbol.line,
    column: symbol.column,
    foreignStored: symbol.foreignStored,
    foreignOverloadName: copy symbol.foreignOverloadName,
    foreignMemberRole: copy symbol.foreignMemberRole,
    overloaded: symbol.overloaded,
    foreignLeftOutFunctions: copy symbol.foreignLeftOutFunctions,
    foreignFramework: symbol.foreignFramework,
    foreignUndeclaredClasses: copy symbol.foreignUndeclaredClasses,
  });
}

// Every name a header gives the modules that import it as `namespace`.
export readonly class SharedHeaderNames {
  namespace: String;
  symbols: Array<ModuleSymbol>;
  // The index in `symbols` each name has.
  indices: Map<String, usize>;
}

// An import of a header: its names are in the module's `symbols` from `start`.
export struct ModuleHeaderImport {
  start: usize;
  names: SharedHeaderNames;
  offset: usize;
  line: usize;
  column: usize;
}

export struct ModuleFieldSignature {
  name: String;
  typeName: String;
  classProperty: boolean = false;
  executorAffinity: String;
  visibility: String;
  readonlyField: boolean;
  hasDefault: boolean;
  // The default is one literal, or the `none` of an optional field.
  plainDefault: boolean = false;
  optionalField: boolean;
  // The field of a C struct that Z sets to the struct's size.
  foreignSize: boolean = false;
  viewLifetime: String;
  objectiveCGetter: String = "";
  objectiveCSetter: String = "";
  objectiveCOwnership: String = "";
  objectiveCNativeType: String = "";
  objectiveCProtocols: Array<String> = Array<String>();
  objectiveCAvailability: Array<ModuleObjCAvailabilitySignature> =
    Array<ModuleObjCAvailabilitySignature>();
}

export struct ModuleVariantSignature {
  name: String;
  payloadType: String;
}

export struct ModuleForeignUnionVariantSignature {
  name: String;
  member: String;
  payloadType: String;
  values: Array<String>;
}

export struct ModuleForeignUnionMatchVariant {
  name: String;
  member: String;
  payloadType: String;
  values: Array<String>;
  fallback: boolean;
}

export struct ModuleForeignUnionMatch {
  offset: usize;
  line: usize;
  column: usize;
  unionType: String;
  discriminantMember: String;
  discriminantType: String;
  variants: Array<ModuleForeignUnionMatchVariant>;
}

export struct ModuleObjCParameterProtocolSignature {
  parameterIndex: usize;
  protocolName: String;
}

// One `if available (...)`, by the offset of its condition: the version of the
// target platform that its block may use, and the question in C.
export struct ModuleAvailabilityCheck {
  offset: usize;
  version: String;
  condition: String;
}

export struct ModuleObjCAvailabilitySignature {
  platform: String;
  introduced: String;
  deprecated: boolean;
  deprecatedVersion: String;
  obsoleted: String;
  unavailable: boolean;
  message: String;
}

export struct ModuleObjCSelectorCallbackSignature {
  selectorParameter: usize;
  targetParameter: usize;
  signature: ModuleFunctionSignature;
  nativeReturnType: String;
  nativeParameterTypes: Array<String>;
  cardinality: String;
}

export struct ModuleMethodSignature {
  objectiveCSelectorCallbacks: Array<ModuleObjCSelectorCallbackSignature> = Array<ModuleObjCSelectorCallbackSignature>();
  name: String;
  staticMethod: boolean;
  visibility: String;
  receiverMode: String;
  signature: ModuleFunctionSignature;
  // `overload function`: one member of the type's set of this name.
  overloaded: boolean = false;
  // Where Z source declares it; zero for a foreign method.
  offset: usize = 0;
  line: usize = 0;
  column: usize = 0;
  objectiveCImplementationSelector: String = "";
  objectiveCSelector: String = "";
  objectiveCNativeReturnType: String = "";
  objectiveCNativeResultType: String = "";
  objectiveCParameterNativeTypes: Array<String> = Array<String>();
  objectiveCParameterProtocols: Array<ModuleObjCParameterProtocolSignature> =
    Array<ModuleObjCParameterProtocolSignature>();
  // For each argument, what the contract says of the block: "caller", "any",
  // "once" where any thread calls it one time, or "".
  objectiveCBlockThreads: Array<String> = Array<String>();
  objectiveCRequired: boolean = true;
  objectiveCReturnsInstanceType: boolean = false;
  objectiveCDesignatedInitializer: boolean = false;
  objectiveCRequiresSuper: boolean = false;
  objectiveCDirect: boolean = false;
  objectiveCConsumesSelf: boolean = false;
  objectiveCVariadic: boolean = false;
  // Indices refer to the native signature, before async callback projection.
  objectiveCConsumedParameters: Array<usize> = Array<usize>();
  objectiveCAvailability: Array<ModuleObjCAvailabilitySignature> =
    Array<ModuleObjCAvailabilitySignature>();
  objectiveCAsyncCallbackParameter: Option<usize> = Option<usize>.none;
  objectiveCAsyncResultParameter: Option<usize> = Option<usize>.none;
  objectiveCAsyncErrorParameter: Option<usize> = Option<usize>.none;
  // A C++ value-type method: the member called on the receiver, directly.
  cppNativeName: String = "";
  // As ModuleCallResolution.cppArgumentTypes.
  cppArgumentTypes: Array<String> = Array<String>();
  // Another C++ method shares this name; calls select by arguments.
  cppOverloaded: boolean = false;
}

export struct ModuleTypeParameterConstraint {
  parameter: String;
  traitName: String;
}

// A method that Z cannot call, and why.
export struct ModuleLeftOutMethod {
  name: String;
  reason: String;
}

// Resolved signatures are immutable evidence. Imports may share the same
// signature without sharing module-local names, locations, or visibility.
// Source-body refinements publish a replacement instead of mutating aliases.
export readonly class ModuleTypeSignature {
  nativeCName: String;
  nativeCUnderlyingType: String;
  typeParameters: Array<String>;
  typeParameterConstraints: Array<ModuleTypeParameterConstraint>;
  executorAffinity: String;
  implementedTraits: Array<String>;
  fields: Array<ModuleFieldSignature>;
  methods: Array<ModuleMethodSignature>;
  variants: Array<ModuleVariantSignature>;
  customDeinit: boolean;
  deinitThreadAny: boolean;
  customConstructor: boolean;
  // The first constructor. The C bridge to Stage 0 reads both by these names.
  constructorVisibility: String;
  constructorSignature: Option<ModuleFunctionSignature>;
  // Each named "constructor"; several only as an overload set.
  constructors: Array<ModuleMethodSignature>;
  foreignKind: String;
  foreignLayout: String;
  foreignNativeName: String;
  // For a C type without a class: whether the program can ask for its kind.
  foreignHasTypeId: boolean;
  foreignCanonicalNativeName: String;
  foreignUnderlyingType: String;
  foreignFlags: boolean;
  // A handle that points to `char`: C text.
  foreignText: boolean;
  foreignResourceRelease: String;
  // What the release takes after the handle, as C text: `, 0`.
  foreignReleaseArguments: String;
  // A shared (reference-counted) handle: the C function that takes another
  // reference, and the one that takes a floating reference. Empty otherwise.
  foreignResourceShare: String;
  foreignResourceClaim: String;
  // A handle that `extends` another: that type's name in its own module, and
  // the C expression over `z_value` that asks an object whether it is one.
  foreignHandleParent: String;
  foreignHandleTest: String;
  foreignDiscriminantMember: String;
  foreignDiscriminantType: String;
  foreignUnionVariants: Array<ModuleForeignUnionVariantSignature>;
  foreignFallbackVariant: String;
  foreignObjCSuperName: String;
  foreignObjCSubclassingRestricted: boolean;
  // Several threads may use one object of this Objective-C class at once.
  foreignObjCThreadShare: boolean;
  foreignObjCAvailability: Array<ModuleObjCAvailabilitySignature>;
  // Retain rejected ABI declarations for subclass validation without making
  // them available through ordinary method lookup or completion.
  foreignObjCUnrepresentableMethods: Array<ModuleMethodSignature>;
  // The methods of a COM interface that Z cannot call, for the error that says so.
  foreignLeftOutMethods: Array<ModuleLeftOutMethod>;
  foreignObjCProtocolName: String;
}

export function moduleTypeSignatureWithMethods(
  in signature: ModuleTypeSignature,
  methods: Array<ModuleMethodSignature>
): ModuleTypeSignature {
  return new ModuleTypeSignature({
    nativeCName: copy signature.nativeCName,
    nativeCUnderlyingType: copy signature.nativeCUnderlyingType,
    typeParameters: copy signature.typeParameters,
    typeParameterConstraints: copy signature.typeParameterConstraints,
    executorAffinity: copy signature.executorAffinity,
    implementedTraits: copy signature.implementedTraits,
    fields: copy signature.fields,
    methods,
    variants: copy signature.variants,
    customDeinit: signature.customDeinit,
    deinitThreadAny: signature.deinitThreadAny,
    customConstructor: signature.customConstructor,
    constructorVisibility: copy signature.constructorVisibility,
    constructorSignature: copy signature.constructorSignature,
    constructors: copy signature.constructors,
    foreignKind: copy signature.foreignKind,
    foreignLayout: copy signature.foreignLayout,
    foreignNativeName: copy signature.foreignNativeName,
    foreignHasTypeId: signature.foreignHasTypeId,
    foreignCanonicalNativeName: copy signature.foreignCanonicalNativeName,
    foreignUnderlyingType: copy signature.foreignUnderlyingType,
    foreignFlags: signature.foreignFlags,
    foreignText: signature.foreignText,
    foreignResourceRelease: copy signature.foreignResourceRelease,
    foreignReleaseArguments: copy signature.foreignReleaseArguments,
    foreignResourceShare: copy signature.foreignResourceShare,
    foreignResourceClaim: copy signature.foreignResourceClaim,
    foreignHandleParent: copy signature.foreignHandleParent,
    foreignHandleTest: copy signature.foreignHandleTest,
    foreignDiscriminantMember: copy signature.foreignDiscriminantMember,
    foreignDiscriminantType: copy signature.foreignDiscriminantType,
    foreignUnionVariants: copy signature.foreignUnionVariants,
    foreignFallbackVariant: copy signature.foreignFallbackVariant,
    foreignObjCSuperName: copy signature.foreignObjCSuperName,
    foreignObjCSubclassingRestricted: signature.foreignObjCSubclassingRestricted,
    foreignObjCThreadShare: signature.foreignObjCThreadShare,
    foreignObjCAvailability: copy signature.foreignObjCAvailability,
    foreignObjCUnrepresentableMethods: copy signature.foreignObjCUnrepresentableMethods,
    foreignLeftOutMethods: copy signature.foreignLeftOutMethods,
    foreignObjCProtocolName: copy signature.foreignObjCProtocolName,
  });
}

export struct ModuleFunctionSignature {
  // Source-body proof, or a foreign contract's call-scoped callback;
  // deliberately absent from structural function types.
  nonEscapingParameters: Array<usize> = Array<usize>();
  // Internal provenance of an inferred lexical closure, not source syntax or ABI.
  borrowedEnvironment: boolean = false;
  asynchronous: boolean;
  executorAffinity: String;
  threadContract: String;
  typeParameters: Array<String>;
  typeParameterConstraints: Array<ModuleTypeParameterConstraint>;
  parameterModes: Array<String>;
  parameterTypes: Array<String>;
  // As declared in Z source; empty for signatures that have no source names.
  parameterNames: Array<String> = Array<String>();
  // How many trailing parameters declare a default a call may omit.
  defaultedParameters: usize = 0;
  // On a signature being called: the emitted name of the overload-set member
  // it is, `m__O_...` or `Type.m__O_...`; empty for any other callee.
  overloadMember: String = "";
  // A C variadic function accepts promoted scalar or text arguments after these.
  variadic: boolean = false;
  // A foreign view result borrows from this parameter when present.
  viewParameter: Option<usize>;
  // Z view returns may conservatively borrow from several immutable inputs.
  viewParameters: Array<usize> = Array<usize>();
  // A transparent zero-argument accessor may return the ARC identity retained
  // by this Once<T> module cell in the signature's defining module.
  classIdentitySource: String = "";
  // A narrowly audited direct value-struct return may preserve which class
  // parameter supplied each direct class field.
  classIdentityFieldNames: Array<String> = Array<String>();
  classIdentityParameterIndices: Array<usize> = Array<usize>();
  // Foreign calls may invalidate outstanding views derived from these inputs.
  invalidatesParameters: Array<usize>;
  invalidatesLifetimes: Array<String>;
  returnType: String;
  errorType: String;
  // A foreign result of a shared handle type that came without a reference:
  // the call takes Z's own, by "share" or "claim".
  foreignResultAcquire: String = "";
  comCall: ModuleComCall = ModuleComCall({});
  // The systems a C function exists on, on its own symbol's signature only.
  foreignAvailability: Array<ModuleObjCAvailabilitySignature> = Array<ModuleObjCAvailabilitySignature>();
}

// A function's signature as its symbols hold it. A header's is made once: every
// module that imports the header has a symbol for it, and most use few of them.
export readonly class SharedFunctionSignature {
  signature: ModuleFunctionSignature;
}

export struct ModuleGraph {
  modules: Array<ResolvedModule>;
  dependencyOrder: Array<usize>;
  entry: usize;
  // In module order, and by place within each. A graph with errors answers
  // questions about its source; only one without them can be lowered.
  errors: Array<ModuleResolveError> = Array<ModuleResolveError>();
}
