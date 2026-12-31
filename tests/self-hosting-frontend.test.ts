import {
  assert,
  check,
  cli,
  decodeStage1ModuleGraphStream,
  diagnostics,
  encodeStage1ModuleBatch,
  hostToolchainTest,
  mkdtempSync,
  projectRoot,
  resolve,
  rmSync,
  spawnSync,
  test,
  writeFileSync,
} from "./support/bootstrap.ts";

test("lowers the complete native frontend graph to C", () => {
  const frontend = resolve(projectRoot, "compiler/frontend/parser-library.zs");
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", frontend],
    { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /void _z_function_\d+_appendCStringLiteral\(Z_String \*output_, Z_String const \*value_\);/);
  assert.match(
    emission.stdout,
    /Z___z_Result_String_String _z_function_\d+_emitLoweredC\(Z_LoweredProgram const \*program_, Z_String const \*embeddedRuntimeName_, Z_String const \*runtimeInitializerName_, bool runtimeInitializerRequiresMain_\);/,
  );
  assert.match(
    emission.stdout,
    /Z___z_Result_Stage1ModuleGraphResult_String _z_function_\d+_resolveModuleGraphPhase\(Z_String const \*entryPath_, Z_String const \*batch_\);/,
  );
  assert.match(
    emission.stdout,
    /typedef struct Z_ParsedModuleBatch \{\n  Z_Arena arena_;\n  Z___z_Array_ParsedModule const \* modules_;\n\} Z_ParsedModuleBatch;/,
  );
  assert.match(
    emission.stdout,
    /z_stage1_arena_create_\d+___z_Array_ParsedModule\(&\(arena_\), \(_z_stage1_live_parsed = false, parsed_\)\)/,
  );
  assert.match(
    emission.stdout,
    /\.payload = \{ \.success = \(Z_ParsedModuleBatch\)\{\.arena_ = \(_z_stage1_live_arena = false, arena_\), \.modules_ = storedModules_\}/,
  );
  const parsedBatchDestructor = emission.stdout.match(
    /static __attribute__\(\(unused\)\) void Z_ParsedModuleBatch_deinit\(Z_ParsedModuleBatch \*self\) \{[^]*?\n\}/,
  )?.[0] ?? "";
  assert.notEqual(parsedBatchDestructor, "");
  assert.match(parsedBatchDestructor, /Z_Arena_deinit\(&self->arena_\)/);
  assert.doesNotMatch(parsedBatchDestructor, /modules/);
  const directory = mkdtempSync("/tmp/z-self-host-frontend-");
  const executable = resolve(directory, "frontend");
  const compilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-O0",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-",
      "-o",
      executable,
    ],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
}, 240_000);

hostToolchainTest("resolves a canonical module graph directly from native Z ASTs", () => {
  const fixture = resolve(projectRoot, "tests/fixtures/self-host-module-resolver.zs");
  const result = spawnSync(process.execPath, [cli, "run", fixture], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout, "");

  const main = resolve(projectRoot, "examples/language/modules/main.zs");
  const integrated = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", main, "--timings"],
    { encoding: "utf8" },
  );
  assert.equal(integrated.status, 0, integrated.stderr);
  assert.match(integrated.stdout, /stage-1 resolver matches 4 modules, 5 local edges, and 19 symbols \(app-config\.zs -> math\.zs -> geometry\.zs -> main\.zs\)/);
  assert.match(integrated.stdout, /stage-1 resolver compiler index matches \d+ binding\/signature queries/);
  assert.match(integrated.stdout, /host discovery \(file I\/O \+ stage-0 import parse\): \d+\.\d{2} ms/);
  assert.match(integrated.stdout, /native phase \(FFI \+ lex \+ parse \+ resolve \+ graph stream decode\): \d+\.\d{2} ms/);
  assert.doesNotMatch(integrated.stdout, /compatibility stream decode/);
  assert.match(integrated.stdout, /compiler parity \+ semantic queries \(reused AST\): \d+\.\d{2} ms/);

  const ordinaryCheck = spawnSync(
    process.execPath,
    [cli, "check", main, "--native-frontend", "--timings"],
    { encoding: "utf8" },
  );
  assert.equal(ordinaryCheck.status, 0, ordinaryCheck.stderr);
  assert.match(
    ordinaryCheck.stdout,
    /main\.zs: native frontend hybrid matches 4 modules, 5 local edges, and 19 symbols/,
  );
  assert.match(ordinaryCheck.stdout, /native frontend hybrid compiler index matches \d+ binding\/signature queries/);
  assert.match(ordinaryCheck.stdout, /native frontend hybrid exports 3 inferred local binding contracts/);
  // Includes the two String-valued arms of the audit conditional, separately
  // from its boolean condition at the same starting source position.
  assert.match(ordinaryCheck.stdout, /native frontend hybrid exports 33 expression type contracts/);
  assert.match(ordinaryCheck.stdout, /native frontend hybrid observes \d+ function, \d+ method, and \d+ constructor stage-0 Z resolutions/);
  assert.match(ordinaryCheck.stdout, /native frontend hybrid observes \d+ aggregate, \d+ field, and \d+ enum-variant stage-0 Z resolutions/);
  assert.match(ordinaryCheck.stdout, /native frontend hybrid observes \d+ explicit type-use stage-0 Z resolutions/);
  assert.match(ordinaryCheck.stdout, /native frontend hybrid observes \d+ inferred local binding stage-0 Z resolutions/);
  assert.match(ordinaryCheck.stdout, /native frontend hybrid observes 33 expression stage-0 Z resolutions/);
  assert.match(ordinaryCheck.stdout, /native frontend hybrid uses \d+ function, \d+ method, and \d+ constructor native-authoritative contracts/);
  assert.match(ordinaryCheck.stdout, /native frontend hybrid uses \d+ aggregate, \d+ field, and \d+ enum-variant native-authoritative contracts/);
  assert.match(ordinaryCheck.stdout, /native frontend hybrid uses \d+ explicit type-use native-authoritative contracts/);
  assert.match(ordinaryCheck.stdout, /native frontend hybrid uses 3 inferred local binding native-authoritative contracts/);
  assert.match(ordinaryCheck.stdout, /native frontend hybrid uses 33 expression native-authoritative contracts/);
  assert.match(ordinaryCheck.stdout, /native frontend hybrid timing \(4 modules, cache hit\)/);
  assert.match(ordinaryCheck.stdout, /main\.zs: ok/);

  const timingsWithoutShadow = spawnSync(
    process.execPath,
    [cli, "check", main, "--timings"],
    { encoding: "utf8" },
  );
  assert.equal(timingsWithoutShadow.status, 1);
  assert.match(timingsWithoutShadow.stderr, /check --timings requires --native-frontend/);

  const invalidDirectory = mkdtempSync("/tmp/z-self-host-resolver-");
  const inferredBindings = resolve(invalidDirectory, "inferred-bindings.zs");
  writeFileSync(
    inferredBindings,
    "function identity<T>(value: T): T { return value; }\n"
      + "function main(): i32 {\n"
      + "  const value = identity(42);\n"
      + "  let answer = value;\n"
      + "  answer = answer + 1;\n"
      + "  const optional = Option<i32>.some(answer);\n"
      + "  return match (in optional) { some(value) => value; none => 0; };\n"
      + "}\n",
  );
  const inferredBindingEvidence = spawnSync(
    process.execPath,
    [cli, "check", inferredBindings, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(inferredBindingEvidence.status, 0, inferredBindingEvidence.stderr);
  assert.match(inferredBindingEvidence.stdout, /exports 4 inferred local binding contracts/);
  assert.match(inferredBindingEvidence.stdout, /observes 3 inferred local binding stage-0 Z resolutions/);
  assert.match(inferredBindingEvidence.stdout, /uses 3 inferred local binding native-authoritative contracts/);
  const inferredObservedExpressions = inferredBindingEvidence.stdout.match(
    /observes (\d+) expression stage-0 Z resolutions/,
  )?.[1];
  const inferredAuthoritativeExpressions = inferredBindingEvidence.stdout.match(
    /uses (\d+) expression native-authoritative contracts/,
  )?.[1];
  assert.match(inferredBindingEvidence.stdout, /exports [1-9]\d* expression type contracts/);
  assert.ok(inferredObservedExpressions);
  assert.equal(inferredAuthoritativeExpressions, inferredObservedExpressions);

  const wrappedBindingMain = resolve(invalidDirectory, "wrapped-binding-main.zs");
  const wrappedBindingModel = resolve(invalidDirectory, "wrapped-binding-model.zs");
  writeFileSync(
    wrappedBindingModel,
    "export struct Item { value: i32; }\n"
      + "export function optional(value: i32): Option<Item> {\n"
      + "  return Option.some(Item({ value }));\n"
      + "}\n",
  );
  writeFileSync(
    wrappedBindingMain,
    "import model from \"./wrapped-binding-model.zs\";\n"
      + "function main(): i32 {\n"
      + "  const wrapped = model.optional(42);\n"
      + "  return match (in wrapped) { some(item) => item.value; none => 0; };\n"
      + "}\n",
  );
  const wrappedBindingEvidence = spawnSync(
    process.execPath,
    [cli, "check", wrappedBindingMain, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(wrappedBindingEvidence.status, 0, wrappedBindingEvidence.stderr);
  assert.match(wrappedBindingEvidence.stdout, /exports 2 inferred local binding contracts/);
  assert.match(wrappedBindingEvidence.stdout, /observes 1 inferred local binding stage-0 Z resolutions/);
  assert.match(wrappedBindingEvidence.stdout, /uses 1 inferred local binding native-authoritative contracts/);
  const wrappedObservedExpressions = wrappedBindingEvidence.stdout.match(
    /observes (\d+) expression stage-0 Z resolutions/,
  )?.[1];
  const wrappedAuthoritativeExpressions = wrappedBindingEvidence.stdout.match(
    /uses (\d+) expression native-authoritative contracts/,
  )?.[1];
  assert.match(wrappedBindingEvidence.stdout, /exports [1-9]\d* expression type contracts/);
  assert.ok(wrappedObservedExpressions);
  assert.equal(wrappedAuthoritativeExpressions, wrappedObservedExpressions);

  const genericEvidenceMain = resolve(invalidDirectory, "generic-evidence-main.zs");
  const genericEvidenceModel = resolve(invalidDirectory, "generic-evidence-model.zs");
  writeFileSync(
    genericEvidenceModel,
    "export function identity<T>(value: T): T { return value; }\n"
      + "export struct Record<T> {\n"
      + "  value: T;\n"
      + "  function get(): T { return this.value; }\n"
      + "  function preserve<U>(candidate: U): U { return candidate; }\n"
      + "  static function echo(value: T): T { return value; }\n"
      + "}\n"
      + "export struct Utility {\n"
      + "  static function preserve<U>(candidate: U): U { return candidate; }\n"
      + "}\n"
      + "export class Holder<T> {\n"
      + "  value: T;\n"
      + "  constructor(value: T) { this.value = value; }\n"
      + "  function get(): T { return this.value; }\n"
      + "}\n"
      + "export class Slot<T> {\n"
      + "  value: T;\n"
      + "}\n"
      + "export class Choice<T> {\n"
      + "  constructor(left: T, right: T) {}\n"
      + "}\n",
  );
  writeFileSync(
    genericEvidenceMain,
    "import { identity as keep, Record as Entry, Holder as Stored, Slot as Cell, Utility } from \"./generic-evidence-model.zs\";\n"
      + "import model from \"./generic-evidence-model.zs\";\n"
      + "function main(): i32 {\n"
      + "  const label = \"é\";\n"
      + "  const record: Entry<i32> = Entry({ value: keep(20) });\n"
      + "  const echoed = Entry.echo(record.get());\n"
      + "  const preserved = record.preserve(1);\n"
      + "  const staticPreserved = Utility.preserve<i32>(1);\n"
      + "  const holder = new Stored(keep<i32>(22));\n"
      + "  const explicitHolder = new Stored<i32>(0);\n"
      + "  const namespacedHolder = new model.Holder(0);\n"
      + "  const cell = new Cell({ value: 0 });\n"
      + "  return echoed + preserved + staticPreserved + holder.get() + explicitHolder.get() + namespacedHolder.get() + cell.value;\n"
      + "}\n",
  );
  const genericEvidence = spawnSync(
    process.execPath,
    [cli, "check", genericEvidenceMain, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(genericEvidence.status, 0, genericEvidence.stderr);
  assert.match(genericEvidence.stdout, /native frontend hybrid exports 12 resolved call contracts/);
  assert.match(genericEvidence.stdout, /native frontend hybrid uses 2 function, 7 method, and 3 constructor native-authoritative contracts/);
  assert.match(genericEvidence.stdout, /native frontend hybrid uses 2 aggregate, 7 field, and 0 enum-variant native-authoritative contracts/);
  assert.match(genericEvidence.stdout, /native frontend hybrid uses 1 explicit type-use native-authoritative contract/);

  writeFileSync(
    genericEvidenceMain,
    "import { Choice } from \"./generic-evidence-model.zs\";\n"
      + "function main(): i32 { const choice = new Choice(1, true); return 0; }\n",
  );
  const conflictingConstructorInference = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", genericEvidenceMain],
    { encoding: "utf8" },
  );
  assert.equal(conflictingConstructorInference.status, 1);
  assert.match(conflictingConstructorInference.stderr, /conflicting inferred types for T in Choice\.constructor: i32 and boolean/);

  const genericErrorMain = resolve(invalidDirectory, "generic-error-main.zs");
  writeFileSync(
    genericErrorMain,
    "struct Failure { code: i32; }\n"
      + "function keep<T>(value: T): T throws Failure { return value; }\n"
      + "function load(): i32 throws Failure { return try keep(42); }\n"
      + "function main(): i32 { return 0; }\n",
  );
  const genericErrorEvidence = spawnSync(
    process.execPath,
    [cli, "check", genericErrorMain, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(genericErrorEvidence.status, 0, genericErrorEvidence.stderr);
  assert.match(genericErrorEvidence.stdout, /native frontend hybrid exports 1 resolved call contract/);
  assert.match(genericErrorEvidence.stdout, /native frontend hybrid uses 1 function, 0 method, and 0 constructor native-authoritative contracts/);

  const contextualClosureMain = resolve(invalidDirectory, "contextual-closure-main.zs");
  const contextualClosureModel = resolve(invalidDirectory, "contextual-closure-model.zs");
  writeFileSync(
    contextualClosureModel,
    "export struct Note { id: i32; }\n"
      + "export function apply<T>(in operation: (value: T) => T, value: T): T { return operation(value); }\n"
      + "export struct Store {\n"
      + "  function visit(in operation: (in note: Note) => i32): i32 {\n"
      + "    const note = Note({ id: 42 });\n"
      + "    return operation(note);\n"
      + "  }\n"
      + "}\n",
  );
  writeFileSync(
    contextualClosureMain,
    "import { apply, Store } from \"./contextual-closure-model.zs\";\n"
      + "function main(): i32 {\n"
      + "  const store = Store({});\n"
      + "  const applied = apply<i32>((value) => value + 1, 41);\n"
      + "  return store.visit((in note) => { return note.id; }) + applied - 42;\n"
      + "}\n",
  );
  const contextualClosure = spawnSync(
    process.execPath,
    [cli, "check", contextualClosureMain, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(contextualClosure.status, 0, contextualClosure.stderr);
  assert.match(contextualClosure.stdout, /native frontend hybrid uses 1 function, 1 method, and 0 constructor native-authoritative contracts/);

  const invalidMain = resolve(invalidDirectory, "main.zs");
  writeFileSync(invalidMain, `import { hidden } from "./values.zs"; function main(): i32 { return hidden(); }`);
  writeFileSync(resolve(invalidDirectory, "values.zs"), `function hidden(): i32 { return 42; }`);
  const invalid = spawnSync(process.execPath, [cli, "self-host-resolve", invalidMain], { encoding: "utf8" });
  assert.equal(invalid.status, 1);
  assert.match(invalid.stderr, /module \.\/values\.zs has no export hidden/);

  const unknownMain = resolve(invalidDirectory, "unknown.zs");
  writeFileSync(unknownMain, "function main(): i32 {\n  const known = 40;\n  return known + missing;\n}\n");
  const unknown = spawnSync(process.execPath, [cli, "self-host-resolve", unknownMain], { encoding: "utf8" });
  assert.equal(unknown.status, 1);
  assert.match(unknown.stderr, /unknown\.zs:3:18: unknown name missing/);
  const authoritativeUnknown = spawnSync(
    process.execPath,
    [cli, "check", unknownMain, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(authoritativeUnknown.status, 1);
  assert.match(authoritativeUnknown.stderr, /unknown\.zs:3:18: error: unknown name missing/);
  assert.match(authoritativeUnknown.stderr, /return known \+ missing;/);

  const unknownTypeMain = resolve(invalidDirectory, "unknown-type.zs");
  writeFileSync(unknownTypeMain, "function load(value: Option<Missing>): void {\n  return;\n}\n");
  const unknownType = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", unknownTypeMain],
    { encoding: "utf8" },
  );
  assert.equal(unknownType.status, 1);
  assert.match(unknownType.stderr, /unknown-type\.zs:1:29: unknown type Missing/);

  const mismatchMain = resolve(invalidDirectory, "type-mismatch.zs");
  writeFileSync(
    mismatchMain,
    "function main(): boolean {\n  const answer = 42;\n  return answer;\n}\n",
  );
  const mismatch = spawnSync(process.execPath, [cli, "self-host-resolve", mismatchMain], { encoding: "utf8" });
  assert.equal(mismatch.status, 1);
  assert.match(mismatch.stderr, /type-mismatch\.zs:3:10: expected boolean, found i32/);

  const operatorMain = resolve(invalidDirectory, "invalid-operator.zs");
  writeFileSync(operatorMain, "function main(): boolean {\n  return true + false;\n}\n");
  const operator = spawnSync(process.execPath, [cli, "self-host-resolve", operatorMain], { encoding: "utf8" });
  assert.equal(operator.status, 1);
  assert.match(operator.stderr, /invalid-operator\.zs:2:15: operator \+ requires matching numeric operands/);

  const callMain = resolve(invalidDirectory, "call-main.zs");
  writeFileSync(
    callMain,
    "import { add } from \"./math.zs\";\nfunction main(): i32 {\n  return add(true, 2);\n}\n",
  );
  writeFileSync(
    resolve(invalidDirectory, "math.zs"),
    "export function add(left: i32, right: i32): i32 { return left + right; }\n",
  );
  const invalidCall = spawnSync(process.execPath, [cli, "self-host-resolve", callMain], { encoding: "utf8" });
  assert.equal(invalidCall.status, 1);
  assert.match(invalidCall.stderr, /call-main\.zs:3:14: expected i32, found boolean/);

  const genericMain = resolve(invalidDirectory, "generic-main.zs");
  writeFileSync(
    genericMain,
    "import generic from \"./generic.zs\";\nfunction main(): i32 {\n  return generic.choose(42, true);\n}\n",
  );
  writeFileSync(
    resolve(invalidDirectory, "generic.zs"),
    "export function choose<T>(left: T, right: T): T { return left; }\n",
  );
  const invalidGeneric = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", genericMain],
    { encoding: "utf8" },
  );
  assert.equal(invalidGeneric.status, 1);
  assert.match(
    invalidGeneric.stderr,
    /generic-main\.zs:3:29: expected i32, found boolean/,
  );

  const matchMain = resolve(invalidDirectory, "match-main.zs");
  writeFileSync(
    matchMain,
    "enum State { ready, stopped, }\nfunction inspect(value: State): i32 {\n  return match (value) { ready => 1; };\n}\n",
  );
  const invalidMatch = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", matchMain],
    { encoding: "utf8" },
  );
  assert.equal(invalidMatch.status, 1);
  assert.match(
    invalidMatch.stderr,
    /match-main\.zs:3:10: non-exhaustive match; missing State\.stopped/,
  );

  writeFileSync(
    matchMain,
    "enum State { ready, stopped, }\nfunction inspect(value: State): i32 {\n"
      + "  return match (value) { ready => 1; _ => 0; };\n}\n",
  );
  const wildcardMatch = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", matchMain],
    { encoding: "utf8" },
  );
  assert.equal(wildcardMatch.status, 0, wildcardMatch.stderr);

  writeFileSync(
    matchMain,
    "enum State { ready, stopped, }\nfunction inspect(value: State): i32 {\n"
      + "  return match (value) { _ => 0; ready => 1; };\n}\n",
  );
  const unreachableWildcard = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", matchMain],
    { encoding: "utf8" },
  );
  assert.equal(unreachableWildcard.status, 1);
  assert.match(unreachableWildcard.stderr, /unreachable match arm after wildcard/);

  const importedMatchMain = resolve(invalidDirectory, "imported-match.zs");
  const importedMatchModel = resolve(invalidDirectory, "match-model.zs");
  writeFileSync(
    importedMatchModel,
    "export struct Envelope<T> {\n  value: T;\n}\n"
      + "export enum Lookup {\n  found Envelope<i32>,\n  missing,\n}\n",
  );
  writeFileSync(
    importedMatchMain,
    "import model from \"./match-model.zs\";\n"
      + "function inspect(value: model.Lookup): i32 {\n"
      + "  return match (value) {\n"
      + "    found({ value }) => value;\n"
      + "    missing => 0;\n"
      + "  };\n"
      + "}\n",
  );
  const importedMatch = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", importedMatchMain],
    { encoding: "utf8" },
  );
  assert.equal(importedMatch.status, 0, importedMatch.stderr);
  assert.match(importedMatch.stdout, /stage-1 resolver matches 2 modules, 1 local edge, and 4 symbols/);

  writeFileSync(
    importedMatchMain,
    "import { Lookup as State } from \"./match-model.zs\";\n"
      + "function inspect(value: State): i32 {\n"
      + "  return match (value) { found({ value }) => value; };\n"
      + "}\n",
  );
  const incompleteImportedMatch = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", importedMatchMain],
    { encoding: "utf8" },
  );
  assert.equal(incompleteImportedMatch.status, 1);
  assert.match(
    incompleteImportedMatch.stderr,
    /imported-match\.zs:3:10: non-exhaustive match; missing State\.missing/,
  );

  writeFileSync(
    importedMatchMain,
    "import model from \"./match-model.zs\";\n"
      + "function inspect(value: model.Lookup): i32 {\n"
      + "  return match (value) {\n"
      + "    found({ id }) => id;\n"
      + "    missing => 0;\n"
      + "  };\n"
      + "}\n",
  );
  const invalidImportedField = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", importedMatchMain],
    { encoding: "utf8" },
  );
  assert.equal(invalidImportedField.status, 1);
  assert.match(
    invalidImportedField.stderr,
    /payload model\.Envelope<i32> has no field id/,
  );

  const fieldMain = resolve(invalidDirectory, "field-main.zs");
  const fieldModel = resolve(invalidDirectory, "field-model.zs");
  writeFileSync(
    fieldModel,
    "export struct Record<T> {\n"
      + "  value: T;\n"
      + "  function get(): T { return this.value; }\n"
      + "  function preserve<U>(candidate: U): U { return candidate; }\n"
      + "  static function echo(candidate: T): T { return candidate; }\n"
      + "  private function hidden(): T { return this.value; }\n"
      + "}\n"
      + "export struct Frozen {\n  readonly value: i32;\n}\n"
      + "export class Secret {\n"
      + "  private value: i32;\n"
      + "  constructor(value: i32) { this.value = value; }\n"
      + "  function same(other: Secret): boolean { return other.value == this.value; }\n"
      + "}\n"
      + "export class Constructed {\n"
      + "  value: i32;\n"
      + "  constructor(value: i32) { this.value = value; }\n"
      + "}\n"
      + "export class Holder<T> {\n"
      + "  value: T;\n"
      + "  constructor(value: T) { this.value = value; }\n"
      + "}\n",
  );
  writeFileSync(
    fieldMain,
    "import model from \"./field-model.zs\";\n"
      + "function read(record: model.Record<i32>): i32 { return record.value; }\n",
  );
  const importedField = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", fieldMain],
    { encoding: "utf8" },
  );
  assert.equal(importedField.status, 0, importedField.stderr);

  writeFileSync(
    fieldMain,
    "import { Record as Entry } from \"./field-model.zs\";\n"
      + "function read(record: Entry<i32>): i32 { return record.missing; }\n",
  );
  const unknownImportedField = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", fieldMain],
    { encoding: "utf8" },
  );
  assert.equal(unknownImportedField.status, 1);
  assert.match(unknownImportedField.stderr, /type Entry<i32> has no field missing/);

  writeFileSync(
    fieldMain,
    "import model from \"./field-model.zs\";\n"
      + "function reveal(secret: model.Secret): i32 { return secret.value; }\n",
  );
  const privateImportedField = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", fieldMain],
    { encoding: "utf8" },
  );
  assert.equal(privateImportedField.status, 1);
  assert.match(privateImportedField.stderr, /field "value" is private to class "Secret"/);

  writeFileSync(
    fieldMain,
    "import model from \"./field-model.zs\";\n"
      + "function update(inout record: model.Record<i32>): void { record.value = true; }\n",
  );
  const invalidImportedFieldAssignment = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", fieldMain],
    { encoding: "utf8" },
  );
  assert.equal(invalidImportedFieldAssignment.status, 1);
  assert.match(invalidImportedFieldAssignment.stderr, /expected i32, found boolean/);

  writeFileSync(
    fieldMain,
    "import model from \"./field-model.zs\";\n"
      + "function update(inout frozen: model.Frozen): void { frozen.value = 42; }\n",
  );
  const readonlyImportedField = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", fieldMain],
    { encoding: "utf8" },
  );
  assert.equal(readonlyImportedField.status, 1);
  assert.match(readonlyImportedField.stderr, /cannot assign to readonly field "value"/);

  writeFileSync(
    fieldMain,
    "import model from \"./field-model.zs\";\n"
      + "function invalid(): model.Holder<i32> { return new model.Holder<i32>(true); }\n",
  );
  const invalidImportedConstructorArgument = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", fieldMain],
    { encoding: "utf8" },
  );
  assert.equal(invalidImportedConstructorArgument.status, 1);
  assert.match(invalidImportedConstructorArgument.stderr, /expected i32, found boolean/);

  writeFileSync(
    fieldMain,
    "import model from \"./field-model.zs\";\n"
      + "function read(record: model.Record<i32>): i32 {\n"
      + "  return record.get() + record.preserve(2) + model.Record.echo(3) - 5;\n"
      + "}\n",
  );
  const importedMethods = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", fieldMain],
    { encoding: "utf8" },
  );
  assert.equal(importedMethods.status, 0, importedMethods.stderr);

  writeFileSync(
    fieldMain,
    "import model from \"./field-model.zs\";\n"
      + "function read(record: model.Record<i32>): i32 { return record.preserve(true); }\n",
  );
  const mismatchedMethodResult = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", fieldMain],
    { encoding: "utf8" },
  );
  assert.equal(mismatchedMethodResult.status, 1);
  assert.match(mismatchedMethodResult.stderr, /expected i32, found boolean/);

  writeFileSync(
    fieldMain,
    "import model from \"./field-model.zs\";\n"
      + "function read(record: model.Record<i32>): i32 { return record.hidden(); }\n",
  );
  const privateImportedMethod = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", fieldMain],
    { encoding: "utf8" },
  );
  assert.equal(privateImportedMethod.status, 1);
  assert.match(privateImportedMethod.stderr, /method "hidden" is private to type "Record"/);

  writeFileSync(
    fieldMain,
    "import model from \"./field-model.zs\";\n"
      + "function read(record: model.Record<i32>): i32 { return record.missing(); }\n",
  );
  const unknownImportedMethod = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", fieldMain],
    { encoding: "utf8" },
  );
  assert.equal(unknownImportedMethod.status, 1);
  assert.match(unknownImportedMethod.stderr, /type model.Record<i32> has no method missing/);

  const identityModel = resolve(invalidDirectory, "identity-model.zs");
  const identityBridge = resolve(invalidDirectory, "identity-bridge.zs");
  const identityMain = resolve(invalidDirectory, "identity-main.zs");
  writeFileSync(
    identityModel,
    "export struct Record {\n"
      + "  id: i32;\n"
      + "  function choose<U>(left: U, right: U): U { return left; }\n"
      + "}\n"
      + "export struct Holder {\n"
      + "  record: Record;\n"
      + "  function get(): Record { return this.record; }\n"
      + "  static function keep(value: Record): Record { return value; }\n"
      + "}\n"
      + "export enum Lookup { found Record, missing, }\n",
  );
  writeFileSync(
    identityBridge,
    "import { Record } from \"./identity-model.zs\";\n"
      + "export function forward(value: Record): Record { return value; }\n"
      + "export function choose<T>(left: T, right: T): T { return left; }\n"
      + "export function initialize(out value: i32): void { value = 42; }\n",
  );
  writeFileSync(
    identityMain,
    "import model from \"./identity-model.zs\";\n"
      + "import { Record as Entry, Holder, Lookup } from \"./identity-model.zs\";\n"
      + "import bridge from \"./identity-bridge.zs\";\n"
      + "function through(value: Entry): model.Record { return bridge.forward(value); }\n"
      + "function field(holder: Holder): model.Record { return holder.record; }\n"
      + "function method(holder: model.Holder): Entry { return holder.get(); }\n"
      + "function staticMethod(value: model.Record): Entry { return Holder.keep(value); }\n"
      + "function genericDirect(left: Entry, right: model.Record): model.Record {\n"
      + "  return bridge.choose(left, right);\n"
      + "}\n"
      + "function genericNested(left: Option<Entry>, right: Option<model.Record>): Option<Entry> {\n"
      + "  return bridge.choose(left, right);\n"
      + "}\n"
      + "function genericFixed(left: Entry[2], right: model.Record[2]): Entry[2] {\n"
      + "  return bridge.choose(left, right);\n"
      + "}\n"
      + "function genericMethod(owner: Entry, left: Entry, right: model.Record): model.Record {\n"
      + "  return owner.choose(left, right);\n"
      + "}\n"
      + "function importedOutput(): i32 {\n"
      + "  let value: i32;\n"
      + "  bridge.initialize(out value);\n"
      + "  return value;\n"
      + "}\n"
      + "function matched(value: Lookup, fallback: Entry): model.Record {\n"
      + "  return match (value) { found(record) => record; missing => fallback; };\n"
      + "}\n",
  );
  const canonicalIdentity = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", identityMain],
    { encoding: "utf8" },
  );
  assert.equal(canonicalIdentity.status, 0, canonicalIdentity.stderr);
  assert.match(canonicalIdentity.stdout, /stage-1 resolver matches 3 modules, 4 local edges/);

  const bindingState = resolve(invalidDirectory, "binding-state.zs");
  writeFileSync(
    bindingState,
    "function mutateLocal(): i32 {\n"
      + "  let value = 1;\n"
      + "  value = 2;\n"
      + "  return value;\n"
      + "}\n"
      + "function mutateParameter(inout value: i32): void { value = 2; }\n"
      + "function initializeParameter(out value: i32): void { value = 1; }\n"
      + "function initializeValue(out value: i32): i32 { value = 40; return 0; }\n"
      + "function increase(inout value: i32): void { value = value + 2; }\n"
      + "function useCapabilities(): i32 {\n"
      + "  let value: i32;\n"
      + "  initializeValue(out value);\n"
      + "  increase(inout value);\n"
      + "  return value;\n"
      + "}\n"
      + "struct Counter {\n"
      + "  value: i32;\n"
      + "  function add(inout this, amount: i32): void { this.value = this.value + amount; }\n"
      + "  function read(): i32 { return this.value; }\n"
      + "}\n"
      + "function useMutableReceiver(): i32 {\n"
      + "  let counter = Counter({ value: 40 });\n"
      + "  counter.add(2);\n"
      + "  return counter.read();\n"
      + "}\n"
      + "class SharedCounter {\n"
      + "  value: i32;\n"
      + "  function add(inout this, amount: i32): void { this.value = this.value + amount; }\n"
      + "  function read(): i32 { return this.value; }\n"
      + "}\n"
      + "function useClassReceiver(): i32 {\n"
      + "  const counter = new SharedCounter({ value: 40 });\n"
      + "  counter.add(2);\n"
      + "  return counter.read();\n"
      + "}\n"
      + "function observePair(in first: i32, in second: i32): i32 { return first + second; }\n"
      + "function useSharedInput(value: i32): i32 { return observePair(value, value); }\n"
      + "function initializeBranch(flag: boolean, out value: i32): void {\n"
      + "  if (flag) { value = 1; } else { value = 2; }\n"
      + "}\n"
      + "function readBranch(flag: boolean): i32 {\n"
      + "  let value: i32;\n"
      + "  if (flag) { value = 1; } else { value = 2; }\n"
      + "  return value;\n"
      + "}\n",
  );
  const mutableBindings = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(mutableBindings.status, 0, mutableBindings.stderr);

  writeFileSync(
    bindingState,
    "function invalid(): i32 {\n"
      + "  const value = 1;\n"
      + "  value = 2;\n"
      + "  return value;\n"
      + "}\n",
  );
  const immutableLocal = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(immutableLocal.status, 1);
  assert.match(immutableLocal.stderr, /cannot assign to immutable binding "value"/);

  writeFileSync(
    bindingState,
    "function invalid(value: i32): void { value = 2; }\n",
  );
  const immutableValueParameter = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(immutableValueParameter.status, 1);
  assert.match(immutableValueParameter.stderr, /cannot assign to immutable binding "value"/);

  writeFileSync(
    bindingState,
    "function invalid(in value: i32): void { value = 2; }\n",
  );
  const immutableInputParameter = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(immutableInputParameter.status, 1);
  assert.match(immutableInputParameter.stderr, /cannot assign to immutable binding "value"/);

  writeFileSync(
    bindingState,
    "function invalid(): i32 {\n"
      + "  let value: i32;\n"
      + "  return value;\n"
      + "}\n",
  );
  const uninitializedRead = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(uninitializedRead.status, 1);
  assert.match(uninitializedRead.stderr, /use of uninitialized value "value"/);

  writeFileSync(
    bindingState,
    "function invalid(flag: boolean): i32 {\n"
      + "  let value: i32;\n"
      + "  if (flag) { value = 1; }\n"
      + "  return value;\n"
      + "}\n",
  );
  const maybeUninitializedRead = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(maybeUninitializedRead.status, 1);
  assert.match(
    maybeUninitializedRead.stderr,
    /value "value" may be uninitialized on another control-flow path/,
  );

  writeFileSync(
    bindingState,
    "function invalid(flag: boolean, out value: i32): void {\n"
      + "  if (flag) { value = 1; }\n"
      + "}\n",
  );
  const maybeUninitializedOutput = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(maybeUninitializedOutput.status, 1);
  assert.match(
    maybeUninitializedOutput.stderr,
    /out parameter "value" may be uninitialized on a successful return path/,
  );

  writeFileSync(
    bindingState,
    "function initialize(out value: i32): void { value = 1; }\n"
      + "function invalid(): i32 {\n"
      + "  let value: i32;\n"
      + "  initialize(value);\n"
      + "  return value;\n"
      + "}\n",
  );
  const missingOutCapability = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(missingOutCapability.status, 1);
  assert.match(
    missingOutCapability.stderr,
    /"initialize" requires out <mutable binding> for parameter 1/,
  );

  writeFileSync(
    bindingState,
    "function initialize(out value: i32): void { value = 1; }\n"
      + "function invalid(): void {\n"
      + "  const value = 0;\n"
      + "  initialize(out value);\n"
      + "}\n",
  );
  const immutableOutCapability = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(immutableOutCapability.status, 1);
  assert.match(
    immutableOutCapability.stderr,
    /out argument "value" requires a mutable let binding/,
  );

  writeFileSync(
    bindingState,
    "function increase(inout value: i32): void { value = value + 1; }\n"
      + "function invalid(): void {\n"
      + "  let value: i32;\n"
      + "  increase(inout value);\n"
      + "}\n",
  );
  const uninitializedInoutCapability = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(uninitializedInoutCapability.status, 1);
  assert.match(
    uninitializedInoutCapability.stderr,
    /inout argument "value" must be initialized before the call/,
  );

  writeFileSync(
    bindingState,
    "function observe(in value: i32): i32 { return value; }\n"
      + "function invalid(): i32 {\n"
      + "  let value = 1;\n"
      + "  return observe(inout value);\n"
      + "}\n",
  );
  const invalidExplicitCapability = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(invalidExplicitCapability.status, 1);
  assert.match(
    invalidExplicitCapability.stderr,
    /inout is not valid for an immutable borrow/,
  );

  writeFileSync(
    bindingState,
    "struct Counter {\n"
      + "  value: i32;\n"
      + "  function add(inout this, amount: i32): void { this.value = this.value + amount; }\n"
      + "}\n"
      + "function invalid(): void {\n"
      + "  const counter = Counter({ value: 1 });\n"
      + "  counter.add(1);\n"
      + "}\n",
  );
  const immutableMethodReceiver = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(immutableMethodReceiver.status, 1);
  assert.match(
    immutableMethodReceiver.stderr,
    /mutable method "add" cannot be called through immutable binding "counter"/,
  );

  writeFileSync(
    bindingState,
    "class Counter {\n"
      + "  value: i32;\n"
      + "  function add(inout this, amount: i32): void { this.value = this.value + amount; }\n"
      + "}\n"
      + "function invalid(in counter: Counter): void { counter.add(1); }\n",
  );
  const immutableClassBorrow = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(immutableClassBorrow.status, 1);
  assert.match(
    immutableClassBorrow.stderr,
    /mutable method "add" cannot be called through immutable binding "counter"/,
  );

  writeFileSync(
    bindingState,
    "struct Counter {\n"
      + "  value: i32;\n"
      + "  function add(inout this, amount: i32): void { this.value = this.value + amount; }\n"
      + "}\n"
      + "function invalid(): void { Counter({ value: 1 }).add(1); }\n",
  );
  const temporaryMethodReceiver = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(temporaryMethodReceiver.status, 1);
  assert.match(
    temporaryMethodReceiver.stderr,
    /mutable method "add" requires addressable let storage/,
  );

  writeFileSync(
    bindingState,
    "function combine(inout first: i32, inout second: i32): void {}\n"
      + "function invalid(): i32 {\n"
      + "  let value = 1;\n"
      + "  combine(inout value, inout value);\n"
      + "  return value;\n"
      + "}\n",
  );
  const overlappingArguments = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(overlappingArguments.status, 1);
  assert.match(
    overlappingArguments.stderr,
    /overlapping inout and inout uses of "value" in one call are not allowed/,
  );

  writeFileSync(
    bindingState,
    "class Counter { value: i32; }\n"
      + "function combine(inout updated: Counter, in observed: Counter): i32 {\n"
      + "  updated.value = updated.value + 1;\n"
      + "  return observed.value;\n"
      + "}\n"
      + "function invalid(): i32 {\n"
      + "  let primary = new Counter({ value: 41 });\n"
      + "  const alias = primary;\n"
      + "  return combine(inout primary, alias);\n"
      + "}\n",
  );
  const overlappingClassAliases = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(overlappingClassAliases.status, 1);
  assert.match(
    overlappingClassAliases.stderr,
    /overlapping inout and in uses of ARC aliases "primary" and "alias" in one call are not allowed/,
  );

  writeFileSync(
    bindingState,
    "class Counter { value: i32; }\n"
      + "function updateAndInspect(inout updated: Counter, in inspect: () => i32): i32 {\n"
      + "  updated.value = updated.value + 1;\n"
      + "  return inspect();\n"
      + "}\n"
      + "function invalid(): i32 {\n"
      + "  let primary = new Counter({ value: 41 });\n"
      + "  const alias = primary;\n"
      + "  return updateAndInspect(inout primary, (): i32 => alias.value);\n"
      + "}\n",
  );
  const capturedClassAlias = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(capturedClassAlias.status, 1);
  assert.match(
    capturedClassAlias.stderr,
    /overlapping inout and in uses of ARC aliases "primary" and "alias" in one call are not allowed/,
  );

  writeFileSync(
    bindingState,
    "class Counter {\n"
      + "  value: i32;\n"
      + "  function increment(inout this): void { this.value = this.value + 1; }\n"
      + "}\n"
      + "function observe(in value: Counter, in update: () => void): i32 {\n"
      + "  update();\n"
      + "  return value.value;\n"
      + "}\n"
      + "function invalid(): i32 {\n"
      + "  const primary = new Counter({ value: 41 });\n"
      + "  let alias = primary;\n"
      + "  return observe(primary, (): void => { if (true) alias.increment(); });\n"
      + "}\n",
  );
  const capturedClassMutation = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(capturedClassMutation.status, 1);
  assert.match(
    capturedClassMutation.stderr,
    /overlapping in and inout uses of ARC aliases "primary" and "alias" in one call are not allowed/,
  );

  writeFileSync(
    bindingState,
    "class Counter {\n"
      + "  value: i32;\n"
      + "  function increment(inout this): void { this.value = this.value + 1; }\n"
      + "}\n"
      + "function inspect(in operation: () => i32): i32 { return operation(); }\n"
      + "function valid(): i32 {\n"
      + "  let primary = new Counter({ value: 41 });\n"
      + "  const alias = primary;\n"
      + "  return inspect((): i32 => { primary.increment(); return alias.value; });\n"
      + "}\n",
  );
  const sequentialCapturedAliases = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(
    sequentialCapturedAliases.status,
    0,
    sequentialCapturedAliases.stderr,
  );

  writeFileSync(
    bindingState,
    "class Counter {\n"
      + "  value: i32;\n"
      + "  function increment(inout this): void { this.value = this.value + 1; }\n"
      + "}\n"
      + "function inspect(in operation: () => i32): i32 { return operation(); }\n"
      + "function mutateBorrow(inout counter: Counter): i32 {\n"
      + "  return inspect((): i32 => { counter.increment(); return counter.value; });\n"
      + "}\n"
      + "function valid(): i32 {\n"
      + "  const counter = new Counter({ value: 41 });\n"
      + "  return inspect((): i32 => { counter.increment(); return counter.value; });\n"
      + "}\n"
      + "function nested(): i32 {\n"
      + "  const counter = new Counter({ value: 41 });\n"
      + "  return inspect((): i32 => inspect((): i32 => { counter.increment(); return counter.value; }));\n"
      + "}\n",
  );
  const capturedClassMutationCapabilities = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(
    capturedClassMutationCapabilities.status,
    0,
    capturedClassMutationCapabilities.stderr,
  );

  writeFileSync(
    bindingState,
    "class Counter {\n"
      + "  value: i32;\n"
      + "  function increment(inout this): void { this.value = this.value + 1; }\n"
      + "}\n"
      + "function inspect(in operation: () => void): void { operation(); }\n"
      + "function invalid(in counter: Counter): void {\n"
      + "  inspect((): void => { counter.increment(); });\n"
      + "}\n",
  );
  const capturedImmutableClassBorrow = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(capturedImmutableClassBorrow.status, 1);
  assert.match(
    capturedImmutableClassBorrow.stderr,
    /mutable method "increment" cannot be called through immutable binding "counter"/,
  );

  writeFileSync(
    bindingState,
    "class Counter { value: i32; }\n"
      + "function inspect(in operation: () => void): void { operation(); }\n"
      + "function invalid(): void {\n"
      + "  const counter = new Counter({ value: 41 });\n"
      + "  inspect((): void => { counter = new Counter({ value: 42 }); });\n"
      + "}\n",
  );
  const capturedConstReassignment = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(capturedConstReassignment.status, 1);
  assert.match(
    capturedConstReassignment.stderr,
    /cannot assign to immutable binding "counter"/,
  );

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  function merge(inout this, other: Resource): void {}\n"
      + "  deinit {}\n"
      + "}\n"
      + "function invalid(): void {\n"
      + "  let resource = Resource({ id: 1 });\n"
      + "  resource.merge(resource);\n"
      + "}\n",
  );
  const overlappingReceiver = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(overlappingReceiver.status, 1);
  assert.match(
    overlappingReceiver.stderr,
    /overlapping inout and value uses of "resource" in one call are not allowed/,
  );

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  function finish(move this): void {}\n"
      + "  function invalid(): void { this.finish(); }\n"
      + "}\n",
  );
  const borrowedConsumingReceiver = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(borrowedConsumingReceiver.status, 1);
  assert.match(
    borrowedConsumingReceiver.stderr,
    /cannot move the borrowed method receiver `this`; declare `move this`/,
  );

  writeFileSync(
    bindingState,
    "struct Payload {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "struct Registry {\n"
      + "  payload: Payload;\n"
      + "  function finish(move this): Payload { return this.payload; }\n"
      + "}\n"
      + "function valid(): i32 {\n"
      + "  const registry = Registry({ payload: Payload({ id: 42 }) });\n"
      + "  const payload = registry.finish();\n"
      + "  return payload.id;\n"
      + "}\n",
  );
  const consumedReceiverField = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(consumedReceiverField.status, 0, consumedReceiverField.stderr);

  writeFileSync(
    bindingState,
    "struct Payload { id: i32; deinit {} }\n"
      + "struct Registry {\n"
      + "  payload: Payload;\n"
      + "  remaining: Payload;\n"
      + "  function finish(move this): Payload { return this.payload; }\n"
      + "}\n",
  );
  const partialReceiverMove = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(partialReceiverMove.status, 1);
  assert.match(
    partialReceiverMove.stderr,
    /cannot move an ownership-bearing field or element out of its owner/,
  );

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  function merge(move this, in other: Resource): void {}\n"
      + "}\n"
      + "function invalid(): void {\n"
      + "  const resource = Resource({ id: 1 });\n"
      + "  resource.merge(resource);\n"
      + "}\n",
  );
  const overlappingConsumingReceiver = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(overlappingConsumingReceiver.status, 1);
  assert.match(
    overlappingConsumingReceiver.stderr,
    /overlapping move and in uses of "resource" in one call are not allowed/,
  );

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "function consume(resource: Resource): void {}\n"
      + "function invalid(): i32 {\n"
      + "  const resource = Resource({ id: 1 });\n"
      + "  consume(resource);\n"
      + "  return resource.id;\n"
      + "}\n",
  );
  const movedOwnedArgument = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(movedOwnedArgument.status, 1);
  assert.match(movedOwnedArgument.stderr, /use of moved value "resource"/);

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "function consume(resource: Resource): void {}\n"
      + "function invalid(flag: boolean): i32 {\n"
      + "  const resource = Resource({ id: 1 });\n"
      + "  if (flag) { consume(resource); }\n"
      + "  return resource.id;\n"
      + "}\n",
  );
  const maybeMovedOwnedArgument = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(maybeMovedOwnedArgument.status, 1);
  assert.match(
    maybeMovedOwnedArgument.stderr,
    /value "resource" may have been moved on another control-flow path/,
  );

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "function consume(resource: Resource): void {}\n"
      + "function invalid(in resource: Resource): void { consume(resource); }\n",
  );
  const borrowedOwnedArgument = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(borrowedOwnedArgument.status, 1);
  assert.match(borrowedOwnedArgument.stderr, /cannot move borrowed parameter "resource"/);

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  function finish(move this): void {}\n"
      + "}\n"
      + "function invalid(): i32 {\n"
      + "  const resource = Resource({ id: 1 });\n"
      + "  resource.finish();\n"
      + "  return resource.id;\n"
      + "}\n",
  );
  const movedReceiver = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(movedReceiver.status, 1);
  assert.match(movedReceiver.stderr, /use of moved value "resource"/);

  writeFileSync(
    bindingState,
    "class Session {\n"
      + "  id: i32;\n"
      + "}\n"
      + "function retain(session: Session): void {}\n"
      + "function valid(session: Session): i32 {\n"
      + "  retain(session);\n"
      + "  return session.id;\n"
      + "}\n",
  );
  const copiedClassArgument = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(copiedClassArgument.status, 0, copiedClassArgument.stderr);

  const ownershipModel = resolve(invalidDirectory, "ownership-model.zs");
  const ownershipMain = resolve(invalidDirectory, "ownership-main.zs");
  writeFileSync(
    ownershipModel,
    "export struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "export struct Envelope { resource: Resource; }\n"
      + "export class Owner {\n"
      + "  resource: Resource;\n"
      + "  constructor(resource: Resource) { this.resource = resource; }\n"
      + "}\n"
      + "export function consume(resource: Resource): void {}\n",
  );
  writeFileSync(
    ownershipMain,
    "import native from \"./ownership-model.zs\";\n"
      + "function invalid(resource: native.Resource): i32 {\n"
      + "  native.consume(resource);\n"
      + "  return resource.id;\n"
      + "}\n",
  );
  const importedOwnedArgument = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", ownershipMain],
    { encoding: "utf8" },
  );
  assert.equal(importedOwnedArgument.status, 1);
  assert.match(importedOwnedArgument.stderr, /use of moved value "resource"/);

  writeFileSync(
    ownershipMain,
    "import native from \"./ownership-model.zs\";\n"
      + "function invalid(resource: native.Resource): i32 {\n"
      + "  const envelope = native.Envelope({ resource });\n"
      + "  return resource.id;\n"
      + "}\n",
  );
  const importedAggregateField = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", ownershipMain],
    { encoding: "utf8" },
  );
  assert.equal(importedAggregateField.status, 1);
  assert.match(importedAggregateField.stderr, /use of moved value "resource"/);

  writeFileSync(
    ownershipMain,
    "import native from \"./ownership-model.zs\";\n"
      + "function invalid(resource: native.Resource): i32 {\n"
      + "  const owner = new native.Owner(resource);\n"
      + "  return resource.id;\n"
      + "}\n",
  );
  const importedOwnedConstructorArgument = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", ownershipMain],
    { encoding: "utf8" },
  );
  assert.equal(importedOwnedConstructorArgument.status, 1);
  assert.match(importedOwnedConstructorArgument.stderr, /use of moved value "resource"/);

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "enum ResourceState { ready Resource, empty, }\n"
      + "function invalid(state: ResourceState): i32 {\n"
      + "  const observed = match (state) {\n"
      + "    ready(resource) => resource.id;\n"
      + "    empty => 0;\n"
      + "  };\n"
      + "  const again = state;\n"
      + "  return observed;\n"
      + "}\n",
  );
  const consumingMatchSubject = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(consumingMatchSubject.status, 1);
  assert.match(consumingMatchSubject.stderr, /use of moved value "state"/);

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "enum ResourceState { ready Resource, empty, }\n"
      + "function valid(in state: ResourceState): i32 {\n"
      + "  const first = match (in state) { ready(resource) => resource.id; empty => 0; };\n"
      + "  const second = match (in state) { ready(resource) => resource.id; empty => 0; };\n"
      + "  return first + second;\n"
      + "}\n",
  );
  const repeatedBorrowedMatch = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(repeatedBorrowedMatch.status, 0, repeatedBorrowedMatch.stderr);

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "enum ResourceState { ready Resource, empty, }\n"
      + "function consume(resource: Resource): void {}\n"
      + "function invalid(in state: ResourceState): i32 {\n"
      + "  return match (in state) {\n"
      + "    ready(resource) => { consume(resource); select 1; }\n"
      + "    empty => 0;\n"
      + "  };\n"
      + "}\n",
  );
  const borrowedMatchPayload = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(borrowedMatchPayload.status, 1);
  assert.match(borrowedMatchPayload.stderr, /cannot move borrowed match binding "resource"/);

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "enum ResourceState { ready Resource, empty, }\n"
      + "function consume(resource: Resource): void {}\n"
      + "function valid(state: ResourceState): i32 {\n"
      + "  return match (state) {\n"
      + "    ready(resource) => { consume(resource); select 1; }\n"
      + "    empty => 0;\n"
      + "  };\n"
      + "}\n",
  );
  const transferredMatchPayload = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(transferredMatchPayload.status, 0, transferredMatchPayload.stderr);

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "enum Choice { yes, no, }\n"
      + "function consume(resource: Resource): void {}\n"
      + "function invalid(choice: Choice, resource: Resource): i32 {\n"
      + "  const observed = match (choice) {\n"
      + "    yes => { consume(resource); select 1; }\n"
      + "    no => 0;\n"
      + "  };\n"
      + "  return resource.id + observed;\n"
      + "}\n",
  );
  const conditionalArmMove = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(conditionalArmMove.status, 1);
  assert.match(
    conditionalArmMove.stderr,
    /value "resource" may have been moved on another control-flow path/,
  );

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "enum Choice { yes, no, }\n"
      + "function consume(resource: Resource): void {}\n"
      + "function invalid(choice: Choice, resource: Resource): i32 {\n"
      + "  const observed = match (choice) {\n"
      + "    yes => { consume(resource); select 1; }\n"
      + "    no => { consume(resource); select 0; }\n"
      + "  };\n"
      + "  return resource.id + observed;\n"
      + "}\n",
  );
  const definiteArmMove = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(definiteArmMove.status, 1);
  assert.match(definiteArmMove.stderr, /use of moved value "resource"/);

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "struct Envelope { resource: Resource; }\n"
      + "enum ResourceState { ready Envelope, empty, }\n"
      + "function consume(resource: Resource): void {}\n"
      + "function invalid(state: ResourceState): i32 {\n"
      + "  return match (state) {\n"
      + "    ready({ resource }) => { consume(resource); select 1; }\n"
      + "    empty => 0;\n"
      + "  };\n"
      + "}\n",
  );
  const borrowedDestructuredField = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(borrowedDestructuredField.status, 1);
  assert.match(
    borrowedDestructuredField.stderr,
    /cannot move borrowed match binding "resource"/,
  );

  writeFileSync(
    bindingState,
    "enum Choice { yes, no, }\n"
      + "function invalid(): i32 {\n"
      + "  return match (in Choice.yes) { yes => 1; no => 0; };\n"
      + "}\n",
  );
  const borrowedTemporaryMatch = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(borrowedTemporaryMatch.status, 1);
  assert.match(
    borrowedTemporaryMatch.stderr,
    /match \(in \.\.\.\) requires stored enum storage/,
  );

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "function invalid(): i32 {\n"
      + "  const first = Resource({ id: 1 });\n"
      + "  const second = first;\n"
      + "  return first.id;\n"
      + "}\n",
  );
  const movedInitializer = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(movedInitializer.status, 1);
  assert.match(movedInitializer.stderr, /use of moved value "first"/);

  writeFileSync(
    bindingState,
    "class Session { id: i32; }\n"
      + "function valid(): i32 {\n"
      + "  const first = new Session({ id: 20 });\n"
      + "  const second = first;\n"
      + "  return first.id + second.id;\n"
      + "}\n",
  );
  const copiedClassInitializer = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(copiedClassInitializer.status, 0, copiedClassInitializer.stderr);

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "class Owner {\n"
      + "  resource: Resource;\n"
      + "  constructor(resource: Resource) { this.resource = resource; }\n"
      + "}\n"
      + "function invalid(): i32 {\n"
      + "  const resource = Resource({ id: 1 });\n"
      + "  const owner = new Owner(resource);\n"
      + "  return resource.id;\n"
      + "}\n",
  );
  const movedConstructorArgument = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(movedConstructorArgument.status, 1);
  assert.match(movedConstructorArgument.stderr, /use of moved value "resource"/);

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "class Inspector { constructor(in resource: Resource) {} }\n"
      + "function valid(in resource: Resource): i32 {\n"
      + "  const inspector = new Inspector(resource);\n"
      + "  return resource.id;\n"
      + "}\n",
  );
  const borrowedConstructorArgument = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(borrowedConstructorArgument.status, 0, borrowedConstructorArgument.stderr);

  writeFileSync(
    bindingState,
    "struct Counter { value: i32; }\n"
      + "class Mutator {\n"
      + "  constructor(inout counter: Counter) { counter.value = counter.value + 1; }\n"
      + "}\n"
      + "function invalid(): i32 {\n"
      + "  let counter = Counter({ value: 1 });\n"
      + "  const mutator = new Mutator(counter);\n"
      + "  return counter.value;\n"
      + "}\n",
  );
  const implicitMutableConstructorArgument = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(implicitMutableConstructorArgument.status, 1);
  assert.match(
    implicitMutableConstructorArgument.stderr,
    /requires inout <mutable binding> for parameter 1/,
  );

  writeFileSync(
    bindingState,
    "struct Counter { value: i32; }\n"
      + "class Initializer { constructor(out value: i32) { value = 42; } }\n"
      + "function valid(): i32 {\n"
      + "  let value: i32;\n"
      + "  const initializer = new Initializer(out value);\n"
      + "  return value;\n"
      + "}\n",
  );
  const initializedConstructorOutput = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(initializedConstructorOutput.status, 0, initializedConstructorOutput.stderr);

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "function invalid(): i32 {\n"
      + "  let target = Resource({ id: 1 });\n"
      + "  const source = Resource({ id: 2 });\n"
      + "  target = source;\n"
      + "  return source.id;\n"
      + "}\n",
  );
  const movedAssignment = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(movedAssignment.status, 1);
  assert.match(movedAssignment.stderr, /use of moved value "source"/);

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "function invalid(): i32 {\n"
      + "  const resource = Resource({ id: 1 });\n"
      + "  const values = [resource];\n"
      + "  return resource.id;\n"
      + "}\n",
  );
  const movedArrayElement = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(movedArrayElement.status, 1);
  assert.match(movedArrayElement.stderr, /use of moved value "resource"/);

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "struct Envelope { resource: Resource; }\n"
      + "enum ResourceState { ready Envelope, empty, }\n"
      + "function invalid(): i32 {\n"
      + "  const resource = Resource({ id: 1 });\n"
      + "  const state = ResourceState.ready(Envelope({ resource }));\n"
      + "  return resource.id;\n"
      + "}\n",
  );
  const movedNestedConstruction = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(movedNestedConstruction.status, 1);
  assert.match(movedNestedConstruction.stderr, /use of moved value "resource"/);

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "function invalid(flag: boolean): i32 {\n"
      + "  const first = Resource({ id: 1 });\n"
      + "  const second = Resource({ id: 2 });\n"
      + "  const selected = flag ? first : second;\n"
      + "  return first.id;\n"
      + "}\n",
  );
  const conditionalDestinationMove = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(conditionalDestinationMove.status, 1);
  assert.match(
    conditionalDestinationMove.stderr,
    /value "first" may have been moved on another control-flow path/,
  );

  writeFileSync(
    bindingState,
    "struct Resource {\n"
      + "  id: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "function invalid(in resource: Resource): Resource {\n"
      + "  return resource;\n"
      + "}\n",
  );
  const borrowedReturn = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(borrowedReturn.status, 1);
  assert.match(borrowedReturn.stderr, /cannot move borrowed parameter "resource"/);

  writeFileSync(
    bindingState,
    "struct Problem { code: i32; }\n"
      + "function fallible(): i32 throws Problem { return 42; }\n"
      + "function invalid(): i32 { return fallible(); }\n",
  );
  const unhandledThrowingCall = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(unhandledThrowingCall.status, 1);
  assert.match(unhandledThrowingCall.stderr, /throwing call requires `attempt` or `try`/);

  writeFileSync(
    bindingState,
    "struct Problem { code: i32; }\n"
      + "function fallible(): i32 throws Problem { return 42; }\n"
      + "function invalid(): String { return `value=${fallible()}`; }\n",
  );
  const interpolatedThrowingCall = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(interpolatedThrowingCall.status, 1);
  assert.match(interpolatedThrowingCall.stderr, /throwing call requires `attempt` or `try`/);

  writeFileSync(
    bindingState,
    "struct Problem { code: i32; }\n"
      + "function fallible(): i32 throws Problem { return 42; }\n"
      + "function valid(): i32 {\n"
      + "  const result = attempt fallible();\n"
      + "  return match (result) {\n"
      + "    success(value) => value;\n"
      + "    failure(problem) => problem.code;\n"
      + "  };\n"
      + "}\n",
  );
  const materializedThrowingCall = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(materializedThrowingCall.status, 0, materializedThrowingCall.stderr);

  writeFileSync(
    bindingState,
    "function stable(): i32 { return 42; }\n"
      + "function invalid(): i32 { const result = attempt stable(); return 0; }\n",
  );
  const attemptNonThrowingCall = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(attemptNonThrowingCall.status, 1);
  assert.match(attemptNonThrowingCall.stderr, /attempt requires a throwing function call/);

  writeFileSync(
    bindingState,
    "struct Problem { code: i32; }\n"
      + "function fallible(): i32 throws Problem { return 42; }\n"
      + "function invalid(): i32 { return try fallible(); }\n",
  );
  const propagatedWithoutErrorType = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(propagatedWithoutErrorType.status, 1);
  assert.match(propagatedWithoutErrorType.stderr, /try requires an enclosing throwing function/);

  writeFileSync(
    bindingState,
    "struct FirstError { code: i32; }\n"
      + "struct SecondError { code: i32; }\n"
      + "function first(): i32 throws FirstError { return 1; }\n"
      + "function invalid(): i32 throws SecondError { return try first(); }\n",
  );
  const incompatiblePropagatedError = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(incompatiblePropagatedError.status, 1);
  assert.match(
    incompatiblePropagatedError.stderr,
    /cannot propagate FirstError from a function throwing SecondError/,
  );

  writeFileSync(
    bindingState,
    "struct Problem { code: i32; }\n"
      + "function fallible(): i32 throws Problem { return 42; }\n"
      + "function valid(): i32 throws Problem { return try fallible(); }\n",
  );
  const compatiblePropagatedError = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(compatiblePropagatedError.status, 0, compatiblePropagatedError.stderr);

  writeFileSync(
    bindingState,
    "struct Problem { code: i32; }\n"
      + "function invalid(): i32 { throw Problem({ code: 1 }); }\n",
  );
  const throwWithoutErrorType = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(throwWithoutErrorType.status, 1);
  assert.match(throwWithoutErrorType.stderr, /function "invalid" does not declare an error type/);

  writeFileSync(
    bindingState,
    "struct Problem { code: i32; }\n"
      + "function invalid(): i32 throws Problem { throw 1; }\n",
  );
  const incompatibleThrownError = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(incompatibleThrownError.status, 1);
  assert.match(incompatibleThrownError.stderr, /expected Problem, found i32/);

  writeFileSync(
    bindingState,
    "struct Problem { code: i32; }\n"
      + "class Session {\n"
      + "  id: i32;\n"
      + "  constructor(id: i32) throws Problem { this.id = id; }\n"
      + "}\n"
      + "function invalid(): i32 { return new Session(42).id; }\n",
  );
  const unhandledThrowingConstructor = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(unhandledThrowingConstructor.status, 1);
  assert.match(
    unhandledThrowingConstructor.stderr,
    /throwing constructor requires `attempt` or `try`/,
  );

  writeFileSync(
    bindingState,
    "struct Problem { code: i32; }\n"
      + "class Session {\n"
      + "  id: i32;\n"
      + "  constructor(id: i32) throws Problem { this.id = id; }\n"
      + "}\n"
      + "function valid(): i32 {\n"
      + "  const result = attempt new Session(42);\n"
      + "  return match (result) {\n"
      + "    success(session) => session.id;\n"
      + "    failure(problem) => problem.code;\n"
      + "  };\n"
      + "}\n",
  );
  const materializedThrowingConstructor = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(materializedThrowingConstructor.status, 0, materializedThrowingConstructor.stderr);

  writeFileSync(
    bindingState,
    "struct Problem { code: i32; }\n"
      + "class Reader {\n"
      + "  function load(): i32 throws Problem { return 42; }\n"
      + "}\n"
      + "function valid(reader: Reader): i32 throws Problem { return try reader.load(); }\n",
  );
  const propagatedMethodError = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(propagatedMethodError.status, 0, propagatedMethodError.stderr);

  writeFileSync(
    bindingState,
    "struct Problem { code: i32; }\n"
      + "function fail<T>(error: T): i32 throws T { throw error; }\n"
      + "function valid(): i32 {\n"
      + "  const result = attempt fail(Problem({ code: 7 }));\n"
      + "  return match (result) {\n"
      + "    success(value) => value;\n"
      + "    failure(problem) => problem.code;\n"
      + "  };\n"
      + "}\n",
  );
  const inferredGenericError = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(inferredGenericError.status, 0, inferredGenericError.stderr);

  const errorModel = resolve(invalidDirectory, "error-model.zs");
  const errorMain = resolve(invalidDirectory, "error-main.zs");
  writeFileSync(
    errorModel,
    "export struct Problem { code: i32; }\n"
      + "export function fallible(): i32 throws Problem { return 42; }\n",
  );
  writeFileSync(
    errorMain,
    "import { Problem as Issue, fallible } from \"./error-model.zs\";\n"
      + "function valid(): i32 throws Issue { return try fallible(); }\n",
  );
  const importedPropagatedError = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", errorMain],
    { encoding: "utf8" },
  );
  assert.equal(importedPropagatedError.status, 0, importedPropagatedError.stderr);

  writeFileSync(
    bindingState,
    "function valid(): i32 {\n"
      + "  const add: (first: i32, second: i32) => i32 = (left: i32, right: i32): i32 => left + right;\n"
      + "  return add(20, 22);\n"
      + "}\n",
  );
  const localClosureCall = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(localClosureCall.status, 0, localClosureCall.stderr);

  writeFileSync(
    bindingState,
    "function invalid(): i32 {\n"
      + "  const identity = (value: i32): i32 => value;\n"
      + "  return identity(\"wrong\");\n"
      + "}\n",
  );
  const invalidClosureArgument = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(invalidClosureArgument.status, 1);
  assert.match(invalidClosureArgument.stderr, /expected i32, found String/);

  writeFileSync(
    bindingState,
    "function invalid(): i32 {\n"
      + "  const value = 41;\n"
      + "  const increment = (): i32 => { value = value + 1; return value; };\n"
      + "  return increment();\n"
      + "}\n",
  );
  const immutableClosureCapture = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(immutableClosureCapture.status, 1);
  assert.match(immutableClosureCapture.stderr, /cannot assign to immutable binding "value"/);

  writeFileSync(
    bindingState,
    "struct Resource { id: i32; deinit {} }\n"
      + "function valid(): i32 {\n"
      + "  const resource = Resource({ id: 21 });\n"
      + "  const inspect = (): i32 => resource.id;\n"
      + "  return inspect() + resource.id;\n"
      + "}\n",
  );
  const borrowedClosureCapture = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(borrowedClosureCapture.status, 0, borrowedClosureCapture.stderr);

  writeFileSync(
    bindingState,
    "struct Resource { id: i32; deinit {} }\n"
      + "function absent(): Option<Resource> { return Option<Resource>.none; }\n",
  );
  const emptyOwnedOption = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(emptyOwnedOption.status, 0, emptyOwnedOption.stderr);

  writeFileSync(
    bindingState,
    "enum Choice { yes, no }\n"
      + "function inspect(choice: Choice): i32 {\n"
      + "  match (choice) {\n"
      + "    yes => return 1;\n"
      + "    no => {}\n"
      + "  }\n"
      + "  return 0;\n"
      + "}\n",
  );
  const returnFromMatchArm = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(returnFromMatchArm.status, 0, returnFromMatchArm.stderr);

  writeFileSync(
    bindingState,
    "struct Resource { id: i32; deinit {} }\n"
      + "function choose(flag: boolean): Resource {\n"
      + "  const resource = Resource({ id: 42 });\n"
      + "  if (flag) return resource;\n"
      + "  return resource;\n"
      + "}\n",
  );
  const moveOnExitingBranch = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(moveOnExitingBranch.status, 0, moveOnExitingBranch.stderr);

  writeFileSync(
    bindingState,
    "function initializedOnContinuingBranch(flag: boolean): i32 {\n"
      + "  let value: i32;\n"
      + "  if (flag) value = 42; else return 0;\n"
      + "  return value;\n"
      + "}\n",
  );
  const initializedContinuingBranch = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(initializedContinuingBranch.status, 0, initializedContinuingBranch.stderr);

  writeFileSync(
    bindingState,
    "struct Resource { id: i32; deinit {} }\n"
      + "function invalid(): i32 {\n"
      + "  const resource = Resource({ id: 42 });\n"
      + "  const inspect: () => i32 = move (): i32 => resource.id;\n"
      + "  return resource.id;\n"
      + "}\n",
  );
  const movedClosureCapture = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(movedClosureCapture.status, 1);
  assert.match(movedClosureCapture.stderr, /use of moved value "resource"/);

  writeFileSync(
    bindingState,
    "function valid(): i32 {\n"
      + "  let value = 40;\n"
      + "  const increment = (inout target: i32): void => { target = target + 2; };\n"
      + "  increment(inout value);\n"
      + "  return value;\n"
      + "}\n",
  );
  const closureCapability = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", bindingState],
    { encoding: "utf8" },
  );
  assert.equal(closureCapability.status, 0, closureCapability.stderr);

  const encoded = encodeStage1ModuleBatch([{
    path: "/a.zs",
    source: "é",
    packageSpecifiers: [],
  }]);
  assert.equal(encoded.byteLength, 64 + Buffer.byteLength("/a.zs") + Buffer.byteLength("é"));
  const callEvidenceGraph = decodeStage1ModuleGraphStream(
    "entry\t0000000000000000\n"
    + "module\t2f612e7a73\n"
    + "symbol\t0000000000000000\tfunction\t6964656e74697479\t1\t0\t-\t6964656e74697479\t0000000000000000\t0000000000000001\t0000000000000001\n"
    + "signature\t0000000000000000\t0000000000000000\t0\t54\t\t\t\t0000000000000001\t0000000000000001\t54\t76616c7565\t54\n"
    + "callResolution\t0000000000000000\t000000000000002a\t0000000000000002\t000000000000000a\t0000000000000000\t0000000000000000\t66756e6374696f6e\t6964656e74697479\t0\t\t693332\t\t0000000000000001\t0000000000000001\t0000000000000001\t54\t693332\t76616c7565\t693332\n"
    + "bindingResolution\t0000000000000000\t000000000000001e\t0000000000000002\t0000000000000007\t76616c7565\t0\t693332\t0000000000000000\n"
    + "expressionResolution\t0000000000000000\t000000000000002a\t0000000000000002\t000000000000000a\t693332\t\t0000000000000000\n"
    + "order\t0000000000000000\n",
  );
  assert.deepEqual(callEvidenceGraph.modules[0].callResolutions, [{
    offset: 42,
    line: 2,
    column: 10,
    targetModule: 0,
    targetSymbol: 0,
    kind: "function",
    targetName: "identity",
    asynchronous: false,
    receiverMode: "",
    callableTypeParameterCount: 1,
    returnType: "i32",
    errorType: null,
    typeParameters: ["T"],
    typeArguments: ["i32"],
    parameterModes: ["value"],
    parameterTypes: ["i32"],
  }]);
  assert.deepEqual(callEvidenceGraph.modules[0].bindingResolutions, [{
    offset: 30,
    line: 2,
    column: 7,
    name: "value",
    mutableBinding: false,
    typeName: "i32",
    typeIdentities: [],
  }]);
  assert.deepEqual(callEvidenceGraph.modules[0].expressionResolutions, [{
    offset: 42,
    line: 2,
    column: 10,
    typeName: "i32",
    targetName: "",
    typeIdentities: [],
  }]);
  const structuralTopology = decodeStage1ModuleGraphStream("", {
    entry: 1,
    modules: [
      {
        path: "/dependency.zs",
        dependencies: [],
        symbols: [{
          name: "value",
          kind: "function",
          exported: true,
          targetModule: null,
          importedName: "",
          functionSignature: {
            asynchronous: true,
            executorAffinity: "thread.main",
            threadContract: null,
            typeParameters: ["T"],
            typeParameterConstraints: [{ parameter: "T", traitName: "Named" }],
            parameterModes: ["in"],
            parameterTypes: ["T"],
            returnType: "T",
            errorType: "LookupError",
          },
          offset: 0,
          line: 1,
          column: 1,
        }, {
          name: "Resource",
          kind: "class",
          exported: true,
          targetModule: null,
          importedName: "",
          typeSignature: {
            typeParameters: ["T"],
            typeParameterConstraints: [{ parameter: "T", traitName: "Named" }],
            executorAffinity: "thread.main",
            implementedTraits: ["Measured"],
            fields: [{
              name: "value",
              typeName: "T",
              executorAffinity: null,
              visibility: "private",
              readonlyField: true,
              hasDefault: false,
              optionalField: false,
            }],
            methods: [{
              name: "read",
              staticMethod: false,
              visibility: "public",
              receiverMode: "in",
              signature: {
                asynchronous: false,
                executorAffinity: "thread.main",
                threadContract: null,
                typeParameters: [],
                typeParameterConstraints: [],
                parameterModes: [],
                parameterTypes: [],
                returnType: "T",
                errorType: null,
              },
            }],
            variants: [],
            customDeinit: true,
            customConstructor: true,
            constructorVisibility: "public",
            constructorSignature: {
              asynchronous: false,
              executorAffinity: "thread.main",
              threadContract: null,
              typeParameters: [],
              typeParameterConstraints: [],
              parameterModes: ["in"],
              parameterTypes: ["T"],
              returnType: "Resource<T>",
              errorType: null,
            },
          },
          offset: 20,
          line: 2,
          column: 1,
        }, {
          name: "State",
          kind: "enum",
          exported: true,
          targetModule: null,
          importedName: "",
          typeSignature: {
            typeParameters: [],
            typeParameterConstraints: [],
            executorAffinity: null,
            implementedTraits: [],
            fields: [],
            methods: [],
            variants: [
              { name: "idle", payloadType: null },
              { name: "ready", payloadType: "Resource<i32>" },
            ],
            customDeinit: false,
            customConstructor: false,
            constructorVisibility: "public",
            constructorSignature: null,
          },
          offset: 40,
          line: 3,
          column: 1,
        }],
        callResolutions: [{
          offset: 60,
          line: 4,
          column: 10,
          targetModule: 0,
          targetSymbol: 0,
          kind: "function",
          targetName: "value",
          asynchronous: true,
          receiverMode: "",
          callableTypeParameterCount: 1,
          typeParameters: ["T"],
          typeArguments: ["i32"],
          parameterModes: ["in"],
          parameterTypes: ["i32"],
          returnType: "i32",
          errorType: "LookupError",
        }],
        bindingResolutions: [{
          offset: 70,
          line: 5,
          column: 7,
          name: "resource",
          mutableBinding: false,
          typeName: "Resource<i32>",
          typeIdentities: [{
            path: "0",
            targetModule: 0,
            targetSymbol: 1,
          }],
        }],
        expressionResolutions: [{
          offset: 80,
          line: 6,
          column: 3,
          typeName: "State",
          targetName: "",
          typeIdentities: [{
            path: "",
            targetModule: 0,
            targetSymbol: 2,
          }],
        }],
      },
      {
        path: "/main.zs",
        dependencies: [0],
        symbols: [{
          name: "renamed",
          kind: "imported",
          exported: false,
          targetModule: 0,
          importedName: "value",
          offset: 7,
          line: 1,
          column: 8,
        }],
      },
    ],
    dependencyOrder: [0, 1],
  });
  assert.equal(structuralTopology.entry, 1);
  assert.deepEqual(
    structuralTopology.modules.map((module) => ({
      path: module.path,
      dependencies: module.dependencies,
    })),
    [
      { path: "/dependency.zs", dependencies: [] },
      { path: "/main.zs", dependencies: [0] },
    ],
  );
  assert.deepEqual(structuralTopology.dependencyOrder, [0, 1]);
  assert.deepEqual(structuralTopology.modules[0].symbols[0].functionSignature, {
    asynchronous: true,
    executorAffinity: "thread.main",
    threadContract: null,
    typeParameters: ["T"],
    typeParameterConstraints: [{ parameter: "T", traitName: "Named" }],
    parameterModes: ["in"],
    parameterTypes: ["T"],
    returnType: "T",
    errorType: "LookupError",
  });
  assert.deepEqual(
    structuralTopology.modules[0].symbols[1].typeSignature,
    {
      nativeCName: "",
      nativeCUnderlyingType: "",
      typeParameters: ["T"],
      typeParameterConstraints: [{ parameter: "T", traitName: "Named" }],
      executorAffinity: "thread.main",
      implementedTraits: ["Measured"],
      fields: [{
        name: "value",
        typeName: "T",
        executorAffinity: null,
        visibility: "private",
        readonlyField: true,
        hasDefault: false,
        optionalField: false,
      }],
      methods: [{
        name: "read",
        staticMethod: false,
        visibility: "public",
        receiverMode: "in",
        signature: {
          asynchronous: false,
          executorAffinity: "thread.main",
          threadContract: null,
          typeParameters: [],
          typeParameterConstraints: [],
          parameterModes: [],
          parameterTypes: [],
          returnType: "T",
          errorType: null,
        },
      }],
      variants: [],
      customDeinit: true,
      customConstructor: true,
      constructorVisibility: "public",
      constructorSignature: {
        asynchronous: false,
        executorAffinity: "thread.main",
        threadContract: null,
        typeParameters: [],
        typeParameterConstraints: [],
        parameterModes: ["in"],
        parameterTypes: ["T"],
        returnType: "Resource<T>",
        errorType: null,
      },
    },
  );
  assert.deepEqual(structuralTopology.modules[0].symbols[2].typeSignature?.variants, [
    { name: "idle", payloadType: null },
    { name: "ready", payloadType: "Resource<i32>" },
  ]);
  assert.deepEqual(structuralTopology.modules[0].callResolutions, [{
    offset: 60,
    line: 4,
    column: 10,
    targetModule: 0,
    targetSymbol: 0,
    kind: "function",
    targetName: "value",
    asynchronous: true,
    receiverMode: "",
    callableTypeParameterCount: 1,
    typeParameters: ["T"],
    typeArguments: ["i32"],
    parameterModes: ["in"],
    parameterTypes: ["i32"],
    returnType: "i32",
    errorType: "LookupError",
  }]);
  assert.deepEqual(structuralTopology.modules[0].bindingResolutions, [{
    offset: 70,
    line: 5,
    column: 7,
    name: "resource",
    mutableBinding: false,
    typeName: "Resource<i32>",
    typeIdentities: [{ path: "0", targetModule: 0, targetSymbol: 1 }],
  }]);
  assert.deepEqual(structuralTopology.modules[0].expressionResolutions, [{
    offset: 80,
    line: 6,
    column: 3,
    typeName: "State",
    targetName: "",
    typeIdentities: [{ path: "", targetModule: 0, targetSymbol: 2 }],
  }]);
  assert.deepEqual(structuralTopology.modules[1].symbols[0], {
    name: "renamed",
    kind: "imported",
    exported: false,
    nativeCExport: false,
    targetModule: 0,
    importedName: "value",
    functionSignature: null,
    typeSignature: null,
    location: { offset: 7, line: 1, column: 8 },
  });
  assert.throws(() => decodeStage1ModuleGraphStream("order\n"), /did not contain an entry/);
  assert.throws(
    () => decodeStage1ModuleGraphStream("entry\t0000000000000001\nmodule\t2f612e7a73\norder\t0000000000000000\n"),
    /entry is outside the module batch/,
  );
  assert.throws(
    () => decodeStage1ModuleGraphStream(
      "entry\t0000000000000000\n"
      + "module\t2f612e7a73\n"
      + "symbol\t0000000000000000\tunknown\t76616c7565\t1\t0\t-\t76616c7565\t0000000000000000\t0000000000000001\t0000000000000001\n"
      + "order\t0000000000000000\n",
    ),
    /malformed stage-1 module symbol kind/,
  );
  assert.throws(
    () => decodeStage1ModuleGraphStream(
      "entry\t0000000000000000\n"
      + "module\t2f612e7a73\n"
      + "signature\t0000000000000000\t0000000000000000\t0\t693332\t\t\t\t0000000000000000\t0000000000000000\n"
      + "order\t0000000000000000\n",
    ),
    /function signature appeared before its symbol/,
  );
  assert.throws(
    () => decodeStage1ModuleGraphStream(
      "entry\t0000000000000000\n"
      + "module\t2f612e7a73\n"
      + "symbol\t0000000000000000\tfunction\t76616c7565\t1\t0\t-\t76616c7565\t0000000000000000\t0000000000000001\t0000000000000001\n"
      + "signature\t0000000000000000\t0000000000000000\t0\t693332\t\t\t\t0000000000000000\t0000000000000001\t626164\t693332\n"
      + "order\t0000000000000000\n",
    ),
    /malformed stage-1 function parameter mode/,
  );
  assert.throws(
    () => decodeStage1ModuleGraphStream(
      "entry\t0000000000000000\n"
      + "module\t2f612e7a73\n"
      + "symbol\t0000000000000000\tclass\t536563726574\t1\t0\t-\t536563726574\t0000000000000000\t0000000000000001\t0000000000000001\n"
      + "typeSignature\t0000000000000000\t0000000000000000\t0000000000000000\t0000000000000000\t0000000000000000\t0\t1\t\t\t\n"
      + "constructorSignature\t0000000000000000\t0000000000000000\t7075626c6963\t0\t536563726574\t\t0000000000000000\t0000000000000001\t626164\t693332\n"
      + "order\t0000000000000000\n",
    ),
    /malformed stage-1 constructor parameter mode/,
  );
  assert.throws(
    () => decodeStage1ModuleGraphStream(
      "entry\t0000000000000000\n"
      + "module\t2f612e7a73\n"
      + "symbol\t0000000000000000\tenum\t5374617465\t1\t0\t-\t5374617465\t0000000000000000\t0000000000000001\t0000000000000001\n"
      + "typeSignature\t0000000000000000\t0000000000000000\t0000000000000000\t0000000000000000\t0000000000000001\t0\t0\t\t\t\n"
      + "order\t0000000000000000\n",
    ),
    /malformed stage-1 type signature arity/,
  );
  assert.throws(
    () => decodeStage1ModuleGraphStream(
      "entry\t0000000000000000\n"
      + "module\t2f612e7a73\n"
      + "symbol\t0000000000000000\tstruct\t506f696e74\t1\t0\t-\t506f696e74\t0000000000000000\t0000000000000001\t0000000000000001\n"
      + "typeSignature\t0000000000000000\t0000000000000000\t0000000000000000\t0000000000000000\t0000000000000000\t0\t0\t\t\t\n"
      + "methodSignature\t0000000000000000\t0000000000000000\t72656164\t0\t7075626c6963\t626164\t0\t693332\t\t\t\t0000000000000000\t0000000000000000\n"
      + "order\t0000000000000000\n",
    ),
    /malformed stage-1 method receiver mode/,
  );
}, 60_000);

test("rejects executor-affinity violations in the native resolver", () => {
  const cases = [
    {
      fixture: "self-host-reject-thread-affinity-field.zs",
      diagnostic: 'field "Application.published" requires thread.main executor context',
    },
    {
      fixture: "self-host-reject-thread-affinity-method.zs",
      diagnostic: 'method "Application.publishedValue" requires thread.main executor context',
    },
    {
      fixture: "self-host-reject-thread-affinity-function.zs",
      diagnostic: 'function "publishedValue" requires thread.main executor context',
    },
    {
      fixture: "self-host-reject-executor-handle-member.zs",
      diagnostic: 'method "Application.windowValue" requires thread.main executor context',
    },
  ] as const;

  for (const testCase of cases) {
    const input = resolve(projectRoot, "tests/fixtures", testCase.fixture);
    const result = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", input],
      { encoding: "utf8" },
    );
    assert.equal(result.status, 1, `${testCase.fixture}\n${result.stderr}`);
    assert.ok(result.stderr.includes(testCase.diagnostic), result.stderr);
  }

  const transportable = resolve(
    projectRoot,
    "tests/fixtures/self-host-executor-handle-aggregate-valid.zs",
  );
  const transportableResult = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", transportable],
    { encoding: "utf8" },
  );
  assert.equal(transportableResult.status, 0, transportableResult.stderr);
});

test("matches trait executor-affinity conformance in both semantic frontends", () => {
  const invalid = resolve(
    projectRoot,
    "tests/fixtures/self-host-reject-trait-executor.zs",
  );
  const expected = "method MainService.invoke does not match trait requirement AsyncService.invoke";
  const stage0 = spawnSync(process.execPath, [cli, "check", invalid], {
    encoding: "utf8",
  });
  assert.equal(stage0.status, 1, stage0.stderr);
  assert.ok(stage0.stderr.includes(expected), stage0.stderr);

  const native = spawnSync(process.execPath, [cli, "self-host-resolve", invalid], {
    encoding: "utf8",
  });
  assert.equal(native.status, 1, native.stderr);
  assert.ok(native.stderr.includes(expected), native.stderr);

  const broader = resolve(
    projectRoot,
    "tests/fixtures/self-host-trait-executor-broader-valid.zs",
  );
  const broaderStage0 = spawnSync(process.execPath, [cli, "check", broader], {
    encoding: "utf8",
  });
  assert.equal(broaderStage0.status, 0, broaderStage0.stderr);
  const broaderNative = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", broader],
    { encoding: "utf8" },
  );
  assert.equal(broaderNative.status, 0, broaderNative.stderr);
});

test("rejects class-field views from identities with hidden aliases natively", () => {
  for (const fixture of [
    "self-host-reject-shared-class-field-view.zs",
    "self-host-reject-escaped-class-field-view.zs",
    "self-host-reject-stored-class-field-view.zs",
    "self-host-reject-custom-constructor-class-field-view.zs",
  ]) {
    const input = resolve(projectRoot, "tests/fixtures", fixture);
    const result = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", input],
      { encoding: "utf8" },
    );
    assert.equal(result.status, 1, `${fixture}\n${result.stderr}`);
    assert.match(
      result.stderr,
      /class-field projection requires locally contained ARC identity "document"/,
    );
  }
});

test("keeps readonly collection storage owned in both semantic frontends", () => {
  const directory = mkdtempSync("/tmp/z-native-readonly-ownership-");
  const input = resolve(directory, "main.zs");
  function rejected(source: string, message: RegExp): void {
    writeFileSync(input, source);
    for (const command of ["check", "self-host-resolve"]) {
      const result = spawnSync(process.execPath, [cli, command, input], {
        encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL",
      });
      assert.equal(result.status, 1, `${command}\n${source}\n${result.stderr}`);
      assert.match(result.stderr, message);
    }
  }
  try {
    for (const type of [
      "readonly Array<i32>", "readonly Array<String>",
      "readonly Map<String, i32>", "readonly Set<i32>",
      "Option<readonly Array<i32>>", "Result<readonly Array<i32>, i32>",
    ]) {
      const prelude = 'import { Map, Set } from "std/collections";\n'
        + `readonly struct Context { values: ${type}; }\n`
        + 'readonly class Application { context: Context; }\n';
      rejected(prelude
        + 'function inspect(in app: Application): void { const values = app.context.values; }\n',
      /cannot move an ownership-bearing field or element out of its owner/);
      rejected(prelude
        + `function consume(value: ${type}): void {}\n`
        + 'function inspect(in app: Application): void { consume(app.context.values); }\n',
      /cannot move an ownership-bearing field or element out of its owner/);
      rejected(prelude
        + 'function consume(value: Context): void {}\n'
        + 'function inspect(value: Context): void { consume(value); consume(value); }\n',
      /use of moved value "value"/);
    }
    rejected('type Arguments = readonly Array<String>;\n'
      + 'struct Holder<T> { value: T; }\n'
      + 'function inspect(in holder: Holder<Arguments>): void { const values = holder.value; }\n',
    /cannot move an ownership-bearing field or element out of its owner/);
    for (const [type, mutations] of [
      ["readonly Array<String>", ['push("changed")', "clear()", "freeze()"]],
      ["readonly Map<String, i32>", ['set("changed", 1)', 'remove("changed")', 'delete("changed")', "clear()", "freeze()"]],
      ["readonly Set<String>", ['add("changed")', 'remove("changed")', 'delete("changed")', "clear()", "freeze()"]],
    ] as const) {
      for (const mutation of mutations) {
        for (const snapshot of type === "readonly Array<String>" ? ["values", "copy values"] : ["values"]) {
          const source = 'import { Map, Set } from "std/collections";\n'
            + `type Frozen = ${type};\n`
            + `function inspect(in values: Frozen): void {\n`
            + (snapshot === "values" ? "" : `  const snapshot = ${snapshot};\n`)
            + `  ${snapshot === "values" ? "values" : "snapshot"}.${mutation};\n}\n`;
          rejected(source, /readonly.*mutat|cannot mutate|has no.*method/);
        }
      }
    }
    rejected('struct Resource { value: i32; deinit {} }\n'
      + 'function inspect(in values: readonly Array<Resource>): void { const snapshot = copy values; }\n',
    /cannot be explicitly copied|cannot.*copy|does not support.*copy/);
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("borrows readonly class fields through shared ARC identity in both semantic frontends", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-readonly-class-field-borrow.zs",
  );
  const stage0 = spawnSync(process.execPath, [cli, "check", input], {
    encoding: "utf8",
  });
  assert.equal(stage0.status, 0, stage0.stderr);
  const native = spawnSync(process.execPath, [cli, "self-host-resolve", input], {
    encoding: "utf8",
  });
  assert.equal(native.status, 0, native.stderr);
});

test("tracks one canonical ARC identity through a transparent Once accessor natively", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-reject-once-accessor-alias/main.zs",
  );
  const result = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", input],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 1, result.stderr);
  assert.match(
    result.stderr,
    /overlapping inout and in uses of ARC aliases "primary" and "alias" in one call are not allowed/,
  );

  const valid = resolve(
    projectRoot,
    "tests/fixtures/self-host-reject-once-accessor-alias/valid.zs",
  );
  const validResult = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", valid],
    { encoding: "utf8" },
  );
  assert.equal(validResult.status, 0, validResult.stderr);
});

test("retains inferred ARC class fields without redundant imports natively", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-transitive-class-field/main.zs",
  );
  const stage0 = spawnSync(process.execPath, [cli, "check", input], {
    encoding: "utf8",
  });
  assert.equal(stage0.status, 0, stage0.stderr);

  const native = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", input],
    { encoding: "utf8" },
  );
  assert.equal(native.status, 0, native.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /Z_Counter_retain\(config_->counter_\)/);

  const directory = mkdtempSync("/tmp/z-transitive-class-field-");
  try {
    const executable = resolve(directory, "program");
    const compilation = spawnSync(
      "clang",
      ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
      { encoding: "utf8", input: emission.stdout },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8" });
    assert.equal(execution.status, 0, execution.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("tracks ARC identities through direct fields and audited struct returns natively", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-reject-aggregate-class-alias/main.zs",
  );
  const result = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", input],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 1, result.stderr);
  assert.match(
    result.stderr,
    /overlapping inout and in uses of ARC aliases "application" and "context\.application" in one call are not allowed/,
  );

  for (const [fixture, pattern] of [
    ["projected.zs", /ARC aliases "application" and "observed"/],
    ["assigned.zs", /ARC aliases "application" and "context\.application"/],
    ["opaque.zs", /ARC aliases "application" and "context\.application"/],
    ["branch-disagreement.zs", /ARC aliases "application" and "context\.application"/],
    ["match-disagreement.zs", /ARC aliases "application" and "context\.application"/],
    ["match-shadowing.zs", /ARC aliases "application" and "context\.application"/],
    ["match-expression-opaque.zs", /ARC aliases "application" and "context\.application"/],
  ] as const) {
    const rejected = spawnSync(
      process.execPath,
      [
        cli,
        "self-host-resolve",
        resolve(
          projectRoot,
          "tests/fixtures/self-host-reject-aggregate-class-alias",
          fixture,
        ),
      ],
      { encoding: "utf8" },
    );
    assert.equal(rejected.status, 1, rejected.stderr);
    assert.match(rejected.stderr, pattern);
  }

  const valid = resolve(
    projectRoot,
    "tests/fixtures/self-host-reject-aggregate-class-alias/valid.zs",
  );
  const validResult = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", valid],
    { encoding: "utf8" },
  );
  assert.equal(validResult.status, 0, validResult.stderr);

  const transparentValid = resolve(
    projectRoot,
    "tests/fixtures/self-host-reject-aggregate-class-alias/opaque-valid.zs",
  );
  const transparentValidResult = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", transparentValid],
    { encoding: "utf8" },
  );
  assert.equal(transparentValidResult.status, 0, transparentValidResult.stderr);

  const branchValid = resolve(
    projectRoot,
    "tests/fixtures/self-host-reject-aggregate-class-alias/branch-valid.zs",
  );
  const branchValidResult = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", branchValid],
    { encoding: "utf8" },
  );
  assert.equal(branchValidResult.status, 0, branchValidResult.stderr);

  const matchValid = resolve(
    projectRoot,
    "tests/fixtures/self-host-reject-aggregate-class-alias/match-valid.zs",
  );
  const matchValidResult = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", matchValid],
    { encoding: "utf8" },
  );
  assert.equal(matchValidResult.status, 0, matchValidResult.stderr);

  const moduleValid = resolve(
    projectRoot,
    "tests/fixtures/self-host-aggregate-class-return/valid.zs",
  );
  const moduleValidResult = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", moduleValid],
    { encoding: "utf8" },
  );
  assert.equal(moduleValidResult.status, 0, moduleValidResult.stderr);

  const moduleMatchValid = resolve(
    projectRoot,
    "tests/fixtures/self-host-aggregate-class-return/match-valid.zs",
  );
  const moduleMatchValidResult = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", moduleMatchValid],
    { encoding: "utf8" },
  );
  assert.equal(moduleMatchValidResult.status, 0, moduleMatchValidResult.stderr);

  const moduleOverlap = resolve(
    projectRoot,
    "tests/fixtures/self-host-aggregate-class-return/overlap.zs",
  );
  const moduleOverlapResult = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", moduleOverlap],
    { encoding: "utf8" },
  );
  assert.equal(moduleOverlapResult.status, 1, moduleOverlapResult.stderr);
  assert.match(
    moduleOverlapResult.stderr,
    /ARC aliases "application" and "context\.application"/,
  );
}, 120_000);

test("keeps native semantic authority composable across a representative Z corpus", () => {
  const entries = [
    "compiler/frontend/parser-library.zs",
    "examples/applications/source-inspector/main.zs",
    "examples/applications/document-workspace/main.zs",
    "examples/language/control-flow/result.zs",
    "examples/language/ownership/arena.zs",
    "examples/language/ownership/owned-closures.zs",
    "examples/language/types/generic-constraints.zs",
    "examples/async/async-ownership.zs",
  ];
  const parityPatterns = [
    [
      /observes (\d+) function, (\d+) method, and (\d+) constructor stage-0 Z resolutions/,
      /uses (\d+) function, (\d+) method, and (\d+) constructor native-authoritative contracts/,
    ],
    [
      /observes (\d+) aggregate, (\d+) field, and (\d+) enum-variant stage-0 Z resolutions/,
      /uses (\d+) aggregate, (\d+) field, and (\d+) enum-variant native-authoritative contracts/,
    ],
    [
      /observes (\d+) explicit type-use stage-0 Z resolutions/,
      /uses (\d+) explicit type-use native-authoritative contracts/,
    ],
    [
      /observes (\d+) inferred local binding stage-0 Z resolutions/,
      /uses (\d+) inferred local binding native-authoritative contracts/,
    ],
    [
      /observes (\d+) expression stage-0 Z resolutions/,
      /uses (\d+) expression native-authoritative contracts/,
    ],
  ] as const;

  for (const entry of entries) {
    const input = resolve(projectRoot, entry);
    const result = spawnSync(process.execPath, [cli, "check", input, "--native-frontend"], {
      encoding: "utf8",
    });
    assert.equal(result.status, 0, `${entry}\n${result.stderr}`);
    assert.match(result.stdout, /exports [1-9]\d* expression type contracts/);
    for (const [observedPattern, authoritativePattern] of parityPatterns) {
      const observed = result.stdout.match(observedPattern)?.slice(1);
      const authoritative = result.stdout.match(authoritativePattern)?.slice(1);
      assert.ok(observed, `${entry} did not report observed semantic counts`);
      assert.deepEqual(authoritative, observed, `${entry} left an observed native semantic result on Stage 0`);
    }
  }
}, 300_000);

test("preserves bounded channel endpoint and ownership effects natively", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-channel-parity.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);
  assert.match(parity.stdout, /exports [1-9]\d* expression type contracts/);

  const observedBindings = parity.stdout.match(
    /observes (\d+) inferred local binding stage-0 Z resolutions/,
  )?.[1];
  const authoritativeBindings = parity.stdout.match(
    /uses (\d+) inferred local binding native-authoritative contracts/,
  )?.[1];
  const observedExpressions = parity.stdout.match(
    /observes (\d+) expression stage-0 Z resolutions/,
  )?.[1];
  const authoritativeExpressions = parity.stdout.match(
    /uses (\d+) expression native-authoritative contracts/,
  )?.[1];
  assert.ok(observedBindings);
  assert.ok(observedExpressions);
  assert.equal(authoritativeBindings, observedBindings);
  assert.equal(authoritativeExpressions, observedExpressions);

  const directory = mkdtempSync("/tmp/z-native-channel-negative-");
  const negative = resolve(directory, "main.zs");
  writeFileSync(negative, [
    'import { Channel } from "std/channel";',
    "struct Message { body: String; }",
    "async function main(): i32 {",
    "  const { sender, receiver } = Channel<Message>.bounded(1);",
    '  const message = Message({ body: "owned" });',
    "  await sender.send(message);",
    "  return 0;",
    "}",
    "",
  ].join("\n"));
  const missingMove = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", negative],
    { encoding: "utf8" },
  );
  assert.equal(missingMove.status, 1);
  assert.match(
    missingMove.stderr,
    /sending an existing message owner requires an explicit move/,
  );
  rmSync(directory, { recursive: true, force: true });
}, 120_000);

test("emits synchronous channel storage and async channel operations", () => {
  const input = resolve(projectRoot, "tests/fixtures/self-host-channel-sync.zs");
  const executed = spawnSync(process.execPath, [cli, "run", input], { encoding: "utf8" });
  assert.equal(executed.status, 0, executed.stderr);

  const directory = mkdtempSync("/tmp/z-native-channel-emission-");
  try {
    const cases = [
      { name: "sync", path: input },
      {
        name: "yielding",
        source: 'import { SyncSender } from "std/channel";\n'
          + 'import { scheduler } from "std/async";\n'
          + "async function listen(ready: SyncSender<i32>): void { await scheduler.yield(); }\n"
          + "function main(): i32 { return 0; }\n",
      },
      {
        name: "aliased",
        source: 'import { SyncSender as ReadySender } from "std/channel";\n'
          + "function listen(ready: ReadySender<i32>): void {}\n"
          + "function main(): i32 { return 0; }\n",
      },
      {
        name: "nested",
        source: 'import { SyncSender } from "std/channel";\n'
          + "struct Ready { sender: Option<SyncSender<i32>>; }\n"
          + "function main(): i32 { return 0; }\n",
      },
      {
        name: "callable-alias",
        source: 'import { SyncSender } from "std/channel";\n'
          + "type Notify = (sender: SyncSender<i32>) => void;\n"
          + "function main(): i32 { return 0; }\n",
      },
    ];
    for (const entry of cases) {
      const source = entry.path ?? resolve(directory, `${entry.name}.zs`);
      if (entry.source) writeFileSync(source, entry.source);
      const checked = spawnSync(process.execPath, [cli, "check", source, "--native-frontend"], {
        encoding: "utf8",
      });
      assert.equal(checked.status, 0, `${entry.name}\n${checked.stderr}`);
      const emitted = spawnSync(process.execPath, [cli, "self-host-emit", source], {
        encoding: "utf8",
      });
      assert.equal(emitted.status, 0, `${entry.name}\n${emitted.stderr}`);
      const executable = resolve(directory, entry.name);
      const compiled = spawnSync("clang", ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread", "-", "-o", executable], {
        encoding: "utf8", input: emitted.stdout, timeout: 30_000,
      });
      assert.equal(compiled.status, 0, `${entry.name}\n${compiled.stderr}`);
      const ran = spawnSync(executable, [], { encoding: "utf8", timeout: 5_000 });
      assert.equal(ran.status, 0, `${entry.name}\n${ran.stderr}`);
    }

    // Its async send and receive lower to channel leaf tasks.
    const asynchronous = spawnSync(process.execPath, [
      cli, "self-host-emit", resolve(projectRoot, "tests/fixtures/self-host-channel-parity.zs"),
    ], { encoding: "utf8", timeout: 60_000 });
    assert.equal(asynchronous.status, 0, asynchronous.stderr);
    const asynchronousExecutable = resolve(directory, "channel-parity");
    const asynchronousCompiled = spawnSync("clang", [
      "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread", "-", "-o", asynchronousExecutable,
    ], { encoding: "utf8", input: asynchronous.stdout, timeout: 30_000 });
    assert.equal(asynchronousCompiled.status, 0, asynchronousCompiled.stderr);
    const asynchronousRan = spawnSync(asynchronousExecutable, [], { encoding: "utf8", timeout: 5_000 });
    assert.equal(asynchronousRan.status, 0, asynchronousRan.stderr);

    // Neither a lookalike generic name nor an unused import reserves storage.
    for (const [name, prefix] of [
      ["Sender", ""],
      ["MySender", 'import { Channel } from "std/channel";\n'],
    ]) {
      const source = resolve(directory, `${name}.zs`);
      writeFileSync(source, prefix
        + `struct ${name}<T> { value: T; }\n`
        + `function main(): i32 { const value = ${name}<i32>({ value: 42 }); return value.value - 42; }\n`);
      const emitted = spawnSync(process.execPath, [cli, "self-host-emit", source], {
        encoding: "utf8",
      });
      assert.equal(emitted.status, 0, emitted.stderr);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 120_000);

test("preserves trait receiver capabilities in the native module graph", () => {
  const input = resolve(projectRoot, "examples/language/basics/classes.zs");
  const result = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  assert.match(
    result.stdout,
    /native frontend hybrid matches 1 modules, 0 local edges, and 6 symbols/,
  );
  assert.match(
    result.stdout,
    /uses 3 inferred local binding native-authoritative contracts/,
  );
});

test("does not consume contextual payload-free generic enum variants", () => {
  const cases = [
    "examples/language/types/option.zs",
    "examples/async/async-owned-enums.zs",
  ];
  for (const fileName of cases) {
    const input = resolve(projectRoot, fileName);
    const result = spawnSync(
      process.execPath,
      [cli, "check", input, "--native-frontend"],
      { encoding: "utf8" },
    );
    assert.equal(result.status, 0, `${fileName}\n${result.stderr}`);
    const observedBindings = result.stdout.match(
      /observes (\d+) inferred local binding stage-0 Z resolutions/,
    )?.[1];
    const authoritativeBindings = result.stdout.match(
      /uses (\d+) inferred local binding native-authoritative contracts/,
    )?.[1];
    assert.ok(observedBindings, fileName);
    assert.equal(authoritativeBindings, observedBindings, fileName);
  }
});

test("parses contextual enum variant names with native frontend parity", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-contextual-enum-variant.zs",
  );
  const result = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
});

test("compares native function values by capability and type, not parameter names", () => {
  const input = resolve(projectRoot, "examples/language/basics/function-values.zs");
  const result = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  const observedExpressions = result.stdout.match(
    /observes (\d+) expression stage-0 Z resolutions/,
  )?.[1];
  const authoritativeExpressions = result.stdout.match(
    /uses (\d+) expression native-authoritative contracts/,
  )?.[1];
  assert.ok(observedExpressions);
  assert.equal(authoritativeExpressions, observedExpressions);
});

test("defers generic thread-any capture proof until concrete specialization", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-generic-thread-any-callable.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /__atomic_add_fetch\(&environment->_z_refcount/);

  const directory = mkdtempSync("/tmp/z-generic-thread-any-callable-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  rmSync(directory, { recursive: true, force: true });
});

test("preserves stored async callable ABI layout in native C emission", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-callable-layout.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /typedef struct Z_AsyncInvocation/);
  assert.match(
    emission.stdout,
    /Z_AsyncInvocation \(\*start\)\(void \*context, Z_AsyncExecutor \*executor, int32_t const \*\)/,
  );
  assert.match(emission.stdout, /Z_.*_start\(Z_.* value, Z_AsyncExecutor \*executor/);
  assert.doesNotMatch(emission.stdout, /int32_t \(\*call\)\(void \*context, int32_t const \*\)/);

  const directory = mkdtempSync("/tmp/z-async-callable-layout-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  rmSync(directory, { recursive: true, force: true });
});

test("executes one completed stored async closure through the native ABI", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-callable.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /frame->task\.completed = true/);
  assert.match(emission.stdout, /\.release_context = z_stage1_callable_/);
  assert.match(emission.stdout, /invocation\.take_result\(invocation\.task, &result\)/);
  assert.match(emission.stdout, /invocation\.destroy\(invocation\.task\)/);
  assert.match(emission.stdout, /invocation\.release_context\(invocation\.callable_context\)/);

  const directory = mkdtempSync("/tmp/z-async-callable-execution-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  rmSync(directory, { recursive: true, force: true });
});

test("transfers an owned result out of a completed stored async closure", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-callable-owned-result.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /bool live_result;/);
  assert.match(emission.stdout, /frame->live_result = false;/);
  assert.match(emission.stdout, /if \(frame->live_result\) Z_String_deinit\(&frame->result\);/);

  const directory = mkdtempSync("/tmp/z-async-callable-owned-result-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  rmSync(directory, { recursive: true, force: true });
});

test("polls and resumes a stored async closure across scheduler.yield", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-callable-yield.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /void \(\*poll\)\(Z_AsyncTask \*task\)/);
  assert.match(emission.stdout, /frame->_z_resume_state = 1;/);
  assert.match(emission.stdout, /z_stage1_async_enqueue\(task->executor, task\)/);
  assert.match(emission.stdout, /Z_AsyncTask \*waiter;/);
  assert.match(emission.stdout, /invocation\.task->waiter = &awaiter\.task;/);
  assert.match(emission.stdout, /z_stage1_async_enqueue\(waiter->executor, waiter\)/);
  assert.match(emission.stdout, /while \(!awaiter\.task\.completed\)/);
  assert.match(emission.stdout, /z_stage1_async_drive_one\(&executor\)/);
  assert.match(emission.stdout, /typedef struct z_stage1_async_parent_main/);
  assert.match(emission.stdout, /frame->child\.task->waiter = task;/);
  assert.match(
    emission.stdout,
    /int32_t main\(void\) \{\n  Z_AsyncExecutor executor = \{\};\n  z_stage1_async_parent_main \*frame/,
  );
  assert.doesNotMatch(
    emission.stdout,
    /int32_t main\(void\) \{[^}]*Z_AsyncAwaiter awaiter/s,
  );

  const directory = mkdtempSync("/tmp/z-async-callable-yield-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  rmSync(directory, { recursive: true, force: true });
});

test("preserves an ordinary local and callable argument across parent suspension", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-callable-parent-local.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /int32_t stored;/);
  assert.match(emission.stdout, /frame->stored = 42;/);
  assert.match(
    emission.stdout,
    /_start\(frame->local, task->executor, baseline_\);/,
  );
  assert.match(
    emission.stdout,
    /const int32_t baseline_ = frame->stored;/,
  );

  const directory = mkdtempSync("/tmp/z-async-callable-parent-local-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  rmSync(directory, { recursive: true, force: true });
});

test("owns, cancels, and destroys a cleanup-bearing parent local across suspension", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-callable-parent-owned-local.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /Z_SuspendedOwner stored;/);
  assert.match(emission.stdout, /bool live_stored;/);
  assert.match(emission.stdout, /bool cancellation_requested;/);
  assert.match(emission.stdout, /bool cancelled;/);
  assert.match(emission.stdout, /frame->live_stored = true;/);
  assert.match(
    emission.stdout,
    /_start\(frame->local, task->executor, &frame->stored\);/,
  );
  assert.match(
    emission.stdout,
    /if \(frame->live_stored\) \{ Z_SuspendedOwner_deinit\(&frame->stored\); frame->live_stored = false; \}/,
  );
  assert.match(
    emission.stdout,
    /z_stage1_async_request_cancel\(frame->child\.task\);/,
  );
  assert.match(
    emission.stdout,
    /if \(task->cancellation_requested\) \{[\s\S]*task->cancelled = true;[\s\S]*task->completed = true;/,
  );

  const directory = mkdtempSync("/tmp/z-async-callable-parent-owned-local-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  assert.equal(execution.stdout, "released 42\n");

  const interrupted = resolve(directory, "interrupted");
  const interruptedSource = `${emission.stdout}
#undef main
int interrupted_main(void) {
  Z_AsyncExecutor executor = {0};
  z_stage1_async_parent_main *frame = z_stage1_async_parent_main_start(&executor);
  z_stage1_async_enqueue(&executor, &frame->task);
  if (!z_stage1_async_run_one(&executor)) abort();
  z_stage1_async_parent_main_destroy(frame);
  if (z_stage1_async_run_one(&executor)) abort();
  return 0;
}
`;
  const interruptedCompilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-Dmain=z_program_main",
      "-Dinterrupted_main=main",
      "-",
      "-o",
      interrupted,
    ],
    { encoding: "utf8", input: interruptedSource },
  );
  assert.equal(interruptedCompilation.status, 0, interruptedCompilation.stderr);
  const interruptedExecution = spawnSync(interrupted, [], {
    encoding: "utf8",
  });
  assert.equal(interruptedExecution.status, 0, interruptedExecution.stderr);
  assert.equal(interruptedExecution.stdout, "released 42\n");

  const cancelled = resolve(directory, "cancelled");
  const cancelledSource = `${emission.stdout}
#undef main
int cancelled_main(void) {
  Z_AsyncExecutor executor = {0};
  z_stage1_async_parent_main *frame = z_stage1_async_parent_main_start(&executor);
  z_stage1_async_enqueue(&executor, &frame->task);
  if (!z_stage1_async_run_one(&executor)) abort();
  z_stage1_async_parent_main_request_cancel(frame);
  while (!frame->task.completed) {
    if (!z_stage1_async_run_one(&executor)) abort();
  }
  if (!frame->task.cancelled) abort();
  z_stage1_async_parent_main_destroy(frame);
  if (z_stage1_async_run_one(&executor)) abort();
  return 0;
}
`;
  const cancelledCompilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-Dmain=z_program_main",
      "-Dcancelled_main=main",
      "-",
      "-o",
      cancelled,
    ],
    { encoding: "utf8", input: cancelledSource },
  );
  assert.equal(cancelledCompilation.status, 0, cancelledCompilation.stderr);
  const cancelledExecution = spawnSync(cancelled, [], { encoding: "utf8" });
  assert.equal(cancelledExecution.status, 0, cancelledExecution.stderr);
  assert.equal(cancelledExecution.stdout, "released 42\n");
  rmSync(directory, { recursive: true, force: true });
});

test("runs and consumes a stored callable task inside native async scope", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-callable-task-cancel.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /typedef struct z_stage1_async_parent_main/);
  assert.match(
    emission.stdout,
    /_start\(frame->local, task->executor, &frame->stored\);/,
  );
  assert.match(
    emission.stdout,
    /z_stage1_async_request_cancel\(frame->child\.task\);/,
  );
  assert.match(
    emission.stdout,
    /if \(task->cancellation_requested\) \{[\s\S]*frame->result =/,
  );
  assert.doesNotMatch(
    emission.stdout,
    /if \(task->cancellation_requested \|\| frame->child\.task->cancelled\)/,
  );

  const directory = mkdtempSync("/tmp/z-async-callable-task-cancel-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  assert.equal(execution.stdout, "released 42\n");
  rmSync(directory, { recursive: true, force: true });
});

test("joins a stored callable task inside native async scope", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-callable-task-join.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /typedef struct z_stage1_async_parent_main/);
  assert.match(
    emission.stdout,
    /_start\(frame->local, task->executor, &frame->stored\);/,
  );
  assert.match(
    emission.stdout,
    /task->cancellation_requested \|\| frame->child\.task->cancelled/,
  );
  assert.doesNotMatch(
    emission.stdout,
    /if \(frame->child\.task == NULL\) abort\(\);\n    z_stage1_async_request_cancel\(frame->child\.task\);/,
  );

  const directory = mkdtempSync("/tmp/z-async-callable-task-join-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  assert.equal(execution.stdout, "released 41\n");
  rmSync(directory, { recursive: true, force: true });
});

hostToolchainTest("transfers owned captures through native TaskScope async frames", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-task-scope-owned-capture.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /struct Z_TaskScope/);
  assert.match(emission.stdout, /bool _z_stage1_live_message;/);
  assert.match(
    emission.stdout,
    /#define _z_stage1_live_message \(frame->environment->_z_stage1_live_message\)/,
  );
  assert.match(
    emission.stdout,
    /#define _z_stage1_live_message \(frame->live_argument0\)/,
  );
  assert.match(
    emission.stdout,
    /\(_z_stage1_live_message = false, message_\)/,
  );
  assert.match(
    emission.stdout,
    /if \(environment->_z_stage1_live_message\) Z_String_deinit\(&environment->message_\)/,
  );

  const directory = mkdtempSync("/tmp/z-task-scope-owned-capture-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-pthread",
      "-",
      "-o",
      executable,
    ],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  assert.equal(execution.stdout, "native owned delivery\n");
  rmSync(directory, { recursive: true, force: true });
}, 60_000);

hostToolchainTest("retains TaskScope fields copied into owned local bindings", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-task-scope-field.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(
    emission.stdout,
    /Z_TaskScope \* updates_ = Z_TaskScope_retain\(runtime_->updates_\);/,
  );

  const directory = mkdtempSync("/tmp/z-task-scope-field-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-pthread",
      "-",
      "-o",
      executable,
    ],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  rmSync(directory, { recursive: true, force: true });
}, 60_000);

test("runs a stored delay-suspending async method through TaskScope", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-task-scope-delay-method.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /uint64_t wake_at_ms;/);
  assert.match(emission.stdout, /z_stage1_async_schedule_delay\(task, 1000\)/);
  assert.match(emission.stdout, /z_stage1_async_wait_for_timer/);
  assert.match(emission.stdout, /request_cancel = .*_cancel/);
  assert.match(
    emission.stdout,
    /Z_DeliveryService_retain\(completionService_\)/,
  );

  const directory = mkdtempSync("/tmp/z-task-scope-delay-method-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-pthread",
      "-",
      "-o",
      executable,
    ],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  assert.equal(
    execution.stdout,
    "completed request 40\ncompleted request 40\nreleased request 41\n",
  );
  rmSync(directory, { recursive: true, force: true });
}, 60_000);

test("propagates cancellation through an executor-placed async method tail", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-method-main-placement.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(
    emission.stdout,
    /frame->child = z_stage1_async_hop_start\(task->executor, .*z_stage1_async_main_executor\(\), Z_PublishService_retain\(self\)\)\);/,
  );
  assert.match(
    emission.stdout,
    /if \(frame->child\.task != NULL\) z_stage1_async_request_cancel\(frame->child\.task\)/,
  );
  assert.match(emission.stdout, /z_stage1_async_schedule_delay\(task, 1000\)/);

  const directory = mkdtempSync("/tmp/z-async-method-main-placement-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-pthread",
      "-",
      "-o",
      executable,
    ],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  assert.equal(execution.stdout, "released delegated publish\n");
  rmSync(directory, { recursive: true, force: true });
}, 60_000);

test("propagates cancellation through an executor-placed async function tail", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-function-main-placement.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(
    emission.stdout,
    /frame->child = Z_.*_start\(.*task->executor/,
  );
  assert.match(
    emission.stdout,
    /z_stage1_async_remove_timer\(task\)/,
  );
  assert.match(emission.stdout, /z_stage1_async_schedule_delay\(task, 1000\)/);

  const directory = mkdtempSync("/tmp/z-async-function-main-placement-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-pthread",
      "-",
      "-o",
      executable,
    ],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  assert.equal(execution.stdout, "released free publish\n");
  rmSync(directory, { recursive: true, force: true });
}, 60_000);

test("releases owned locals of suspending blocks exactly once in native frames", () => {
  // Stage 0 does not run these frames yet ("needs lexical frame cleanup
  // states"), so the expected releases are written out: each local goes at
  // its block's end, on break/continue, on return/throw from the block, and
  // on cancellation while suspended inside it, newest first.
  const input = resolve(projectRoot, "tests/fixtures/native-frame-lexical-locals.zs");
  const emission = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(emission.status, 0, emission.stderr);
  const directory = mkdtempSync("/tmp/z-native-frame-lexical-locals-");
  try {
    const executable = resolve(directory, "program");
    const compilation = spawnSync(
      "clang",
      ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
      { encoding: "utf8", input: emission.stdout },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8" });
    assert.equal(execution.status, 0, execution.stderr);
    assert.equal(
      execution.stdout,
      [
        "released branch",
        "after branch",
        "branch 6",
        "released step 1",
        "released step 2",
        "released step 3",
        "loop 4",
        "released held 1",
        "early return 1",
        "released held 2",
        "early throw 2",
        "kept payload with arm extra",
        "released arm extra",
        "released payload",
        "arm 1",
        "released pending",
        "cancelled sleeper",
        "",
      ].join("\n"),
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("runs a worker frame awaiting a function with a placed call", () => {
  // `dispatch` is an ordinary async function with a placed call and owned
  // locals in a match arm; awaited from a worker frame, its placed call hops
  // to main.
  const input = resolve(projectRoot, "tests/fixtures/native-worker-awaits-placed-function.zs");
  const emission = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
  const directory = mkdtempSync("/tmp/z-native-worker-awaits-placed-function-");
  try {
    const executable = resolve(directory, "program");
    const compilation = spawnSync(
      "clang",
      ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread", "-", "-o", executable],
      { encoding: "utf8", input: emission.stdout },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8" });
    assert.equal(execution.status, 0, execution.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("hops a worker's `await` and `task` of a `@thread(main)` function to main", () => {
  // self-host-emit runs the same post-check step as the driver, which turns
  // these awaited calls into hops.
  const input = resolve(projectRoot, "tests/fixtures/self-host-emit-awaited-hop.zs");
  const emission = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /z_stage1_async_hop_start\(task->executor, /);
  const directory = mkdtempSync("/tmp/z-self-host-emit-awaited-hop-");
  try {
    const executable = resolve(directory, "program");
    const compilation = spawnSync(
      "clang",
      ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread", "-", "-o", executable],
      { encoding: "utf8", input: emission.stdout },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8", timeout: 20_000, killSignal: "SIGKILL" });
    assert.equal(execution.status, 0, execution.stderr);
    assert.equal(execution.stdout, "result 11121314\n");
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("joins and cancels hopped work without racing the executor that reports it", () => {
  // A worker freed a hop whose completion the main executor had reported but
  // the worker had not yet drained (abort at executor teardown), and a hop's
  // cancellation read the posted child's executor field while main wrote it.
  // Both showed up within a few sanitizer runs.
  const directory = mkdtempSync("/tmp/z-native-hop-races-");
  try {
    // The match fixture cancels a hop parked on main; the race fixture's
    // cancel lands while the hop is queued or just starting.
    for (const fixture of [
      "native-main-task-hops.zs",
      "self-host-emit-thread-cancel-main-match.zs",
      "self-host-emit-thread-cancel-main-race.zs",
    ]) {
      const input = resolve(projectRoot, "tests/fixtures", fixture);
      const emission = spawnSync(process.execPath, [cli, "self-host-emit", input], {
        encoding: "utf8", maxBuffer: 64 * 1024 * 1024,
      });
      assert.equal(emission.status, 0, emission.stderr);
      for (const sanitizer of ["address,undefined", ...(process.platform === "darwin" ? ["thread"] : [])]) {
        const executable = resolve(directory, "program");
        const compilation = spawnSync("clang", ["-x", "c", "-std=c11", "-O1", "-pthread",
          `-fsanitize=${sanitizer}`, "-fno-sanitize-recover=all",
          ...(process.platform === "darwin" ? ["-framework", "CoreFoundation"] : []), "-", "-o", executable],
        { encoding: "utf8", input: emission.stdout });
        assert.equal(compilation.status, 0, compilation.stderr);
        for (let run = 0; run < 30; run += 1) {
          const execution = spawnSync(executable, [], { encoding: "utf8", timeout: 20_000, killSignal: "SIGKILL" });
          assert.equal(execution.status, 0, `${fixture} ${sanitizer} run ${run}: ${execution.stderr}`);
        }
      }
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("runs structured placed async function suspension through a hop", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-function-main-placement-structured.zs",
  );
  const stage0 = spawnSync(process.execPath, [cli, "run", input], { encoding: "utf8" });
  assert.equal(stage0.status, 42, stage0.stderr);
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  // `invoke` takes the general frame and awaits its placed call through a hop
  // (directly, since it runs on the main thread).
  assert.match(emission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
  const directory = mkdtempSync("/tmp/z-async-function-main-placement-structured-");
  try {
    const executable = resolve(directory, "program");
    const compilation = spawnSync(
      "clang",
      ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread", "-", "-o", executable],
      { encoding: "utf8", input: emission.stdout },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8" });
    assert.equal(execution.status, 42, execution.stderr);
    assert.equal(execution.stdout, stage0.stdout);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("resumes synchronous work after an executor-placed async function local", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-function-main-placement-local.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /frame->child = Z_.*_start\(.*task->executor/);
  // The placed call is a hop from `invoke`'s general frame.
  assert.match(emission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
  assert.match(emission.stdout, /z_stage1_async_schedule_delay\(task, 1\)/);

  const directory = mkdtempSync("/tmp/z-async-function-main-placement-local-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-pthread",
      "-",
      "-o",
      executable,
    ],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(
    execution.status,
    0,
    `${execution.stderr}\nsignal: ${execution.signal}\nstdout: ${execution.stdout}`,
  );
  assert.equal(
    execution.stdout,
    "completed free local publish\nreleased free local publish\n" +
      "observed free local publish\nreleased result free local publish\n",
  );
  rmSync(directory, { recursive: true, force: true });
}, 60_000);

test("keeps an async local named state distinct from resume storage", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-local-state.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /uint32_t _z_resume_state;/);
  assert.match(emission.stdout, /Z_RunState \* _z_local_state_;/);
  assert.doesNotMatch(emission.stdout, /uint32_t state_?;/);

  const directory = mkdtempSync("/tmp/z-async-local-state-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-pthread",
      "-",
      "-o",
      executable,
    ],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(
    execution.status,
    0,
    `${execution.stderr}\nsignal: ${execution.signal}\nstdout: ${execution.stdout}`,
  );
  rmSync(directory, { recursive: true, force: true });
}, 60_000);

test("propagates an owned error from an executor-placed async function local", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-function-main-placement-local-throws.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(
    emission.stdout,
    /\.tag == Z___z_Result_i32_PublishErrorTag_failure/,
  );
  // The placed call is a hop from the caller's general frame, which cancels
  // the hopped child with itself.
  assert.match(emission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
  assert.match(
    emission.stdout,
    /if \(frame->child\.task != NULL\) z_stage1_async_request_cancel\(frame->child\.task\)/,
  );

  const directory = mkdtempSync("/tmp/z-async-function-main-placement-local-throws-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-pthread",
      "-",
      "-o",
      executable,
    ],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(
    execution.status,
    0,
    `${execution.stderr}\nsignal: ${execution.signal}\nstdout: ${execution.stdout}`,
  );
  assert.equal(
    execution.stdout,
    "released request typed publish\nreleased error typed publish\n",
  );
  rmSync(directory, { recursive: true, force: true });
}, 60_000);

test("lowers Result aliases, explicit Option fields, and a throwing async main", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-result-alias-main-throws.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(
    emission.stdout,
    /switch \(_z_stage1_match_\d+\.tag\)/,
  );
  assert.match(
    emission.stdout,
    /\.body_ = \(Z___z_Option_String\)\{\.tag = Z___z_Option_StringTag_some/,
  );
  assert.match(
    emission.stdout,
    /static __attribute__\(\(unused\)\) Z___z_Result_i32_WorkError z_stage1_main_result\(void\)/,
  );
  assert.match(emission.stdout, /int main\(void\)/);

  const directory = mkdtempSync("/tmp/z-async-result-alias-main-throws-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-pthread",
      "-",
      "-o",
      executable,
    ],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(
    execution.status,
    0,
    `${execution.stderr}\nsignal: ${execution.signal}\nstdout: ${execution.stdout}`,
  );
  rmSync(directory, { recursive: true, force: true });
}, 60_000);

test("materializes a synchronous main-isolated error through taskification", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-sync-main-error-taskification.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  // `dispatch` is a general frame: the materialized Result lives in it, and
  // the placed call is a hop.
  assert.match(
    emission.stdout,
    /Z___z_Result_i32_OperationError _z_binding_called_;/,
  );
  assert.match(emission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
  assert.match(
    emission.stdout,
    /\bid_ = _z_stage1_try_\d+\.payload\.success/,
  );

  const directory = mkdtempSync("/tmp/z-sync-main-error-taskification-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-pthread",
      "-",
      "-o",
      executable,
    ],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(
    execution.status,
    0,
    `${execution.stderr}\nsignal: ${execution.signal}\nstdout: ${execution.stdout}`,
  );
  rmSync(directory, { recursive: true, force: true });
}, 60_000);

test("preserves thread-any callable contracts and emits atomic closure environments", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-thread-any-callable.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);
  assert.match(parity.stdout, /native frontend hybrid/);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(
    emission.stdout,
    /__atomic_add_fetch\(&environment->_z_refcount, 1, __ATOMIC_RELAXED\)/,
  );
  assert.match(
    emission.stdout,
    /__atomic_sub_fetch\(&environment->_z_refcount, 1, __ATOMIC_ACQ_REL\)/,
  );
  assert.match(emission.stdout, /_retain\(captured_\)/);

  const directory = mkdtempSync("/tmp/z-thread-any-callable-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);

  // The attribute names no import: a file without std/thread resolves.
  const unimported = resolve(directory, "attribute-without-thread-import.zs");
  writeFileSync(unimported, "type Handler = @thread(any) () => i32;\n");
  const unimportedResolution = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", unimported],
    { encoding: "utf8" },
  );
  assert.equal(unimportedResolution.status, 0, unimportedResolution.stderr);

  const invalidCases = [
    {
      name: "weaker-local-function",
      source:
        "import { thread } from \"std/thread\";\n"
        + "type Handler = @thread(any) () => i32;\n"
        + "function local(): i32 { return 42; }\n"
        + "function main(): i32 { const handler: Handler = local; return handler(); }\n",
      expected: /expected.*thread\.any|expected.*Handler|function.*thread/i,
    },
    {
      name: "mutable-capture",
      source:
        "import { Map } from \"std/collections\";\n"
        + "import { thread } from \"std/thread\";\n"
        + "type Handler = @thread(any) () => i32;\n"
        + "function main(): i32 {\n"
        + "  let values = Map<String, i32>();\n"
        + "  const handler: Handler = move () => i32(values.length);\n"
        + "  return handler();\n"
        + "}\n",
      expected: /capture "values".*not shareable across arbitrary threads/,
    },
  ] as const;
  for (const invalidCase of invalidCases) {
    const invalidInput = resolve(directory, `${invalidCase.name}.zs`);
    writeFileSync(invalidInput, invalidCase.source);
    const invalid = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", invalidInput],
      { encoding: "utf8" },
    );
    assert.equal(invalid.status, 1, invalidCase.name);
    assert.match(invalid.stderr, invalidCase.expected, invalidCase.name);
  }
  rmSync(directory, { recursive: true, force: true });
});

test("preserves thread.main callable placement through native resolution and emission", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-thread-main-callable.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);
  assert.match(parity.stdout, /native frontend hybrid/);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  // A `@thread(main)` closure may cross into a worker, so its environment is
  // counted atomically, as every class reference already is.
  assert.match(emission.stdout, /__atomic_add_fetch\(&environment->_z_refcount, 1, __ATOMIC_RELAXED\)/);
  assert.match(emission.stdout, /__atomic_sub_fetch\(&environment->_z_refcount, 1, __ATOMIC_ACQ_REL\)/);
  assert.match(
    emission.stdout,
    /Z_Controller \* const stored_ = Z_Controller_retain\(\(\(\(Z___z_Array_Controller_ConstData\)\(controllers_\)\.data\)\[z_stage1_bounds_index\(0, \(controllers_\)\.length\)\]\)\);/,
  );
  assert.match(emission.stdout, /Z_Controller_release\(items\[self->length\]\)/);

  const directory = mkdtempSync("/tmp/z-thread-main-callable-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);

  const invalidCases = [
    {
      name: "construct-off-main",
      source:
        "import { thread } from \"std/thread\";\n"
        + "type Handler = @thread(main) () => i32;\n"
        + "function build(): Handler { const value: Handler = move () => 42; return value; }\n"
        + "@thread(main)\nfunction main(): i32 { return 0; }\n",
      expected: /function value construction.*requires thread\.main/,
    },
    {
      name: "reference-off-main",
      source:
        "import { thread } from \"std/thread\";\n"
        + "type Handler = @thread(main) () => i32;\n"
        + "@thread(main)\nfunction selected(): i32 { return 42; }\n"
        + "function build(): Handler { return selected; }\n"
        + "@thread(main)\nfunction main(): i32 { return 0; }\n",
      expected: /function value "selected".*requires thread\.main/,
    },
    {
      name: "invoke-off-main",
      source:
        "import { thread } from \"std/thread\";\n"
        + "type Handler = @thread(main) () => i32;\n"
        + "function invoke(in handler: Handler): i32 { return handler(); }\n"
        + "@thread(main)\nfunction main(): i32 { return 0; }\n",
      expected: /function "handler".*requires thread\.main/,
    },
  ] as const;
  for (const invalidCase of invalidCases) {
    const invalidInput = resolve(directory, `${invalidCase.name}.zs`);
    writeFileSync(invalidInput, invalidCase.source);
    const invalid = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", invalidInput],
      { encoding: "utf8" },
    );
    assert.equal(invalid.status, 1, invalidCase.name);
    assert.match(invalid.stderr, invalidCase.expected, `${invalidCase.name}\n${invalid.stderr}`);
  }
  rmSync(directory, { recursive: true, force: true });
});

test("preserves thread.main through re-exported callable aliases", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-imported-thread-main-alias/main.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);
  assert.match(parity.stdout, /native frontend hybrid/);

  const resolution = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", input],
    { encoding: "utf8" },
  );
  assert.equal(resolution.status, 0, resolution.stderr);
});

test("rebases nominal identities inside imported callable and value aliases", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-imported-function-value/main.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);
  assert.match(parity.stdout, /native frontend hybrid/);

  const resolution = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", input],
    { encoding: "utf8" },
  );
  assert.equal(resolution.status, 0, resolution.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /retainBorrowedHandler/);
});

test("preserves throwing closure and transparent callable-alias effects natively", () => {
  const cases = [
    "examples/language/basics/throwing-function-values.zs",
    "examples/async/thread-errors.zs",
    "examples/async/thread-native-errors.zs",
  ];
  for (const fileName of cases) {
    const input = resolve(projectRoot, fileName);
    const result = spawnSync(
      process.execPath,
      [cli, "check", input, "--native-frontend"],
      { encoding: "utf8" },
    );
    assert.equal(result.status, 0, `${fileName}\n${result.stderr}`);
    const observedBindings = result.stdout.match(
      /observes (\d+) inferred local binding stage-0 Z resolutions/,
    )?.[1];
    const authoritativeBindings = result.stdout.match(
      /uses (\d+) inferred local binding native-authoritative contracts/,
    )?.[1];
    const observedExpressions = result.stdout.match(
      /observes (\d+) expression stage-0 Z resolutions/,
    )?.[1];
    const authoritativeExpressions = result.stdout.match(
      /uses (\d+) expression native-authoritative contracts/,
    )?.[1];
    assert.ok(observedBindings, fileName);
    assert.ok(observedExpressions, fileName);
    assert.equal(authoritativeBindings, observedBindings, fileName);
    assert.equal(authoritativeExpressions, observedExpressions, fileName);
  }
});

test("resolves aggregate members through exported transparent aliases natively", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-transparent-aggregate-alias/main.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /\.value = \{ \.i32_value = .*\.code/);
  assert.match(emission.stdout, /\.value = \{ \.string_value = .*\.message/);
});

test("preserves callable identities nested in Map values", () => {
  const input = resolve(
    projectRoot,
    "examples/applications/message-router/main.zs",
  );
  const result = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  const observedBindings = result.stdout.match(
    /observes (\d+) inferred local binding stage-0 Z resolutions/,
  )?.[1];
  const authoritativeBindings = result.stdout.match(
    /uses (\d+) inferred local binding native-authoritative contracts/,
  )?.[1];
  const observedExpressions = result.stdout.match(
    /observes (\d+) expression stage-0 Z resolutions/,
  )?.[1];
  const authoritativeExpressions = result.stdout.match(
    /uses (\d+) expression native-authoritative contracts/,
  )?.[1];
  assert.ok(observedBindings);
  assert.ok(observedExpressions);
  assert.equal(authoritativeBindings, observedBindings);
  assert.equal(authoritativeExpressions, observedExpressions);
});

test("invokes an imported callable alias retrieved from a Map", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-imported-callable-map/main.zs",
  );
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /_call\(selected_,/);

  const directory = mkdtempSync("/tmp/z-imported-callable-map-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  rmSync(directory, { recursive: true, force: true });
});

test("preserves weak-reference construction and upgrade effects natively", () => {
  const input = resolve(
    projectRoot,
    "examples/language/ownership/weak-references.zs",
  );
  const result = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  const observedBindings = result.stdout.match(
    /observes (\d+) inferred local binding stage-0 Z resolutions/,
  )?.[1];
  const authoritativeBindings = result.stdout.match(
    /uses (\d+) inferred local binding native-authoritative contracts/,
  )?.[1];
  const observedExpressions = result.stdout.match(
    /observes (\d+) expression stage-0 Z resolutions/,
  )?.[1];
  const authoritativeExpressions = result.stdout.match(
    /uses (\d+) expression native-authoritative contracts/,
  )?.[1];
  assert.equal(observedBindings, "11");
  assert.equal(authoritativeBindings, observedBindings);
  assert.equal(observedExpressions, "85");
  assert.equal(authoritativeExpressions, observedExpressions);
});

test("preserves recursive ownership through unimported aggregate field types", () => {
  const input = resolve(
    projectRoot,
    "examples/applications/project-index/main.zs",
  );
  const result = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  const observedBindings = result.stdout.match(
    /observes (\d+) inferred local binding stage-0 Z resolutions/,
  )?.[1];
  const authoritativeBindings = result.stdout.match(
    /uses (\d+) inferred local binding native-authoritative contracts/,
  )?.[1];
  const observedExpressions = result.stdout.match(
    /observes (\d+) expression stage-0 Z resolutions/,
  )?.[1];
  const authoritativeExpressions = result.stdout.match(
    /uses (\d+) expression native-authoritative contracts/,
  )?.[1];
  assert.ok(observedBindings);
  assert.equal(authoritativeBindings, observedBindings);
  assert.ok(observedExpressions);
  assert.equal(authoritativeExpressions, observedExpressions);
});

test("defers dependent generic comparisons to concrete specialization", () => {
  const input = resolve(projectRoot, "examples/language/types/generics.zs");
  const result = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /exports 5 resolved call contracts/);
  const observedBindings = result.stdout.match(
    /observes (\d+) inferred local binding stage-0 Z resolutions/,
  )?.[1];
  const authoritativeBindings = result.stdout.match(
    /uses (\d+) inferred local binding native-authoritative contracts/,
  )?.[1];
  const observedExpressions = result.stdout.match(
    /observes (\d+) expression stage-0 Z resolutions/,
  )?.[1];
  const authoritativeExpressions = result.stdout.match(
    /uses (\d+) expression native-authoritative contracts/,
  )?.[1];
  assert.equal(observedBindings, "4");
  assert.equal(authoritativeBindings, observedBindings);
  assert.equal(observedExpressions, "19");
  assert.equal(authoritativeExpressions, observedExpressions);
});

test("defers unavailable foreign ABI semantics without inventing native diagnostics", () => {
  const cases = [
    "examples/interop/c/apple-groundwork.zs",
    "examples/interop/c/foreign-types.zs",
    "examples/interop/c/selective-declarations.zs",
    "examples/interop/objc/desktop-ownership/main.zs",
    "examples/interop/objc/protocol-adapter.zs",
    "examples/interop/objc/target-action.zs",
    "tests/fixtures/self-host-foreign-nullable-widening.zs",
  ];
  for (const fileName of cases) {
    const input = resolve(projectRoot, fileName);
    const result = spawnSync(
      process.execPath,
      [cli, "check", input, "--native-frontend"],
      { encoding: "utf8" },
    );
    assert.equal(result.status, 0, `${fileName}\n${result.stderr}`);
    const observedBindings = result.stdout.match(
      /observes (\d+) inferred local binding stage-0 Z resolutions/,
    )?.[1];
    const authoritativeBindings = result.stdout.match(
      /uses (\d+) inferred local binding native-authoritative contracts/,
    )?.[1];
    const observedExpressions = result.stdout.match(
      /observes (\d+) expression stage-0 Z resolutions/,
    )?.[1];
    const authoritativeExpressions = result.stdout.match(
      /uses (\d+) expression native-authoritative contracts/,
    )?.[1];
    assert.ok(observedBindings, fileName);
    assert.ok(observedExpressions, fileName);
    assert.equal(authoritativeBindings, observedBindings, fileName);
    assert.equal(authoritativeExpressions, observedExpressions, fileName);
  }
}, 60_000);

test("defers move ownership for unresolved foreign types to stage-0 metadata", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-unresolved-foreign-move.zs",
  );
  const result = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", input],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
});

test("classifies unresolved foreign integer conversion evidence before native lowering", () => {
  const input = resolve(
    projectRoot,
    "examples/interop/c/foreign-enum-conversion.zs",
  );
  const stage0 = spawnSync(process.execPath, [cli, "check", input], {
    encoding: "utf8",
  });
  assert.equal(stage0.status, 0, stage0.stderr);

  const native = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8",
  });
  assert.equal(native.status, 1, native.stdout);
  assert.ok(
    native.stderr.includes(
      `${input}:4:25: error[Z1000]: the native compiler cannot yet prove this numeric conversion operand's type`,
    ),
    native.stderr,
  );
  assert.match(
    native.stderr,
    /\^\^\^\^\^\^\^\^\^\^\^\^\^\^\^\^\^ the native compiler cannot yet prove this numeric conversion operand's type/,
  );
});

test("preserves nominal identities inside linked generic monomorphs", () => {
  const directory = mkdtempSync("/tmp/z-native-generic-identities-");
  const syntaxModule = resolve(directory, "syntax.zs");
  const semanticModule = resolve(directory, "semantic.zs");
  const modelModule = resolve(directory, "model.zs");
  const main = resolve(directory, "main.zs");
  writeFileSync(
    syntaxModule,
    "export struct Node { width: i32; }\n",
  );
  writeFileSync(
    semanticModule,
    "export struct Node { code: i32; }\n",
  );
  writeFileSync(
    modelModule,
    "export struct Slot<T> { value: T; }\n"
      + "export struct Envelope<T> { value: T; }\n",
  );
  writeFileSync(
    main,
    "import { Node as SyntaxNode } from \"./syntax.zs\";\n"
      + "import { Node as SemanticNode } from \"./semantic.zs\";\n"
      + "import { Envelope, Slot } from \"./model.zs\";\n"
      + "function main(): i32 {\n"
      + "  const syntaxNode = SyntaxNode({ width: 20 });\n"
      + "  const semanticNode = SemanticNode({ code: 22 });\n"
      + "  const syntaxSlot = Slot<SyntaxNode>({ value: syntaxNode });\n"
      + "  const semanticSlot = Slot<SemanticNode>({ value: semanticNode });\n"
      + "  const syntaxEnvelope = Envelope<Slot<SyntaxNode>>({ value: syntaxSlot });\n"
      + "  const semanticEnvelope = Envelope<Slot<SemanticNode>>({ value: semanticSlot });\n"
      + "  return syntaxEnvelope.value.value.width + semanticEnvelope.value.value.code;\n"
      + "}\n",
  );

  const result = spawnSync(
    process.execPath,
    [cli, "check", main, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  const exportedBindings = result.stdout.match(
    /exports (\d+) inferred local binding contracts/,
  )?.[1];
  const observedBindings = result.stdout.match(
    /observes (\d+) inferred local binding stage-0 Z resolutions/,
  )?.[1];
  const authoritativeBindings = result.stdout.match(
    /uses (\d+) inferred local binding native-authoritative contracts/,
  )?.[1];
  const observedExpressions = result.stdout.match(
    /observes (\d+) expression stage-0 Z resolutions/,
  )?.[1];
  const authoritativeExpressions = result.stdout.match(
    /uses (\d+) expression native-authoritative contracts/,
  )?.[1];
  assert.equal(exportedBindings, "6");
  assert.ok(observedBindings);
  assert.ok(observedExpressions);
  assert.equal(observedBindings, exportedBindings);
  assert.equal(authoritativeBindings, observedBindings);
  assert.equal(authoritativeExpressions, observedExpressions);
});

test("preserves direct and intrinsic async effects in native semantic evidence", () => {
  const cases = [
    ["examples/language/control-flow/async-generators.zs", "13", "7"],
    ["examples/async/async-errors.zs", "2", "2"],
  ] as const;
  for (const [
    fileName,
    expectedExportedBindings,
    expectedObservedBindings,
  ] of cases) {
    const input = resolve(projectRoot, fileName);
    const result = spawnSync(
      process.execPath,
      [cli, "check", input, "--native-frontend"],
      { encoding: "utf8" },
    );
    assert.equal(result.status, 0, `${fileName}\n${result.stderr}`);
    const exportedBindings = result.stdout.match(
      /exports (\d+) inferred local binding contracts/,
    )?.[1];
    const observedBindings = result.stdout.match(
      /observes (\d+) inferred local binding stage-0 Z resolutions/,
    )?.[1];
    const authoritativeBindings = result.stdout.match(
      /uses (\d+) inferred local binding native-authoritative contracts/,
    )?.[1];
    const observedExpressions = result.stdout.match(
      /observes (\d+) expression stage-0 Z resolutions/,
    )?.[1];
    const authoritativeExpressions = result.stdout.match(
      /uses (\d+) expression native-authoritative contracts/,
    )?.[1];
    assert.equal(exportedBindings, expectedExportedBindings, fileName);
    assert.equal(observedBindings, expectedObservedBindings, fileName);
    assert.equal(authoritativeBindings, observedBindings, fileName);
    assert.ok(observedExpressions, fileName);
    assert.equal(authoritativeExpressions, observedExpressions, fileName);
  }
});

test("preserves structured task creation and joins in native semantic evidence", () => {
  const input = resolve(projectRoot, "examples/async/async-tasks.zs");
  const result = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  const exportedBindings = result.stdout.match(
    /exports (\d+) inferred local binding contracts/,
  )?.[1];
  const observedBindings = result.stdout.match(
    /observes (\d+) inferred local binding stage-0 Z resolutions/,
  )?.[1];
  const authoritativeBindings = result.stdout.match(
    /uses (\d+) inferred local binding native-authoritative contracts/,
  )?.[1];
  const observedExpressions = result.stdout.match(
    /observes (\d+) expression stage-0 Z resolutions/,
  )?.[1];
  const authoritativeExpressions = result.stdout.match(
    /uses (\d+) expression native-authoritative contracts/,
  )?.[1];
  assert.equal(exportedBindings, "12");
  assert.equal(observedBindings, exportedBindings);
  assert.equal(authoritativeBindings, observedBindings);
  assert.ok(observedExpressions);
  assert.equal(authoritativeExpressions, observedExpressions);
});

test("preserves executor placement and capture effects in native semantic evidence", () => {
  const input = resolve(projectRoot, "examples/async/executor-placement.zs");
  const result = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  const exportedBindings = result.stdout.match(
    /exports (\d+) inferred local binding contracts/,
  )?.[1];
  const observedBindings = result.stdout.match(
    /observes (\d+) inferred local binding stage-0 Z resolutions/,
  )?.[1];
  const authoritativeBindings = result.stdout.match(
    /uses (\d+) inferred local binding native-authoritative contracts/,
  )?.[1];
  const observedExpressions = result.stdout.match(
    /observes (\d+) expression stage-0 Z resolutions/,
  )?.[1];
  const authoritativeExpressions = result.stdout.match(
    /uses (\d+) expression native-authoritative contracts/,
  )?.[1];
  assert.equal(exportedBindings, "6");
  assert.equal(observedBindings, exportedBindings);
  assert.equal(authoritativeBindings, observedBindings);
  assert.ok(observedExpressions);
  assert.equal(authoritativeExpressions, observedExpressions);
});

hostToolchainTest("keeps top-level test declarations in native frontend parity", () => {
  const directory = mkdtempSync("/tmp/z-native-test-syntax-");
  const input = resolve(directory, "calculator.test.zs");
  writeFileSync(input, `
    function add(left: i32, right: i32): i32 {
      return left + right;
    }

    test "add combines values" {
      const answer = add(20, 22);
    }
  `);
  const result = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /native frontend hybrid matches/);
  assert.match(result.stdout, /uses 1 function/);
}, 60_000);

hostToolchainTest("preserves first-tier struct spread capability evidence natively", () => {
  const directory = mkdtempSync("/tmp/z-native-struct-spread-");
  const valid = resolve(directory, "valid.zs");
  writeFileSync(valid, `
    struct Label {
      value: String;
      subtitle?: String;
    }

    struct Pair<T> {
      first: T;
      second: T;
    }

    function main(): i32 {
      const baseline = Pair<i32>({ first: 20, second: 22 });
      const plain = Pair<i32>({ ...baseline, first: 21 });
      const copied = Pair<i32>({ copy ...baseline, second: 23 });
      const label = Label({ value: "ready" });
      const moved = Label({ move ...label });
      return plain.first + copied.second + i32(moved.value.byteLength) - 49;
    }
  `);

  const parsed = spawnSync(
    process.execPath,
    [cli, "self-host-parse", valid],
    { encoding: "utf8" },
  );
  assert.equal(parsed.status, 0, parsed.stderr);
  assert.match(parsed.stdout, /stage-1 parser matches/);

  const resolved = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", valid],
    { encoding: "utf8" },
  );
  assert.equal(resolved.status, 0, resolved.stderr);
  assert.match(resolved.stdout, /stage-1 resolver exports \d+ expression type contracts/);
  const executableSource = resolve(directory, "executable.zs");
  writeFileSync(executableSource, `
    struct Label {
      value: String;
      subtitle?: String;
    }

    struct Pair {
      first: i32;
      second: i32;
    }

    function main(): i32 {
      const baseline = Pair({ first: 20, second: 22 });
      const plain = Pair({ ...baseline, first: 21 });
      const copied = Pair({ copy ...baseline, second: 23 });
      const copySource = Label({ value: "ready", subtitle: "owned" });
      const copiedLabel = Label({ copy ...copySource });
      const label = Label({ value: "ready" });
      const moved = Label({ move ...label });
      const copiedSubtitleLength = match (in copiedLabel.subtitle) {
        some(subtitle) => i32(subtitle.byteLength);
        none => 0;
      };
      return plain.first
        + copied.second
        + i32(copiedLabel.value.byteLength)
        + copiedSubtitleLength
        + i32(moved.value.byteLength)
        - 59;
    }
  `);
  const emitted = spawnSync(
    process.execPath,
    [cli, "self-host-emit", executableSource],
    { encoding: "utf8" },
  );
  assert.equal(emitted.status, 0, emitted.stderr);
  assert.match(emitted.stdout, /\.first_ = 21, \.second_ = baseline_\.second_/);
  assert.match(emitted.stdout, /\.first_ = baseline_\.first_, \.second_ = 23/);
  assert.match(emitted.stdout, /\.value_ = z_string_copy\(copySource_\.value_\)/);
  assert.match(
    emitted.stdout,
    /\.subtitle_ = z_stage1_copy___z_Option_String\(copySource_\.subtitle_\)/,
  );
  assert.match(emitted.stdout, /\.value_ = label_\.value_/);
  const executable = resolve(directory, "valid");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emitted.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);

  const useAfterMove = resolve(directory, "use-after-move.zs");
  writeFileSync(useAfterMove, `
    struct Label {
      value: String;
    }

    function main(): i32 {
      const source = Label({ value: "ready" });
      const moved = Label({ move ...source });
      const retained = i32(moved.value.byteLength);
      return retained + i32(source.value.byteLength);
    }
  `);
  const moved = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", useAfterMove],
    { encoding: "utf8" },
  );
  assert.equal(moved.status, 1, moved.stdout);
  assert.match(moved.stderr, /use of moved value "source"/);

  const specialization = resolve(directory, "specialization.zs");
  writeFileSync(specialization, `
    struct Pair<T> {
      first: T;
      second: T;
    }

    function main(): i32 {
      const source = Pair<i32>({ first: 20, second: 22 });
      const invalid = Pair<i64>({ ...source });
      return i32(invalid.first);
    }
  `);
  const specialized = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", specialization],
    { encoding: "utf8" },
  );
  assert.equal(specialized.status, 1, specialized.stdout);
  assert.match(
    specialized.stderr,
    /requires the same nominal specialization, found Pair<i32>/,
  );

  const cleanupBoundary = resolve(directory, "cleanup-boundary.zs");
  writeFileSync(cleanupBoundary, `
    import console from "std/console";

    struct Resource {
      id: i32;

      deinit {
        console.log(\`released \${this.id}\`);
      }
    }

    struct Bundle {
      retained: Resource;
      replaced: Resource;
    }

    function main(): i32 {
      const source = Bundle({
        retained: Resource({ id: 1 }),
        replaced: Resource({ id: 2 }),
      });
      const spread = Bundle({
        move ...source,
        replaced: Resource({ id: 3 }),
      });
      console.log(\`\${spread.retained.id}\`);
      const allSource = Bundle({
        retained: Resource({ id: 4 }),
        replaced: Resource({ id: 5 }),
      });
      const replacedAll = Bundle({
        move ...allSource,
        retained: Resource({ id: 6 }),
        replaced: Resource({ id: 7 }),
      });
      console.log(\`\${replacedAll.retained.id}\`);
      return spread.replaced.id + replacedAll.replaced.id - 10;
    }
  `);
  const cleanupStage0 = spawnSync(
    process.execPath,
    [cli, "run", cleanupBoundary],
    { encoding: "utf8" },
  );
  assert.equal(cleanupStage0.status, 0, cleanupStage0.stderr);
  assert.equal(
    cleanupStage0.stdout,
    "released 2\n1\nreleased 5\nreleased 4\n6\nreleased 7\nreleased 6\nreleased 3\nreleased 1\n",
  );
  const cleanupEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", cleanupBoundary],
    { encoding: "utf8" },
  );
  assert.equal(cleanupEmission.status, 0, cleanupEmission.stderr);
  assert.match(
    cleanupEmission.stdout,
    /Z_Resource_deinit\(&\(source_\.replaced_\)\)/,
  );
  const cleanupExecutable = resolve(directory, "cleanup-boundary");
  const cleanupCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", cleanupExecutable],
    { encoding: "utf8", input: cleanupEmission.stdout },
  );
  assert.equal(cleanupCompilation.status, 0, cleanupCompilation.stderr);
  const cleanupExecution = spawnSync(cleanupExecutable, [], { encoding: "utf8" });
  assert.equal(cleanupExecution.status, 0, cleanupExecution.stderr);
  assert.equal(cleanupExecution.stdout, cleanupStage0.stdout);
}, 90_000);

test("requests cancellation through a borrowed stored TaskControl", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-borrowed-task-control-cancel.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(
    emission.stdout,
    /z_stage1_task_control_request_cancel\(\(Z_TaskControl \*\)/,
  );
  assert.match(emission.stdout, /Z_TaskControl \* const \*control/);
});

hostToolchainTest("compares borrowed String elements through native lowering", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-view-string-equality.zs",
  );
  const stage0 = spawnSync(process.execPath, [cli, "run", input], {
    encoding: "utf8",
  });
  assert.equal(stage0.status, 0, stage0.stderr);

  const emission = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8",
  });
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /z_string_equal\(/);

  const directory = mkdtempSync("/tmp/z-view-string-equality-");
  const executable = resolve(directory, "view-string-equality");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
});

hostToolchainTest("owns template temporaries inside expression-bodied closures", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-expression-closure-template.zs",
  );
  const emission = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8",
  });
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(
    emission.stdout,
    /z_stage1_callable_main_\d+_call[\s\S]*Z_String _z_stage1_borrow_/,
  );

  const directory = mkdtempSync("/tmp/z-expression-closure-template-");
  const executable = resolve(directory, "expression-closure-template");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  assert.equal(execution.stdout, "worker message: ready\n");
});

hostToolchainTest("infers readonly collection lengths in templates and borrowed callbacks", () => {
  const input = resolve(projectRoot, "tests/fixtures/self-host-emit-readonly-collection-length.zs");
  const expected = "callback 2/1/2\nviews 2/1/2\ncopy 2; original 2\ndetached kept\ncustom ordinary field\n";
  const stage0 = spawnSync(process.execPath, [cli, "run", input], {
    encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL",
  });
  assert.equal(stage0.status, 0, stage0.stderr);
  assert.equal(stage0.stdout, expected);
  const emission = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(emission.status, 0, emission.stderr || String(emission.error));
  const directory = mkdtempSync("/tmp/z-readonly-length-");
  try {
    const executable = resolve(directory, "readonly-length");
    const compilation = spawnSync("clang", [
      "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror",
      "-fsanitize=undefined", "-fno-sanitize-recover=all", "-", "-o", executable,
    ], { encoding: "utf8", input: emission.stdout, timeout: 30_000, killSignal: "SIGKILL" });
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], {
      encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL",
    });
    assert.equal(execution.status, 0, execution.stderr);
    assert.equal(execution.stdout, expected);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});
