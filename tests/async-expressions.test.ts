import {
  ApiNoteConflictError,
  DiagnosticError,
  NativeFrontendDiagnosticError,
  analyzeSource,
  assert,
  basename,
  buildStage0ModuleGraph,
  check,
  cli,
  compileToC,
  compileToNative,
  completions,
  decodeSemanticTokens,
  decodeStage1DeclarationStream,
  decodeStage1ModuleGraphStream,
  decodeStage1ProgramBatchStream,
  decodeStage1ProgramStream,
  decodeStage1TokenStream,
  definition,
  delimiter,
  diagnostics,
  encodeForeignFunctionDeclarationStream,
  encodeStage1ModuleBatch,
  existsSync,
  formatDiagnostic,
  hostToolchainTest,
  hover,
  isProcessOutputOverflowError,
  mergeApiNotes,
  mkdirSync,
  mkdtempSync,
  normalizeForeignContracts,
  positionForOffset,
  projectRoot,
  readFileSync,
  readdirSync,
  realpathSync,
  resolve,
  resolveForeignFunctionDeclarationStreams,
  rmSync,
  runWithBufferedStdoutOrSpill,
  semanticTokens,
  semanticTokenTypes,
  spawn,
  spawnSync,
  statSync,
  test,
  utimesSync,
  writeFileSync,
} from "./support/bootstrap.ts";
import { attributeMisuse } from "./support/attribute-misuse.ts";

test("executes checked floating-point arithmetic in async frames", () => {
  const directory = mkdtempSync("/tmp/z-async-float-");
  try {
    const file = resolve(directory, "main.zs");
    writeFileSync(file, `
      function time(): f64 { return 1.25; }
      async function main(): i32 {
        const began = time();
        const elapsed = (time() + 0.5 - began) * 1000 / 2;
        const small: f32 = 1.5;
        const scaled = (small + 0.5) * 4 / 2 - 1;
        if (elapsed != 250 || scaled != 3) return 1;
        return 0;
      }
    `);
    const result = spawnSync(process.execPath, [cli, "run", file], {
      encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL",
    });
    assert.equal(result.status, 0, result.stderr);
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 60_000);
import type {
  ForeignFunctionDeclaration,
  ForeignModuleDeclarations,
  ImportDeclaration,
} from "./support/bootstrap.ts";

test("type-checks main-thread executor placement and exposes thread.main to editors", () => {
  const example = resolve(projectRoot, "examples/async/executor-placement.zs");
  const source = readFileSync(example, "utf8");
  check(source, example);
  assert.deepEqual(diagnostics(source, example), []);

  const placedTask = source.indexOf("placedTask =") + 1;
  assert.match(hover(source, example, placedTask)?.contents.value ?? "", /placedTask: Task<i32>/);
  const directCall = source.indexOf("loadStatus(21)") + 1;
  assert.match(hover(source, example, directCall)?.contents.value ?? "", /async function loadStatus\(value: i32\): i32/);

  // `thread.main` names the main executor where work is scheduled.
  const scheduled = [
    'import { TaskScope } from "std/async";',
    'import { thread } from "std/thread";',
    "",
    "async function main(): i32 {",
    "  const tasks = new TaskScope();",
    "  const control = tasks.schedule(thread.main, (): void => {});",
    "  await tasks.close();",
    "  return 0;",
    "}",
    "",
  ].join("\n");
  const scheduledFile = resolve(projectRoot, "examples/async/thread-main-target.zs");
  assert.deepEqual(diagnostics(scheduled, scheduledFile), []);
  const mainTarget = scheduled.indexOf("thread.main") + "thread.".length + 1;
  assert.match(hover(scheduled, scheduledFile, mainTarget)?.contents.value ?? "", /thread\.main: Executor/);

  const incomplete = scheduled.replace("thread.main,", "thread.ma,");
  const completionOffset = incomplete.indexOf("thread.ma") + "thread.ma".length;
  const mainCompletion = completions(incomplete, scheduledFile, completionOffset).find((item) => item.label === "main");
  assert.equal(mainCompletion?.kind, 10);
  assert.match(mainCompletion?.detail ?? "", /main-thread execution target/);

  const tokens = decodeSemanticTokens(semanticTokens(scheduled, scheduledFile).data);
  const targetPosition = positionForOffset(scheduled, scheduled.indexOf("main", scheduled.indexOf("thread.main")));
  assert.ok(tokens.some((token) => (
    token.line === targetPosition.line
    && token.character === targetPosition.character
    && token.type === semanticTokenTypes.indexOf("property")
  )));

  const removedBareForm = `
    import { thread } from "std/thread";
    function inspect(): i32 {
      return on thread.main: i32 { select 1; };
    }
    function main(): i32 { return inspect(); }
  `;
  const bareDiagnostic = diagnostics(removedBareForm, "removed-bare-executor.zs")[0];
  assert.match(bareDiagnostic.message, /expected an expression, found "on"/);

  const synchronousHelper = `
    import { thread } from "std/thread";
    @thread(main)
    async function report(): void {}
    function publishStatus(): void {
      task report();
    }
    async function main(): i32 {
      const worker = thread.spawn((): void => publishStatus());
      await worker;
      return 0;
    }
  `;
  assert.throws(() => check(synchronousHelper, "executor-helper.zs"), (error: unknown) => {
    assert.ok(error instanceof DiagnosticError);
    assert.equal(error.code, "Z0703");
    assert.match(error.summary, /task requires an enclosing async function/);
    return true;
  });

  const generated = compileToC(source, example);
  assert.match(generated, /z_async_start___z_executor_main_/);
  assert.match(generated, /z_async_start_loadStatus/);
  assert.doesNotMatch(generated, /__z_executor_main_.*loadStatus/);
  assert.match(generated, /z_async_run_one/);

  const result = spawnSync(process.execPath, [cli, "run", example], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);

});

test("places direct async calls without nested tasks and preserves parameter capabilities", () => {
  const directory = mkdtempSync("/tmp/z-direct-executor-calls-");
  const fileName = resolve(directory, "main.zs");
  const source = `
    import { thread } from "std/thread";

    struct WorkError {
      code: i32;
    }

    struct Counter {
      value: i32;
    }

    class Reader {
      base: i32;

      @thread(main)
      async function read(value: i32): i32 {
        return this.base + value;
      }
    }

    @thread(main)
    async function update(inout counter: Counter, amount: i32): i32 throws WorkError {
      counter.value = counter.value + amount;
      return counter.value;
    }

    @thread(main)
    async function load(value: i32): i32 throws WorkError {
      return value;
    }

    async function main(): i32 throws WorkError {
      let counter = Counter({ value: 20 });
      const reader = new Reader({ base: 1 });
      const methodValue = await reader.read(19);
      const first = try await update(inout counter, 1);
      const loading = task load(counter.value);
      const second = try await loading;
      return methodValue + first + second + counter.value - 83;
    }
  `;
  writeFileSync(fileName, source);
  check(source, fileName);

  const loading = source.indexOf("loading =") + 1;
  assert.match(hover(source, fileName, loading)?.contents.value ?? "", /loading: Task<i32, WorkError>/);
  const generated = compileToC(source, fileName);
  assert.match(generated, /z_async_start_update/);
  assert.match(generated, /z_async_start_load/);
  assert.match(generated, /z_async_start_Reader_read/);
  assert.doesNotMatch(generated, /__z_executor_main_.*(?:update|load)/);

  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
});

test("lowers direct placed void calls without inventing a frame result", () => {
  const directory = mkdtempSync("/tmp/z-direct-executor-void-");
  const fileName = resolve(directory, "main.zs");
  try {
    const source = `
      import { thread } from "std/thread";

      @thread(main)
      function publish(value: i32): void {
        if (value == 0) return;
      }

      @thread(main)
      async function main(): i32 {
        const worker = thread.spawn(async (): i32 => {
          await publish(42);
          return 42;
        });
        const value = await worker;
        return value - 42;
      }
    `;
    writeFileSync(fileName, source);
    const generated = compileToC(source, fileName);
    assert.match(generated, /publish\(42\);/);
    assert.doesNotMatch(generated, /->result\s*=\s*publish\(42\)/);
    const result = spawnSync(process.execPath, [cli, "run", fileName], {
      encoding: "utf8",
    });
    assert.equal(result.status, 0, result.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("captures executor-placement blocks through explicit using capabilities", () => {
  const directory = mkdtempSync("/tmp/z-placement-using-");
  const fileName = resolve(directory, "main.zs");
  const source = `
    import { thread } from "std/thread";
    struct Counter { value: i32; }
    async function main(): i32 {
      let counter = Counter({ value: 20 });
      const title = "notes";
      let values = Array<i32>();
      values.push(20);

      const first = await on thread.main using (in title, inout counter): i32 {
        if (title == "notes") counter.value = counter.value + 4;
        select counter.value;
      };
      const second = await on thread.main using (move values): i32 {
        select values[0];
      };
      async scope {
        const update = task on thread.main using (inout counter) {
          counter.value = counter.value + 1;
        };
        await update;
        counter.value = counter.value + 1;
      }
      return first + second + counter.value - 70;
    }
  `;
  writeFileSync(fileName, source);
  const usingOffset = source.indexOf("using (in title") + 1;
  assert.match(
    hover(source, fileName, usingOffset)?.contents.value ?? "",
    /explicit lexical capture contract/,
  );
  const inoutOffset = source.indexOf("inout counter") + 1;
  assert.match(
    hover(source, fileName, inoutOffset)?.contents.value ?? "",
    /exclusive mutable loan/,
  );
  const captureNameOffset = source.indexOf("counter", inoutOffset) + 1;
  assert.match(
    hover(source, fileName, captureNameOffset)?.contents.value ?? "",
    /counter: Counter/,
  );
  const completionSource = source.replace("in title, inout counter", "in title, inout cou");
  const completionOffset = completionSource.indexOf("cou): i32 {") + "cou".length;
  const captureCompletions = completions(completionSource, fileName, completionOffset);
  assert.match(captureCompletions.find((item) => item.label === "in")?.detail ?? "", /read-only executor capture/);
  assert.match(captureCompletions.find((item) => item.label === "inout")?.detail ?? "", /exclusive mutable/);
  assert.match(captureCompletions.find((item) => item.label === "move")?.detail ?? "", /transfer unique ownership/);
  assert.ok(captureCompletions.some((item) => item.label === "counter"));

  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);

  const movedUse = source.replace(
    "return first + second + counter.value - 70;",
    "return first + second + counter.value + values[0] - 70;",
  );
  const movedDiagnostic = diagnostics(movedUse, fileName)[0];
  assert.equal(movedDiagnostic.code, "Z0201");
  assert.match(movedDiagnostic.message, /use of moved value "values"/);

  const implicitOwner = source.replace(
    "using (move values): i32",
    ": i32",
  );
  const implicitDiagnostic = diagnostics(implicitOwner, fileName)[0];
  assert.equal(implicitDiagnostic.code, "Z0704");
  assert.match(implicitDiagnostic.message, /capture "values" requires an explicit capability/);

  const readOnlyMutation = source.replace("inout counter): i32", "in counter): i32");
  const readOnlyDiagnostic = diagnostics(readOnlyMutation, fileName)[0];
  assert.equal(readOnlyDiagnostic.code, "Z0704");
  assert.match(readOnlyDiagnostic.message, /read-only executor capture "counter" cannot be mutated/);

  const overlappingUse = source.replace(
    "await update;\n        counter.value",
    "const observed = counter.value;\n        await update;\n        counter.value",
  );
  const overlapDiagnostic = diagnostics(overlappingUse, fileName)[0];
  assert.equal(overlapDiagnostic.code, "Z0704");
  assert.match(overlapDiagnostic.message, /while a child task mutably borrows it/);

  const outCapture = source.replace("move values", "out values");
  const outDiagnostic = diagnostics(outCapture, fileName)[0];
  assert.equal(outDiagnostic.code, "Z0704");
  assert.match(outDiagnostic.message, /`out` executor captures are not supported yet/);

  const duplicateCapture = source.replace("in title, inout counter", "in title, inout counter, in counter");
  const duplicateDiagnostic = diagnostics(duplicateCapture, fileName)[0];
  assert.equal(duplicateDiagnostic.code, "Z0704");
  assert.match(duplicateDiagnostic.message, /duplicate executor capture "counter"/);

  const directUsing = source.replace(
    "await on thread.main using (in title, inout counter): i32 {",
    "await on thread.main using (in title) title.byteLength;",
  );
  const directDiagnostic = diagnostics(directUsing, fileName)[0];
  assert.equal(directDiagnostic.code, "Z0710");
  assert.match(directDiagnostic.message, /belongs to a multi-statement executor-placement block/);
});

test("diagnoses throwing synchronous direct placement before async lowering", () => {
  const source = `
    import { thread } from "std/thread";
    struct WorkError { code: i32; }
    @thread(main)
    function inspect(value: i32): i32 throws WorkError { return value; }
    async function load(): i32 throws WorkError {
      return try await inspect(42);
    }
    async function main(): i32 throws WorkError {
      return try await load();
    }
  `;
  const diagnostic = diagnostics(source, "direct-placed-sync-throw.zs")[0];
  assert.equal(diagnostic.code, "Z0713");
  assert.match(diagnostic.message, /throwing synchronous call cannot be placed directly/);
  assert.match(
    diagnostic.data?.helps.join(" ") ?? "",
    /wrap the synchronous operation in an async function/,
  );
});

test("enforces declaration-header executor affinity and surfaces ARC handle transport", () => {
  const source = `
    import { thread } from "std/thread";

    @thread(main)
    class Controller {
      readonly value: i32;

      function read(): i32 {
        return this.value;
      }
    }

    struct WindowModel {
      controller: Controller;
    }

    @thread(main)
    function readModel(in model: WindowModel): i32 {
      return model.controller.read();
    }

    function main(): i32 {
      const controller = new Controller({ value: 42 });
      const model = WindowModel({ controller });
      return readModel(model) - 42;
    }
  `;
  const analysis = analyzeSource(source, "executor-affinity.zs");
  const controllerAffinity = analysis.semanticInfo.aggregateExecutorAffinities.get("Controller");
  assert.deepEqual(controllerAffinity, {
    executor: "main",
    declared: true,
    originType: "Controller",
    fieldPath: [],
  });
  const modelAffinity = analysis.semanticInfo.aggregateExecutorAffinities.get("WindowModel");
  assert.equal(modelAffinity, undefined);

  const controllerOffset = source.indexOf("Controller {") + 1;
  assert.match(hover(source, "executor-affinity.zs", controllerOffset)?.contents.value ?? "", /class Controller on thread\.main/);
  const modelTypeOffset = source.indexOf("WindowModel {") + 1;
  const modelTypeHover = hover(source, "executor-affinity.zs", modelTypeOffset)?.contents.value ?? "";
  assert.match(modelTypeHover, /struct WindowModel/);
  assert.doesNotMatch(modelTypeHover, /on thread\.main/);
  const controllerFieldOffset = source.indexOf("controller: Controller") + 1;
  const controllerFieldHover = hover(
    source,
    "executor-affinity.zs",
    controllerFieldOffset,
  )?.contents.value ?? "";
  assert.match(controllerFieldHover, /transportable ARC handle/);
  assert.match(controllerFieldHover, /isolated Controller members still require thread\.main/);
  const functionOffset = source.indexOf("readModel") + 1;
  assert.match(hover(source, "executor-affinity.zs", functionOffset)?.contents.value ?? "", /function readModel.*on thread\.main/);
  const bindingOffset = source.indexOf("model =") + 1;
  assert.doesNotMatch(
    hover(source, "executor-affinity.zs", bindingOffset)?.contents.value ?? "",
    /executor-isolated to thread\.main/,
  );

  const offMain = source.replace(
    "@thread(main)\n    function readModel(in model: WindowModel): i32",
    "function readModel(in model: WindowModel): i32",
  );
  const diagnostic = diagnostics(offMain, "executor-affinity-off-main.zs")[0];
  assert.equal(diagnostic.code, "Z0711");
  assert.match(diagnostic.message, /requires thread\.main executor context/);

  const generated = compileToC(source, "executor-affinity.zs");
  assert.match(generated, /Z_Controller_read/);

  // `@thread(main)` names a built-in thread, so it needs no `std/thread` import.
  const withoutImport = source.replace('import { thread } from "std/thread";', "");
  assert.deepEqual(diagnostics(withoutImport, "executor-affinity-without-import.zs"), []);
});

test("hops from a worker spawned inside a closure scheduled on thread.main", () => {
  const directory = mkdtempSync("/tmp/z-scheduled-spawn-hop-");
  try {
    const program = resolve(directory, "main.zs");
    writeFileSync(program, readFileSync(resolve(projectRoot, "tests/fixtures/thread-main-scheduled-spawn-hop.zs"), "utf8"));
    const run = spawnSync(process.execPath, [cli, "run", program], { encoding: "utf8" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, "persisted 17\n");
  } finally { rmSync(directory, { recursive: true, force: true }); }
});

test("checks `await f()` of a `@thread(main)` function as a hop that runs only the call on thread.main", () => {
  const fixtures = resolve(projectRoot, "tests/fixtures");
  const hop = readFileSync(resolve(fixtures, "awaited-hop.zs"), "utf8");
  // The worker evaluates `publish(seed)`'s argument and passes it into the
  // function that runs the call on thread.main.
  assert.match(compileToC(hop, "awaited-hop.zs"), /int32_t value___z_hop_\d+_0;/);
  // Stage 0 still accepts the placed call spelling, `await on thread.main f()`
  // and `task on thread.main f()`.
  const placed = readFileSync(resolve(fixtures, "awaited-hop-placed.zs"), "utf8");
  assert.deepEqual(diagnostics(placed, "awaited-hop-placed.zs"), []);
  const directory = mkdtempSync("/tmp/z-awaited-hop-arguments-");
  try {
    // Arguments run on the caller in order: computed from values that never
    // cross, hopping on their own, and passed by `in`, `inout`, `out`, and `move`.
    const program = resolve(directory, "main.zs");
    writeFileSync(program, readFileSync(resolve(fixtures, "thread-main-hop-arguments.zs"), "utf8"));
    const run = spawnSync(process.execPath, [cli, "run", program], { encoding: "utf8" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, "ordered 123\ndoubled 8\ncount 20\nfilled 3\ntotal 45\n");
  } finally { rmSync(directory, { recursive: true, force: true }); }

  const publish = "@thread(main)\nfunction publish(value: i32): i32 {\n  return value + 1;\n}\n";
  const onMain = diagnostics(
    `${publish}\n@thread(main)\nasync function main(): i32 {\n  return await publish(1);\n}\n`,
    "awaited-hop-on-main.zs",
  )[0];
  assert.equal(onMain?.code, "Z0701");
  assert.match(onMain?.message ?? "", /this call is already on thread\.main and cannot suspend; call it directly/);
  const syncWorker = diagnostics(
    `import { thread } from "std/thread";\n${publish}\n@thread(main)\nasync function main(): i32 {\n  const worker = thread.spawn((): i32 => publish(1));\n  return await worker;\n}\n`,
    "awaited-hop-sync-worker.zs",
  )[0];
  assert.equal(syncWorker?.code, "Z0711");
  assert.match(syncWorker?.message ?? "", /help: mark the caller `@thread\(main\)`, or make it `async` and `await` the call/);

  // Member opt-out and closure attributes exist only in the native compiler.
  const optOut = readFileSync(resolve(fixtures, "thread-member-opt-out.zs"), "utf8");
  assert.match(
    diagnostics(optOut, "thread-member-opt-out.zs")[0]?.message ?? "",
    /`@thread\(any\)` on a field or method is supported only by the native compiler/,
  );
  assert.match(
    diagnostics("@thread(main)\nfunction main(): i32 {\n  const f = @thread(main) (): i32 => 0;\n  return f();\n}\n", "closure.zs")[0]?.message ?? "",
    /`@thread` on a closure is supported only by the native compiler/,
  );
});

test("hops an awaited `@thread(main)` call from a relay that a worker awaits", () => {
  // The fixture reads pthread_main_np, which only Apple platforms provide.
  if (process.platform !== "darwin") return;
  const directory = mkdtempSync("/tmp/z-thread-main-relay-hop-");
  try {
    // Unannotated async functions, a method, an `async scope` child, and a
    // worker spawned by a worker each run their `@thread(main)` callee on
    // thread.main; from thread.main the same relays call it in place.
    const program = resolve(directory, "main.zs");
    writeFileSync(program, readFileSync(resolve(projectRoot, "tests/fixtures/thread-main-relay-hop.zs"), "utf8"));
    const run = spawnSync(process.execPath, [cli, "run", program], { encoding: "utf8" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, "async 11\nsync 12\nnested 13\nmethod 14\nscope 15\ninner 16\nmain 17\n");
  } finally { rmSync(directory, { recursive: true, force: true }); }

  // A relay may itself be running on a worker, so its arguments cross
  // threads as a worker's would.
  const box = "class Box {\n  value: i32;\n  constructor(value: i32) {\n    this.value = value;\n  }\n}\n";
  const read = "@thread(main)\nfunction read(box: Box): i32 {\n  return box.value;\n}\n";
  assert.throws(
    () => compileToC(
      `${box}\n${read}\nasync function relay(): i32 {\n  return await read(new Box(7));\n}\n\nasync function main(): i32 {\n  return await relay();\n}\n`,
      "thread-main-relay-hop-argument.zs",
    ),
    /an argument of type "Box" cannot cross to thread\.main/,
  );
});

hostToolchainTest("wakes workers whose hops to thread.main complete while they register as the waiter", () => {
  // A lost wake-up hangs a worker, and main with it; each run is short, so
  // repeated runs make the race likely if it comes back.
  const fileName = resolve(projectRoot, "tests/fixtures/thread-main-hop-stress.zs");
  const artifact = compileToNative(readFileSync(fileName, "utf8"), fileName);
  const directory = mkdtempSync("/tmp/z-thread-main-hop-stress-");
  try {
    const program = resolve(directory, "program.c");
    writeFileSync(program, artifact.source);
    const executable = resolve(directory, "program");
    const frameworks = artifact.frameworks.flatMap((name) => ["-framework", name]);
    const build = spawnSync("clang", [
      "-x", "c", "-std=c11", "-O1", "-pthread", program, ...frameworks, "-o", executable,
    ], { encoding: "utf8" });
    assert.equal(build.status, 0, build.stderr);
    for (let run = 0; run < 25; run += 1) {
      const result = spawnSync(executable, { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
      assert.equal(result.status, 0, `run ${run}: ${result.signal ?? result.stderr}`);
      assert.equal(result.stdout, "total 24000\n");
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 120_000);

test("reads `@thread` attributes as declaration-header executor affinity", () => {
  const fixtures = resolve(projectRoot, "tests/fixtures");
  const attributes = readFileSync(resolve(fixtures, "thread-attributes.zs"), "utf8");
  const suffixes = readFileSync(resolve(fixtures, "thread-attributes-on-suffix.zs"), "utf8");
  const analysis = analyzeSource(attributes, "thread-attributes.zs");
  assert.deepEqual(analysis.semanticInfo.aggregateExecutorAffinities.get("Window"), {
    executor: "main",
    declared: true,
    originType: "Window",
    fieldPath: [],
  });
  // Closure names carry source offsets, which differ between the spellings.
  const normalized = (source: string): string => compileToC(source, "thread-attributes.zs")
    .replace(/(closure_call|inline_function)_\d+/g, "$1");
  assert.equal(normalized(attributes), normalized(suffixes));

  const offMain = attributes.replace("@thread(main)\nfunction rename", "function rename");
  const diagnostic = diagnostics(offMain, "thread-attributes-off-main.zs")[0];
  assert.equal(diagnostic.code, "Z0711");

  const file = readFileSync(resolve(fixtures, "thread-attribute-file.zs"), "utf8");
  assert.equal(
    analyzeSource(file, "thread-attribute-file.zs").semanticInfo.aggregateExecutorAffinities.get("Window")?.executor,
    "main",
  );
  // Without its opt-out, Size takes the file's main default, so the any-thread
  // function cannot read it.
  const unpinned = file.replace("@thread(any)\nstruct Size", "struct Size");
  assert.equal(diagnostics(unpinned, "thread-attribute-file-unpinned.zs")[0]?.code, "Z0711");

  for (const [source, expected] of attributeMisuse) {
    assert.match(diagnostics(source, "attribute-misuse.zs")[0]?.message ?? "", expected, source);
  }
  // A C-only `@abi(c)` function and `@abi(c, name: ...)` are native only.
  assert.match(
    diagnostics("@abi(c)\nfunction f(): i32 { return 0; }\n", "abi-c-only.zs")[0]?.message ?? "",
    /an `@abi\(c\)` function must also be `export`/,
  );
  assert.match(
    diagnostics('@abi(c, name: "f")\nexport function g(): i32 { return 0; }\n', "abi-name.zs")[0]?.message ?? "",
    /expected `\)` after the `@abi` argument/,
  );
  // `@if` is native only.
  assert.match(
    diagnostics('import { target } from "std/target";\n@if(target.macos)\nfunction f(): void {}\n', "if-attribute.zs")[0]?.message ?? "",
    /expected an attribute name after `@`, found "if"/,
  );
});

test("treats executor affinity contravariantly in trait method requirements", () => {
  const broaderImplementation = `
    import { thread } from "std/thread";

    trait MainReadable {
      @thread(main)
      function read(): i32;
    }

    class Snapshot implements MainReadable {
      readonly value: i32;
      function read(): i32 { return this.value; }
    }

    function main(): i32 {
      const snapshot = new Snapshot({ value: 42 });
      return snapshot.read() - 42;
    }
  `;
  check(broaderImplementation, "executor-trait-broader-implementation.zs");

  const strongerImplementation = `
    import { thread } from "std/thread";

    trait Readable {
      function read(): i32;
    }

    class MainSnapshot implements Readable {
      readonly value: i32;

      @thread(main)
      function read(): i32 { return this.value; }
    }

    function main(): i32 { return 0; }
  `;
  const diagnostic = diagnostics(
    strongerImplementation,
    "executor-trait-stronger-implementation.zs",
  )[0];
  assert.match(
    diagnostic?.message ?? "",
    /does not match trait requirement Readable\.read/,
  );
});

test("preserves executor affinity across Z module boundaries", () => {
  const directory = mkdtempSync("/tmp/z-executor-affinity-modules-");
  try {
    const ui = resolve(directory, "ui.zs");
    const entry = resolve(directory, "main.zs");
    writeFileSync(ui, `
      import { thread } from "std/thread";

      @thread(main)
      export class Controller {
        readonly value: i32;
        function read(): i32 { return this.value; }
      }

      export struct WindowModel {
        controller: Controller;
      }

      @thread(main)
      export function readModel(in model: WindowModel): i32 {
        return model.controller.read();
      }
    `);
    writeFileSync(entry, `
      import { Controller, WindowModel, readModel } from "./ui.zs";

      function main(): i32 {
        const controller = new Controller({ value: 42 });
        const model = WindowModel({ controller });
        return readModel(model) - 42;
      }
    `);
    const source = readFileSync(entry, "utf8");
    check(source, entry);
    const imported = source.indexOf("readModel(model)") + 1;
    assert.match(hover(source, entry, imported)?.contents.value ?? "", /on thread\.main/);
    const importedModel = source.indexOf("WindowModel") + 1;
    const importedModelHover = hover(source, entry, importedModel)?.contents.value ?? "";
    assert.match(importedModelHover, /struct WindowModel/);
    assert.doesNotMatch(importedModelHover, /on thread\.main/);

    const offMain = source.replace(
      "function main(): i32",
      "function inspect(): i32",
    ).replace(
      "return readModel(model) - 42;",
      "return readModel(model);",
    ) + "\nfunction main(): i32 { return 0; }\n";
    const diagnostic = diagnostics(offMain, entry)[0];
    assert.equal(diagnostic.code, "Z0711");
    assert.match(diagnostic.message, /requires thread\.main executor context/);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("preserves canonical async standard types across linked modules", () => {
  const directory = mkdtempSync("/tmp/z-async-standard-type-modules-");
  try {
    const scopes = resolve(directory, "scopes.zs");
    const entry = resolve(directory, "main.zs");
    writeFileSync(scopes, `
      import { TaskScope } from "std/async";

      export async function closeChildren(): i32 {
        const children = new TaskScope();
        await children.close();
        return 42;
      }
    `);
    writeFileSync(entry, `
      import { closeChildren } from "./scopes.zs";

      async function main(): i32 {
        return await closeChildren() - 42;
      }
    `);
    check(readFileSync(entry, "utf8"), entry);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

hostToolchainTest("imports native executor affinity from Clang metadata and Z declarations", () => {
  if (process.platform !== "darwin") return;
  const fileName = resolve(projectRoot, "tests/fixtures/executor-affinity-test.zs");
  const source = `
    import native from "executor-affinity.h";

    struct WindowState {
      object: native.ZDeclaredMainObject;
    }

    function main(): i32 {
      const annotated = native.ZAnnotatedMainObject.shared();
      const declared = native.ZDeclaredMainObject.shared();
      const methodOnly = native.ZMethodMainObject.shared();
      const annotatedMethod = native.ZAnnotatedMethodObject.shared();
      const state = WindowState({ object: declared });
      annotated.value();
      state.object.value();
      methodOnly.refresh();
      annotatedMethod.refresh();
      native.z_annotated_main_only(0);
      native.z_main_only(0);
      return 0;
    }
  `;
  const analysis = analyzeSource(source, fileName);
  assert.deepEqual(analysis.semanticInfo.aggregateExecutorAffinities.get("WindowState"), {
    executor: "main",
    declared: false,
    originType: "native.ZDeclaredMainObject",
    fieldPath: ["object"],
  });

  const annotated = analysis.foreignModules.get("native")?.interfaces.get("ZAnnotatedMainObject");
  assert.equal(annotated?.metadata.executorAffinity, "main");
  const declared = analysis.foreignModules.get("native")?.interfaces.get("ZDeclaredMainObject");
  assert.equal(declared?.metadata.executorAffinity, "main");
  const method = analysis.foreignModules.get("native")?.interfaces.get("ZMethodMainObject")
    ?.methods.find((candidate) => candidate.selector === "refresh");
  assert.equal(method?.metadata.executorAffinity, "main");
  const annotatedMethod = analysis.foreignModules.get("native")?.interfaces.get("ZAnnotatedMethodObject")
    ?.methods.find((candidate) => candidate.selector === "refresh");
  assert.equal(annotatedMethod?.metadata.executorAffinity, "main");
  const fn = analysis.foreignModules.get("native")?.functions.get("z_main_only")?.overloads[0];
  assert.equal(fn?.metadata.executorAffinity, "main");
  const annotatedFn = analysis.foreignModules.get("native")?.functions.get("z_annotated_main_only")?.overloads[0];
  assert.equal(annotatedFn?.metadata.executorAffinity, "main");

  const annotatedClassOffset = source.indexOf("ZAnnotatedMainObject") + 1;
  assert.match(
    hover(source, fileName, annotatedClassOffset)?.contents.value ?? "",
    /Objective-C class ZAnnotatedMainObject on thread\.main/,
  );
  const declaredBindingOffset = source.indexOf("declared =") + 1;
  assert.match(
    hover(source, fileName, declaredBindingOffset)?.contents.value ?? "",
    /executor-isolated to thread\.main/,
  );
  const refreshOffset = source.indexOf("refresh()") + 1;
  assert.match(hover(source, fileName, refreshOffset)?.contents.value ?? "", /on thread\.main/);
  const nativeFunctionOffset = source.indexOf("z_main_only") + 1;
  assert.match(hover(source, fileName, nativeFunctionOffset)?.contents.value ?? "", /on thread\.main/);

  const declarationFile = resolve(projectRoot, "tests/fixtures/executor-affinity.h.zd");
  const declarationSource = readFileSync(declarationFile, "utf8");
  const declaredTypeOffset = declarationSource.indexOf("ZDeclaredMainObject") + 1;
  assert.match(
    hover(declarationSource, declarationFile, declaredTypeOffset)?.contents.value ?? "",
    /Objective-C class ZDeclaredMainObject on thread\.main/,
  );
  const incompleteDeclaration = declarationSource.replace("thread.main;", "thread.ma;");
  const declarationCompletionOffset = incompleteDeclaration.indexOf("thread.ma") + "thread.ma".length;
  assert.ok(completions(
    incompleteDeclaration,
    declarationFile,
    declarationCompletionOffset,
  ).some((item) => item.label === "main"));

  const offMainCases = [
    {
      body: "return native.ZAnnotatedMainObject.shared().value();",
      subject: /Objective-C class "ZAnnotatedMainObject"/,
    },
    {
      body: "return native.ZDeclaredMainObject.shared().value();",
      subject: /Objective-C class "ZDeclaredMainObject"/,
    },
    {
      body: "const object = native.ZMethodMainObject.shared(); return object.refresh();",
      subject: /Objective-C method "ZMethodMainObject"."refresh"/,
    },
    {
      body: "const object = native.ZAnnotatedMethodObject.shared(); return object.refresh();",
      subject: /Objective-C method "ZAnnotatedMethodObject"."refresh"/,
    },
    {
      body: "return native.z_annotated_main_only(42);",
      subject: /foreign function "z_annotated_main_only"/,
    },
    {
      body: "return native.z_main_only(42);",
      subject: /foreign function "z_main_only"/,
    },
  ];
  for (const [index, testCase] of offMainCases.entries()) {
    const invalid = `
      import native from "executor-affinity.h";
      function background(): i32 { ${testCase.body} }
      function main(): i32 { return 0; }
    `;
    const diagnostic = diagnostics(invalid, resolve(projectRoot, `tests/fixtures/executor-affinity-invalid-${index}.zs`))[0];
    assert.equal(diagnostic.code, "Z0711", `${index}: ${diagnostic.message}`);
    assert.match(diagnostic.message, testCase.subject);
  }
});

test("places structured work onto main from a native worker without blocking main", () => {
  const example = resolve(projectRoot, "examples/async/thread-main-placement.zs");
  const source = readFileSync(example, "utf8");
  const artifact = compileToNative(source, example);
  assert.match(artifact.source, /z_async_enqueue_from_thread/);
  assert.match(artifact.source, /native_body_completed/);
  assert.match(artifact.source, /native_thread_finished/);
  assert.match(artifact.source, /CFRunLoopSourceSignal/);
  if (process.platform === "darwin") assert.ok(artifact.frameworks.includes("CoreFoundation"));

  const result = spawnSync(process.execPath, [cli, "run", example], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(
    result.stdout,
    "main task awaits worker without blocking the main executor\n"
      + "main placement received 42\n"
      + "worker and its structured main child completed\n",
  );

  if (process.platform === "darwin") {
    const runLoopExample = resolve(projectRoot, "examples/async/darwin-main-run-loop.zs");
    const runLoopResult = spawnSync(process.execPath, [cli, "run", runLoopExample], { encoding: "utf8" });
    assert.equal(runLoopResult.status, 0, runLoopResult.stderr);
    assert.equal(runLoopResult.stdout, "placed child is running on the Darwin main run loop\n");
  }
});

test("borrows Z ARC identities lent to a hop to thread.main", () => {
  const directory = mkdtempSync("/tmp/z-main-class-capture-");
  const fileName = resolve(directory, "main.zs");
  const source = `
    import { thread } from "std/thread";
    class Session { id: i32; }
    @thread(main)
    function readId(in session: Session): i32 {
      return session.id;
    }
    async function observe(): i32 {
      const session = new Session({ id: 42 });
      const observed = await readId(in session);
      return observed;
    }
    async function main(): i32 {
      const observed = await observe();
      return observed - 42;
    }
  `;
  writeFileSync(fileName, source);

  const artifact = compileToNative(source, fileName);
  assert.match(artifact.source, /z_async_start___z_executor_main_\d+\([^\n]+frame->value_session\)/);
  assert.doesNotMatch(artifact.source, /z_async_start___z_executor_main_\d+\([^\n]+Z_Session_retain\(frame->value_session\)\)/);
  assert.match(artifact.source, /Z_Session_release\(frame->value_session\)/);

  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
});

hostToolchainTest("hops `await` of main-only Objective-C class methods and C functions to thread.main", () => {
  if (process.platform !== "darwin") return;
  const fixtures = resolve(projectRoot, "tests/fixtures");
  const fileName = resolve(fixtures, "foreign-awaited-hop.zs");
  const artifact = compileToNative(readFileSync(fileName, "utf8"), fileName);
  const directory = mkdtempSync("/tmp/z-foreign-hop-");
  const program = resolve(directory, "program.m");
  writeFileSync(program, artifact.source);
  const executable = resolve(directory, "program");
  const frameworks = [...new Set(["Foundation", ...artifact.frameworks])].flatMap((name) => ["-framework", name]);
  const build = spawnSync("xcrun", [
    "clang", "-fobjc-arc", "-x", "objective-c", program, resolve(fixtures, "executor-affinity.m"),
    "-I", fixtures, ...frameworks, "-o", executable,
  ], { encoding: "utf8" });
  assert.equal(build.status, 0, build.stderr);
  // executor-affinity.m answers -1000 from any main-only call reached off main.
  assert.equal(spawnSync(executable, { encoding: "utf8", timeout: 30_000 }).status, 0);

  const worker = (body: string): string => `import native from "executor-affinity.h";
import { thread } from "std/thread";

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): isize => {
    ${body}
  });
  return (await worker) > 0 ? 0 : 1;
}
`;
  // An Objective-C instance method hops as well, but no Objective-C object
  // crosses a thread yet.
  const instance = worker("const object = native.ZAnnotatedMethodObject.shared();\n    return await object.refresh();");
  assert.throws(
    () => compileToNative(instance, resolve(fixtures, "foreign-awaited-hop-instance.zs")),
    /executor placement capture "object" of type "native\.ZAnnotatedMethodObject" is not transferable yet/,
  );
  // A hop cannot hand main-isolated identity back to the worker.
  const shared = diagnostics(
    worker("const object = await native.ZAnnotatedMainObject.shared();\n    return 1;"),
    resolve(fixtures, "foreign-awaited-hop-shared.zs"),
  )[0];
  assert.equal(shared?.code, "Z0712");
});

hostToolchainTest("publishes owned worker results through borrowed Objective-C identity on main", () => {
  if (process.platform !== "darwin") return;
  const example = resolve(projectRoot, "examples/async/appkit-main-result.zs");
  const source = readFileSync(example, "utf8");
  const artifact = compileToNative(source, example);

  assert.ok(artifact.frameworks.includes("AppKit"));
  // `main` is already on thread.main, so it calls publishStatus directly and
  // lends it the owned status without a copy.
  assert.match(artifact.source, /_z_function_publishStatus\(frame->value_app, &\(frame->value_status\)\)/);
  assert.match(artifact.source, /frame->value_app = nil;/);
  assert.doesNotMatch(artifact.source, /z_string_copy_bytes\(frame->value_status, 0, \(frame->value_status\)\.length\)/);

  const result = spawnSync(process.execPath, [cli, "run", example], { encoding: "utf8", timeout: 30_000 });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout, "background work completed\n");
}, 45_000);

test("runs async match expressions with checked arithmetic and editor details", () => {
  const example = resolve(projectRoot, "examples/async/async-overview.zs");
  const source = readFileSync(example, "utf8");
  check(source, example);

  const fetchUse = source.indexOf("fetchValue(20)");
  assert.match(
    hover(source, example, fetchUse + 1)?.contents.value ?? "",
    /async function fetchValue\(id: i32\): i32 throws NetworkError/,
  );

  const taskUse = source.indexOf("secondTask;");
  assert.match(
    hover(source, example, taskUse + 1)?.contents.value ?? "",
    /secondTask: Task<i32, NetworkError>/,
  );

  const tokens = decodeSemanticTokens(semanticTokens(source, example).data);
  for (const offset of [
    source.indexOf("baseline ="),
    source.indexOf("secondTask ="),
    source.indexOf("second ="),
  ]) {
    const position = positionForOffset(source, offset);
    assert.ok(tokens.some((token) => token.type === semanticTokenTypes.indexOf("variable")
      && token.line === position.line
      && token.character === position.character));
  }
  for (const offset of [source.indexOf("success(value)"), source.indexOf("failure(error)")]) {
    const position = positionForOffset(source, offset);
    assert.ok(tokens.some((token) => token.type === semanticTokenTypes.indexOf("enumMember")
      && token.line === position.line
      && token.character === position.character));
  }

  const generated = compileToC(source, example);
  assert.match(generated, /Z_Result_i32_NetworkError suspend_\d+;/);
  assert.match(generated, /bool suspend_\d+;/);
  assert.match(generated, /const Z_Result_i32_NetworkError _z_async_match_/);
  assert.match(generated, /case Z_Result_i32_NetworkError_success:/);
  assert.match(generated, /z_checked_negate_i32/);
  assert.match(generated, /z_checked_add_i32/);
  assert.match(generated, /z_async_start_isExpected/);
  assert.match(generated, /frame->state = \(frame->suspend_\d+\) \? \d+ : \d+;/);

  const result = spawnSync(process.execPath, [cli, "run", example], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout, "warmed 1\nwarmed 2\nwarm batch complete\n");
});

test("normalizes embedded awaits left-to-right and resumes awaited branches", () => {
  const directory = mkdtempSync("/tmp/z-async-expressions-");
  const fileName = resolve(directory, "main.zs");
  writeFileSync(fileName, `
    import console from "std/console";
    function combine(left: i32, right: i32): i32 { return left + right; }
    async function value(id: i32): i32 {
      console.log(id);
      return id;
    }
    async function combineAsync(left: i32, right: i32): i32 { return left + right; }
    async function positive(value: i32): boolean { return value > 0; }
    async function main(): i32 {
      const answer = combine(await value(20), await value(22));
      const nested = await combineAsync(await value(1), await value(2));
      const deep = combine(await combineAsync(await value(3), await value(4)), 0);
      if (await positive(answer + nested + deep)) {
        console.log("positive");
      } else {
        return 1;
      }
      if (await positive(-1)) {
        return 1;
      } else {
        console.log("not positive");
      }
      return answer + nested + deep - 52;
    }
  `);
  const generated = compileToC(readFileSync(fileName, "utf8"), fileName);
  const firstStart = generated.indexOf("z_async_start_value(frame->task.executor, 20)");
  const secondStart = generated.indexOf("z_async_start_value(frame->task.executor, 22)");
  assert.ok(firstStart >= 0 && secondStart > firstStart);
  assert.match(generated, /combine\(frame->suspend_\d+, frame->suspend_\d+\)/);
  assert.match(generated, /z_async_start_combineAsync\(frame->task.executor, frame->suspend_\d+, frame->suspend_\d+\)/);

  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout, "20\n22\n1\n2\n3\n4\npositive\nnot positive\n");
});

test("suspends only in selected logical, ternary, and value-if branches", () => {
  const example = resolve(projectRoot, "examples/async/async-branch-expressions.zs");
  const source = readFileSync(example, "utf8");
  const generated = compileToC(source, example);
  assert.match(generated, /z_async_start_flag/);
  assert.match(generated, /z_async_start_number/);
  assert.match(generated, /frame->state = \(false\) \?/);

  const result = spawnSync(process.execPath, [cli, "run", example], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(
    result.stdout,
    "flag 2\nflag 4\nflag 5\nnumber 51\nflag 6\nnumber 60\nflag 7\nflag 8\nflag 9\nnumber 70\nflag 12\n",
  );

  const embedded = `
    function consume(value: boolean): i32 { return value ? 0 : 1; }
    async function flag(): boolean { return true; }
    async function main(): i32 {
      return consume(false && await flag());
    }
  `;
  assert.throws(() => compileToC(embedded, "async-embedded-branch.zs"), (error: unknown) => {
    assert.ok(error instanceof DiagnosticError);
    assert.equal(error.code, "Z0700");
    assert.match(error.message, /short-circuit logic/);
    return true;
  });
});

test("transfers owned results and typed failures through selected async branches", () => {
  const directory = mkdtempSync("/tmp/z-async-branch-ownership-");
  const fileName = resolve(directory, "main.zs");
  writeFileSync(fileName, `
    import console from "std/console";

    struct Payload {
      id: i32;
      deinit { console.log(\`released payload \${this.id}\`); }
    }

    async function make(id: i32): Payload {
      console.log(\`made payload \${id}\`);
      return Payload({ id });
    }

    async function fail(code: i32): Payload throws i32 {
      console.log(\`failed payload \${code}\`);
      throw code;
    }

    async function chooseOwned(first: boolean): Payload {
      return first ? await make(1) : await make(2);
    }

    async function chooseFailure(shouldFail: boolean): Payload throws i32 {
      return shouldFail ? try await fail(7) : await make(3);
    }

    async function main(): i32 throws i32 {
      const chosen = await chooseOwned(false);
      const successful = try await chooseFailure(false);
      const failed = attempt await chooseFailure(true);
      const code = match (failed) {
        success(payload) => payload.id;
        failure(error) => error;
      };
      return chosen.id + successful.id + code - 12;
    }
  `);

  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(
    result.stdout,
    "made payload 2\nmade payload 3\nfailed payload 7\nreleased payload 3\nreleased payload 2\n",
  );

  const cancellation = resolve(directory, "cancellation.zs");
  writeFileSync(cancellation, `
    import console from "std/console";
    import { delay } from "std/time";

    struct Payload {
      id: i32;
      deinit { console.log(\`released cancelled payload \${this.id}\`); }
    }

    async function delayed(id: i32): Payload {
      const payload = Payload({ id });
      console.log(\`started payload \${id}\`);
      await delay(1000);
      return payload;
    }

    async function choose(): Payload {
      return true ? await delayed(4) : await delayed(5);
    }

    async function main(): i32 {
      const work = task choose();
      await delay(1);
      await work.cancel();
      return 0;
    }
  `);
  const cancelled = spawnSync(process.execPath, [cli, "run", cancellation], { encoding: "utf8" });
  assert.equal(cancelled.status, 0, cancelled.stderr);
  assert.equal(
    cancelled.stdout,
    "started payload 4\nreleased cancelled payload 4\n",
  );
});

test("runs awaits only in the selected async match arm", () => {
  const directory = mkdtempSync("/tmp/z-async-selected-arm-");
  const fileName = resolve(directory, "main.zs");
  writeFileSync(fileName, `
    import console from "std/console";
    enum State { ready, empty, }
    async function value(): i32 {
      console.log("selected");
      return 42;
    }
    async function main(): i32 {
      const state = State.ready;
      return match (state) {
        ready => await value();
        empty => {
          console.log("not selected");
          select 0;
        }
      };
    }
  `);

  const generated = compileToC(readFileSync(fileName, "utf8"), fileName);
  assert.match(generated, /z_async_start_value/);
  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 42, result.stderr);
  assert.equal(result.stdout, "selected\n");
});

test("runs an awaited final wildcard arm for every remaining async match case", () => {
  const directory = mkdtempSync("/tmp/z-async-wildcard-arm-");
  const fileName = resolve(directory, "main.zs");
  writeFileSync(fileName, `
    import console from "std/console";
    enum State { ready, stopped, empty, }
    async function fallback(): i32 {
      console.log("fallback");
      return 42;
    }
    async function main(): i32 {
      const state = State.stopped;
      return match (state) {
        ready => 0;
        _ => await fallback();
      };
    }
  `);

  const generated = compileToC(readFileSync(fileName, "utf8"), fileName);
  assert.match(generated, /default:/);
  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 42, result.stderr);
  assert.equal(result.stdout, "fallback\n");
});

test("executes async failure matches with scalar and object payload bindings", () => {
  const directory = mkdtempSync("/tmp/z-async-match-");
  const scalarFile = resolve(directory, "scalar.zs");
  writeFileSync(scalarFile, `
    async function fail(): i32 throws i32 { throw 7; }
    async function main(): i32 {
      return match (attempt await fail()) {
        success(value) => value;
        failure(value) => value - 7;
      };
    }
  `);
  const scalar = spawnSync(process.execPath, [cli, "run", scalarFile], { encoding: "utf8" });
  assert.equal(scalar.status, 0, scalar.stderr);

  const objectFile = resolve(directory, "object.zs");
  writeFileSync(objectFile, `
    struct NetworkError { code: i32; }
    async function fail(): i32 throws NetworkError {
      throw NetworkError({ code: 7 });
    }
    async function main(): i32 {
      const result = attempt await fail();
      const code = match (result) {
        success(value) => value;
        failure({ code }) => code;
      };
      return code - 7;
    }
  `);
  const object = spawnSync(process.execPath, [cli, "run", objectFile], { encoding: "utf8" });
  assert.equal(object.status, 0, object.stderr);
});

test("consumes owned async match expressions without requiring suspension", () => {
  const directory = mkdtempSync("/tmp/z-async-owned-match-expression-");
  const fileName = resolve(directory, "main.zs");
  writeFileSync(fileName, `
    class Session { id: i32; }
    async function main(): i32 {
      const option = Option.some(new Session({ id: 42 }));
      return match (option) {
        some(session) => session.id - 42;
        none => 0;
      };
    }
  `);

  const generated = compileToC(readFileSync(fileName, "utf8"), fileName);
  assert.match(generated, /Z_Option_Session value___z_async_match_subject_/);
  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
});

test("consumes owned async statement matches across suspension", () => {
  const directory = mkdtempSync("/tmp/z-async-owned-statement-match-");
  const fileName = resolve(directory, "main.zs");
  writeFileSync(fileName, `
    import { delay } from "std/time";

    class Session { id: i32; }

    async function main(): i32 {
      const option = Option.some(new Session({ id: 42 }));
      let observed = 0;
      match (option) {
        some(session) => {
          await delay(1);
          observed = session.id;
        }
        none => {
          observed = -1;
        }
      }
      return observed - 42;
    }
  `);

  const generated = compileToC(readFileSync(fileName, "utf8"), fileName);
  assert.match(generated, /Z_Option_Session value___z_async_match_subject_/);
  assert.match(generated, /frame->live___z_async_match_subject_\d+ = true;/);
  assert.match(generated, /frame->value_session = .*data\.some\);/);
  assert.match(generated, /Z_Session_release\(frame->value_session\)/);

  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
});

test("selects nested owned matches in async frames with inner suspension and exact cleanup", () => {
  const directory = mkdtempSync("/tmp/z-async-nested-owned-match-");
  const fileName = resolve(directory, "main.zs");
  try {
    writeFileSync(fileName, `
      import console from "std/console";
      import { delay } from "std/time";
      struct Resource {
        id: i32;
        deinit { console.log(this.id); }
      }
      function source(mode: i32): Option<Resource> throws i32 {
        if (mode == 9) throw 9;
        if (mode == 7) return Option<Resource>.none;
        return Option.some(Resource({ id: 42 }));
      }
      async function choose(input: Result<Option<Resource>, i32>): Resource throws i32 {
        const selected = match (input) {
          success(option) => match (option) {
            some(resource) => { await delay(1); select resource; }
            none => return Resource({ id: 7 });
          }
          failure(code) => throw code;
        };
        return move selected;
      }
      async function main(): i32 {
        const first = attempt await choose(attempt source(42));
        match (first) { success(_) => {} failure(_) => return 1; }
        const second = attempt await choose(attempt source(7));
        match (second) { success(_) => {} failure(_) => return 2; }
        const third = attempt await choose(attempt source(9));
        return match (third) { success(_) => 3; failure(code) => code - 9; };
      }
    `);
    const executed = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8", timeout: 30_000 });
    assert.equal(executed.status, 0, executed.stderr || executed.error?.message);
    assert.equal(executed.stdout, "42\n7\n");
  } finally { rmSync(directory, { recursive: true, force: true }); }
});

test("cancels nested async match payloads exactly once before selection", () => {
  const directory = mkdtempSync("/tmp/z-async-nested-match-cancel-");
  const fileName = resolve(directory, "main.zs");
  try {
    writeFileSync(fileName, `
      import console from "std/console";
      import { delay } from "std/time";
      struct Resource { id: i32; deinit { console.log(this.id); } }
      async function choose(): i32 {
        const source = Option.some(Option.some(Resource({ id: 42 })));
        return match (source) {
          some(inner) => { select match (inner) {
            some(resource) => { await delay(1000); select resource.id; }
            none => -1;
          }; }
          none => -2;
        };
      }
      async function main(): i32 {
        const pending = task choose();
        await delay(1);
        await pending.cancel();
        return 0;
      }
    `);
    const executed = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8", timeout: 30_000 });
    assert.equal(executed.status, 0, executed.stderr || executed.error?.message);
    assert.equal(executed.stdout, "42\n");
  } finally { rmSync(directory, { recursive: true, force: true }); }
});

test("selects from consuming owned async match arms after suspension", () => {
  const directory = mkdtempSync("/tmp/z-async-owned-value-match-");
  const fileName = resolve(directory, "main.zs");
  writeFileSync(fileName, `
    import { delay } from "std/time";

    class Session { id: i32; }

    async function main(): i32 {
      const option = Option.some(new Session({ id: 42 }));
      const observed = match (option) {
        some(session) => {
          await delay(1);
          select session.id;
        }
        none => 0;
      };
      return observed - 42;
    }
  `);

  const generated = compileToC(readFileSync(fileName, "utf8"), fileName);
  assert.match(generated, /Z_Option_Session value___z_async_match_subject_/);
  assert.match(generated, /z_async_schedule_delay/);
  assert.match(generated, /frame->value_observed = .*value_session.*id/);

  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
});

test("runs custom deinit exactly once after transferring an async match payload", () => {
  const directory = mkdtempSync("/tmp/z-async-owned-match-deinit-");
  const fileName = resolve(directory, "main.zs");
  writeFileSync(fileName, `
    import console from "std/console";
    import { delay } from "std/time";

    struct Resource {
      id: i32;
      deinit { console.log(\`released resource \${this.id}\`); }
    }

    enum ResourceState {
      ready Resource,
      empty,
    }

    async function main(): i32 {
      const state = ResourceState.ready(Resource({ id: 42 }));
      return match (state) {
        ready(resource) => {
          await delay(1);
          select resource.id - 42;
        }
        empty => 0;
      };
    }
  `);

  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout, "released resource 42\n");
});

test("returns ARC, String, and owned value results from selected async match arms", () => {
  const directory = mkdtempSync("/tmp/z-async-owned-match-results-");
  const fileName = resolve(directory, "main.zs");
  writeFileSync(fileName, `
    import console from "std/console";
    import { delay } from "std/time";

    class Session {
      id: i32;
      deinit { console.log(\`released selected session \${this.id}\`); }
    }

    struct Resource {
      id: i32;
      deinit { console.log(\`released selected resource \${this.id}\`); }
    }

    enum SessionChoice { available Session, unavailable, }
    enum Source { remote, local, }

    async function chooseSession(): Session {
      const choice = SessionChoice.available(new Session({ id: 20 }));
      return match (choice) {
        available(session) => session;
        unavailable => new Session({ id: 0 });
      };
    }

    async function loadResource(): Resource {
      await delay(1);
      return Resource({ id: 22 });
    }

    async function chooseResource(): Resource {
      return match (Source.remote) {
        remote => await loadResource();
        local => Resource({ id: 0 });
      };
    }

    async function chooseLabel(): String {
      const label: String = match (Source.remote) {
        remote => "selected";
        local => "fallback";
      };
      return label;
    }

    async function main(): i32 {
      const session = await chooseSession();
      const resource = await chooseResource();
      const label = await chooseLabel();
      console.log(label);
      return session.id + resource.id - 42;
    }
  `);

  const source = readFileSync(fileName, "utf8");
  const generated = compileToC(source, fileName);
  assert.match(generated, /frame->result = Z_Session_retain\(frame->value_session\)/);
  assert.match(generated, /frame->live_result = true;/);
  assert.match(generated, /frame->suspend_\d+_live = false/);
  const sessionOffset = source.indexOf("session = await");
  assert.match(hover(source, fileName, sessionOffset + 1)?.contents.value ?? "", /session: Session/);

  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(
    result.stdout,
    "selected\nreleased selected resource 22\nreleased selected session 20\n",
  );
});

test("returns a directly awaited move-only native value from an async match arm", () => {
  const directory = mkdtempSync("/tmp/z-async-native-match-result-");
  const fileName = resolve(directory, "main.zs");
  const header = resolve(projectRoot, "tests/fixtures/move-only.hpp");
  writeFileSync(fileName, `
    import { delay } from "std/time";
    import { zcpp } from ${JSON.stringify(header)};

    enum Source { remote, local, }

    async function load(): zcpp.UniqueValue {
      await delay(1);
      return zcpp.UniqueValue(42);
    }

    async function choose(): zcpp.UniqueValue {
      return match (Source.remote) {
        remote => await load();
        local => zcpp.UniqueValue(0);
      };
    }

    async function main(): i32 {
      const selected = await choose();
      return selected.finish(0) - 42 + zcpp.unique_live();
    }
  `);

  const source = readFileSync(fileName, "utf8");
  const generated = compileToNative(source, fileName).source;
  assert.match(generated, /new \(frame->result\) zcpp::UniqueValue\(z_async_take/);
  assert.match(generated, /frame->suspend_\d+_live = false/);
  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
});

test("cleans owned async match results after later error and cancellation", () => {
  const directory = mkdtempSync("/tmp/z-async-match-result-exits-");
  const fileName = resolve(directory, "main.zs");
  writeFileSync(fileName, `
    import console from "std/console";
    import { delay } from "std/time";

    struct Resource {
      id: i32;
      deinit { console.log(\`released selected result \${this.id}\`); }
    }

    enum Source { ready, empty, }

    async function failAfterSelection(): i32 throws i32 {
      const resource: Resource = match (Source.ready) {
        ready => Resource({ id: 7 });
        empty => Resource({ id: 0 });
      };
      throw resource.id;
    }

    async function holdAfterSelection(): i32 {
      const resource: Resource = match (Source.ready) {
        ready => Resource({ id: 9 });
        empty => Resource({ id: 0 });
      };
      await delay(1000);
      return resource.id;
    }

    async function main(): i32 {
      const observed = attempt await failAfterSelection();
      const code = match (observed) {
        success(value) => value;
        failure(error) => error;
      };
      const task = task holdAfterSelection();
      await delay(5);
      await task.cancel();
      return code - 7;
    }
  `);

  const generated = compileToC(readFileSync(fileName, "utf8"), fileName);
  assert.match(generated, /frame->live_resource = true;/);
  assert.match(generated, /if \(frame->live_resource\)/);
  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout, "released selected result 7\nreleased selected result 9\n");
});

test("cleans selected owned match payloads on async error and cancellation", () => {
  const directory = mkdtempSync("/tmp/z-async-owned-match-exits-");
  const fileName = resolve(directory, "main.zs");
  writeFileSync(fileName, `
    import console from "std/console";
    import { delay } from "std/time";

    class Session {
      id: i32;
      deinit { console.log(\`released match session \${this.id}\`); }
    }

    async function fail(): i32 throws i32 {
      await delay(1);
      throw 7;
    }

    async function propagate(): i32 throws i32 {
      const option = Option.some(new Session({ id: 7 }));
      return match (option) {
        some(session) => {
          select try await fail();
        }
        none => 0;
      };
    }

    async function hold(): i32 {
      const option = Option.some(new Session({ id: 9 }));
      return match (option) {
        some(session) => {
          await delay(1000);
          select session.id;
        }
        none => 0;
      };
    }

    async function main(): i32 {
      const observed = attempt await propagate();
      const code = match (observed) {
        success(value) => value;
        failure(error) => error;
      };
      const task = task hold();
      await delay(5);
      await task.cancel();
      return code - 7;
    }
  `);

  const source = readFileSync(fileName, "utf8");
  const generated = compileToC(source, fileName);
  assert.match(generated, /frame->cancel_children = true;/);
  assert.match(generated, /if \(frame->live_session\)/);
  const sessionUse = source.indexOf("session.id");
  assert.match(hover(source, fileName, sessionUse + 1)?.contents.value ?? "", /session: Session/);

  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout, "released match session 7\nreleased match session 9\n");
});

test("keeps consuming async object patterns live through nested loop control", () => {
  const directory = mkdtempSync("/tmp/z-async-owned-match-loop-");
  const fileName = resolve(directory, "main.zs");
  writeFileSync(fileName, `
    import console from "std/console";
    import { delay } from "std/time";

    class Session {
      id: i32;
      deinit { console.log(\`released loop session \${this.id}\`); }
    }

    struct Delivery {
      session: Session;
      adjustment: i32;
    }

    enum DeliveryState {
      ready Delivery,
      empty,
    }

    async function main(): i32 {
      let observed = 0;
      while (true) {
        match (DeliveryState.ready(Delivery({
          session: new Session({ id: 40 }),
          adjustment: 2,
        }))) {
          ready({ session, adjustment }) => {
            while (true) {
              await delay(1);
              break;
            }
            observed = session.id + adjustment;
            break;
          }
          empty => break;
        }
      }
      return observed - 42;
    }
  `);

  const generated = compileToC(readFileSync(fileName, "utf8"), fileName);
  assert.match(generated, /Z_Session \* value_session/);
  assert.match(generated, /Z_Session_release/);
  const result = spawnSync(process.execPath, [cli, "run", fileName], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout, "released loop session 40\n");
});
