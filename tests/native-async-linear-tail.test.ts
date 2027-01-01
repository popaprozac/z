import {
  assert, cli, compileToC, mkdtempSync, projectRoot, readFileSync,
  resolve, rmSync, spawnSync, test, writeFileSync,
} from "./support/bootstrap.ts";

const fixture = resolve(projectRoot, "tests/fixtures/async-linear-tail.zs");
let cached: string | undefined;
function emit(): string {
  if (cached !== undefined) return cached;
  const emitted = spawnSync(process.execPath, [cli, "self-host-emit", fixture], {
    encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(emitted.status, 0, emitted.stderr || String(emitted.error));
  return cached = emitted.stdout;
}

function execute(source: string, expected?: string): string {
  const directory = mkdtempSync("/tmp/z-linear-tail-");
  try {
    const binary = resolve(directory, "program");
    const compiled = spawnSync("clang", ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror",
      "-O1", "-fsanitize=undefined", "-fno-sanitize-recover=all", "-", "-o", binary,
      ...(process.platform === "darwin" ? ["-framework", "CoreFoundation"] : ["-pthread"])],
      { input: source, encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
    assert.equal(compiled.status, 0, compiled.stderr);
    const result = spawnSync(binary, [], { encoding: "utf8", timeout: 5_000, killSignal: "SIGKILL" });
    assert.equal(result.status, 0, result.stderr || String(result.error));
    if (expected !== undefined) assert.equal(result.stdout, expected);
    return result.stdout;
  } finally { rmSync(directory, { recursive: true, force: true }); }
}

let cachedReturnedMatch: string | undefined;
let cachedDestructured: string | undefined;
test("observes readonly class collection fields without duplicating their owner across await", () => {
  const input = resolve(projectRoot, "tests/fixtures/async-readonly-field-observation.zs");
  execute(compileToC(readFileSync(input, "utf8"), input), "");
  const emitted = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(emitted.status, 0, emitted.stderr || String(emitted.error));
  execute(emitted.stdout, "");
}, 240_000);

function emitDestructured(): string {
  if (cachedDestructured !== undefined) return cachedDestructured;
  const input = resolve(projectRoot, "tests/fixtures/async-destructured-locals.zs");
  const emitted = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(emitted.status, 0, emitted.stderr || String(emitted.error));
  return cachedDestructured = emitted.stdout;
}

test("stores destructured root owners across native continuation states", () => {
  const input = resolve(projectRoot, "tests/fixtures/async-destructured-locals.zs");
  execute(compileToC(readFileSync(input, "utf8"), input), "");
  const emitted = emitDestructured();
  const source = emitted.replace("void Z_Resource_deinit(Z_Resource *self) {", "$& if (self->name_.length != 0) ++drops;");
  assert.notEqual(source, emitted);
  execute(`static int drops;\n#define main fixture_main\n${source}\n#undef main
int main(void) {
  const int status = fixture_main();
  if (status != 0 || drops != 18) { fprintf(stderr, "status=%d drops=%d\\n", status, drops); return 1; }
  return 0;
}`, "");
}, 240_000);

test("destroys every initialized destructured owner when a continuation is cancelled or dropped", () => {
  let source = emitDestructured();
  const start = source.match(/static Z_AsyncInvocation (\w+_start)\(void \*context_, Z_AsyncExecutor \*executor, bool argument0_, bool argument1_\)/)?.[1];
  assert.ok(start, "startup frame");
  const owners = source.match(/\(Z_Resource\)\{\.name_ = Z_STRING_LITERAL\("(?:used|retained|later|last|unselected)"\)\}/g);
  assert.ok(owners && owners.length >= 4, "known owned initializers");
  source = source.replace(/\(Z_Resource\)\{\.name_ = Z_STRING_LITERAL\("(?:used|retained|later|last|unselected)"\)\}/g, "(recordOwner(), $&)")
    .replace("void Z_Resource_deinit(Z_Resource *self) {", "$& if (self->name_.length != 0) ++drops;");
  execute(`static int created, drops;\nstatic void recordOwner(void) { ++created; }\n#define main fixture_main\n${source}\n#undef main
int main(void) {
  for (int mode = 0; mode < 3; ++mode) for (int early = 0; early < 2; ++early)
    for (int fail = 0; fail < 2; ++fail) for (int steps = 0; steps < 20; ++steps) {
      Z_AsyncExecutor executor = {0};
      created = drops = 0;
      Z_AsyncInvocation parent = ${start}(NULL, &executor, early, fail);
      if (mode != 0 || steps > 0) z_stage1_async_enqueue(&executor, parent.task);
      for (int tick = 0; tick < steps && !parent.task->completed; ++tick)
        if (!z_stage1_async_drive_one(&executor)) return 1;
      if (mode == 2) {
        z_stage1_async_request_cancel(parent.task);
        for (int tick = 0; !parent.task->completed; ++tick)
          if (tick > 40 || !z_stage1_async_drive_one(&executor)) return 2;
      }
      parent.destroy(parent.task);
      if (created != drops || executor.head != NULL || executor.tail != NULL) {
        fprintf(stderr, "mode=%d early=%d fail=%d steps=%d created=%d drops=%d\\n", mode, early, fail, steps, created, drops);
        return 3;
      }
    }
  return 0;
}`, "");
}, 240_000);

function emitReturnedMatch(): string {
  if (cachedReturnedMatch !== undefined) return cachedReturnedMatch;
  const input = resolve(projectRoot, "tests/fixtures/async-returned-match.zs");
  const emitted = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(emitted.status, 0, emitted.stderr || String(emitted.error));
  return cachedReturnedMatch = emitted.stdout;
}

test("returns awaited values from nested match arms with owned payloads and typed failures", () => {
  const input = resolve(projectRoot, "tests/fixtures/async-returned-match.zs");
  const expected = "released first\nreleased second\n";
  execute(compileToC(readFileSync(input, "utf8"), input), expected);
  execute(emitReturnedMatch(), expected);
}, 240_000);

test("cleans nested match owners after cancellation and cold or active frame destruction", () => {
  let source = emitReturnedMatch();
  const start = source.match(/static Z_AsyncInvocation (\w+_start)\(void \*context_, Z_AsyncExecutor \*executor, (Z_\w*Option\w*) argument0_, bool argument1_\)/);
  assert.ok(start, "owned Option<Readiness> startup frame");
  source = source.replace("void Z_Message_deinit(Z_Message *self) {", "$& ++messageDrops;")
    .replace("void Z_Failure_deinit(Z_Failure *self) {", "$& ++errorDrops;");
  execute(`static int messageDrops, errorDrops;
#define main z_fixture_main\n${source}\n#undef main
int main(void) {
  for (int mode = 0; mode < 3; ++mode) {
    for (int fail = 0; fail < 2; ++fail) {
      for (int steps = 0; steps < 16; ++steps) {
        Z_AsyncExecutor executor = {0};
        messageDrops = errorDrops = 0;
        Z_AsyncInvocation parent = ${start[1]}(NULL, &executor,
          (${start[2]}){ .tag = ${start[2]}Tag_some,
            .payload.some = (Z_Readiness){ .tag = Z_ReadinessTag_primary,
              .payload.primary_ = (Z_Message){ .text_ = Z_STRING_LITERAL("owned") } } }, fail);
        if (mode != 0 || steps > 0) z_stage1_async_enqueue(&executor, parent.task);
        for (int step = 0; step < steps && !parent.task->completed; ++step) {
          if (!z_stage1_async_drive_one(&executor)) return 1;
        }
        if (mode == 2) {
          const bool completed = parent.task->completed;
          z_stage1_async_request_cancel(parent.task);
          for (int tick = 0; !parent.task->completed; ++tick)
            if (tick > 30 || !z_stage1_async_drive_one(&executor)) return 2;
          if (!completed && !parent.task->cancelled) return 3;
        }
        parent.destroy(parent.task);
        if (messageDrops != 1 || errorDrops > fail || executor.head != NULL || executor.tail != NULL) {
          fprintf(stderr, "mode=%d fail=%d steps=%d drops=%d/%d\\n", mode, fail, steps, messageDrops, errorDrops);
          return 4;
        }
      }
    }
  }
  return 0;
}`, "released owned\n".repeat(96));
}, 240_000);

test("preserves select blocks and borrowed match payloads across terminal child awaits", () => {
  const directory = mkdtempSync("/tmp/z-returned-match-shapes-");
  try {
    const input = resolve(directory, "main.zs");
    const source = readFileSync(resolve(projectRoot, "tests/fixtures/async-returned-match.zs"), "utf8");
    const borrowed = source.replace("serve(message: Message", "serve(in message: Message")
      .replace("try await serve(move message, fail);", "{ select try await serve(in message, fail); }");
    const empty = source.replace("primary Message,", "primary,")
      .replace("primary(message) => try await serve(move message, fail);", 'primary => try await serve(Message({ text: "child" }), fail);')
      .replace(/Readiness.primary\(Message\(\{ text: "(?:first|second)" \}\)\)/g, "Readiness.primary");
    for (const [program, expected] of [[borrowed, "released first\nreleased second\n"], [empty, "released child\n".repeat(2)]]) {
      execute(compileToC(program!, input), expected);
      writeFileSync(input, program!);
      const emitted = spawnSync(process.execPath, [cli, "self-host-emit", input], {
        encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
      });
      assert.equal(emitted.status, 0, emitted.stderr || String(emitted.error));
      execute(emitted.stdout, expected);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

let cachedScopeSource: string | undefined;
function emitScopeJoin(): string {
  if (cachedScopeSource !== undefined) return cachedScopeSource;
  const input = resolve(projectRoot, "tests/fixtures/async-linear-scope-join.zs");
  const emitted = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(emitted.status, 0, emitted.stderr || String(emitted.error));
  return cachedScopeSource = emitted.stdout;
}

let cachedOwnedScopeSource: string | undefined;
function emitOwnedScope(): string {
  if (cachedOwnedScopeSource !== undefined) return cachedOwnedScopeSource;
  const input = resolve(projectRoot, "tests/fixtures/async-linear-owned-scope.zs");
  const emitted = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(emitted.status, 0, emitted.stderr || String(emitted.error));
  return cachedOwnedScopeSource = emitted.stdout;
}

let cachedThreadSource: string | undefined;
function emitThreadJoin(): string {
  if (cachedThreadSource !== undefined) return cachedThreadSource;
  const input = resolve(projectRoot, "tests/fixtures/async-linear-thread-join.zs");
  const emitted = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(emitted.status, 0, emitted.stderr || String(emitted.error));
  return cachedThreadSource = emitted.stdout;
}

test("joins native worker cancellation after an owned result without cancelling its parent", () => {
  const input = resolve(projectRoot, "tests/fixtures/async-linear-thread-join.zs");
  const expected = "released parent\nreleased continuation\nreleased parent\n".repeat(2);
  execute(compileToC(readFileSync(input, "utf8"), input), expected);
  const source = emitThreadJoin();
  assert.match(source, /frame->child = z_stage1_async_thread_join_Task_String_start/);
  execute(source, expected);
}, 240_000);

test("drains native workers before frame owners on cancellation, early exit, and active destruction", () => {
  let source = emitThreadJoin();
  const start = source.match(/static Z_AsyncInvocation (\w+_start)\(void \*context_, Z_AsyncExecutor \*executor, bool argument0_, bool argument1_, Z_Message argument2_\)/)?.[1];
  assert.ok(start, "startup frame retains owned input and native worker");
  for (const anchor of ["storage->finished = true;", "free(task->storage);",
    "storage->owner_thread = pthread_self();", "void Z_Guard_deinit(Z_Guard *self) {"]) {
    assert.ok(source.includes(anchor), anchor);
  }
  source = source
    .replace("storage->owner_thread = pthread_self();", "$& ++createdWorkers; atomic_fetch_add(&activeWorkers, 1);")
    .replace("storage->finished = true;", "atomic_fetch_sub(&activeWorkers, 1); $&")
    .replace("free(task->storage);", "++joinedWorkers; $&")
    .replace("void Z_Guard_deinit(Z_Guard *self) {",
      "$& if (atomic_load(&activeWorkers) != 0 || createdWorkers != joinedWorkers) abort(); ++guardDrops;")
    .replace("void Z_Message_deinit(Z_Message *self) {", "$& ++messageDrops;")
    .replace("void Z_Failure_deinit(Z_Failure *self) {", "$& ++errorDrops;");
  execute(`#include <stdatomic.h>
static _Atomic int activeWorkers;
static int createdWorkers, joinedWorkers, guardDrops, messageDrops, errorDrops;
#define main z_fixture_main\n${source}\n#undef main
int main(void) {
  for (int mode = 0; mode < 3; ++mode) {
    for (int early = 0; early <= 1; ++early) {
      for (int fail = 0; fail <= 1; ++fail) {
        for (int steps = 0; steps <= 24; ++steps) {
          Z_AsyncExecutor executor = {0};
          z_stage1_async_executor_init_external(&executor);
          createdWorkers = joinedWorkers = guardDrops = messageDrops = errorDrops = 0;
          Z_AsyncInvocation parent = ${start}(NULL, &executor, early, fail,
            (Z_Message){ .text_ = Z_STRING_LITERAL("owned") });
          if (mode != 0 || steps != 0) z_stage1_async_enqueue(&executor, parent.task);
          for (int step = 0; step < steps && !parent.task->completed; ++step) {
            if (!z_stage1_async_drive_one(&executor)) return 1;
          }
          if (mode == 2) {
            const bool alreadyCompleted = parent.task->completed;
            z_stage1_async_request_cancel(parent.task);
            for (int tick = 0; !parent.task->completed; ++tick)
              if (tick > 80 || !z_stage1_async_drive_one(&executor)) return 2;
            if (!alreadyCompleted && !parent.task->cancelled) return 3;
          }
          parent.destroy(parent.task);
          if (atomic_load(&activeWorkers) != 0 || createdWorkers != joinedWorkers
            || createdWorkers != (steps == 0 ? 0 : 1)
            || guardDrops < (steps == 0 ? 0 : 1)
            || messageDrops != (steps == 0 ? 1 : 2) || errorDrops > fail) {
            fprintf(stderr, "mode=%d early=%d fail=%d steps=%d workers=%d/%d guards=%d messages=%d errors=%d\\n",
              mode, early, fail, steps, createdWorkers, joinedWorkers, guardDrops, messageDrops, errorDrops);
            return 4;
          }
          if (executor.head != NULL || executor.tail != NULL) return 5;
          z_stage1_async_executor_destroy_external(&executor);
        }
      }
    }
  }
  return 0;
}`);
}, 240_000);

test("composes native-thread joins independently of TaskScope and through main-bound methods", () => {
  const directory = mkdtempSync("/tmp/z-linear-worker-shapes-");
  try {
    const input = resolve(directory, "main.zs");
    const fixtureSource = readFileSync(resolve(projectRoot, "tests/fixtures/async-linear-thread-join.zs"), "utf8");
    const withoutScope = fixtureSource.replace(", TaskScope", "")
      .replace("  const updates = new TaskScope();\n", "")
      .replace("  await updates.cancel();\n", "");
    const mainMethod = withoutScope.replace("thread as threads", "thread").replaceAll("threads.spawn", "thread.spawn")
      .replace("async function startup(", "readonly class Reader {\n@thread(main)\nasync function startup(")
      .replace("\nfunction inspect(", "\n}\nfunction inspect(")
      .replace("async function main(): i32 {", "@thread(main)\nasync function main(): i32 {\n  const reader = new Reader({});")
      .replaceAll("attempt await startup(", "attempt await reader.startup(");
    const mainHop = withoutScope.replace("thread as threads", "thread").replaceAll("threads.spawn", "thread.spawn")
      .replace("async function startup(", "@thread(main)\nfunction publish(value: String): String { return value; }\n@thread(main)\nasync function startup(")
      .replace("async (): String => await listen()", "async (): String => await publish(\"worker result\")")
      .replace("async function main(): i32 {", "@thread(main)\nasync function main(): i32 {");
    const expected = "released parent\nreleased continuation\nreleased parent\n".repeat(2);
    for (const source of [withoutScope, mainMethod, ...(process.platform === "darwin" ? [mainHop] : [])]) {
      execute(compileToC(source, input), expected);
      writeFileSync(input, source);
      const emitted = spawnSync(process.execPath, [cli, "self-host-emit", input], {
        encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
      });
      assert.equal(emitted.status, 0, emitted.stderr || String(emitted.error));
      execute(emitted.stdout, expected);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("keeps a cold or externally waiting native join alive until worker completion", () => {
  let source = emitThreadJoin();
  // The worker helper is named after its function's generated identity.
  const helper = source.match(/static Z_Task_String (z_stage1_thread_spawn_(?:_?_z_(?:module|function)_\d+_)*startup_\d+)\(void\);/)?.[1];
  assert.ok(helper);
  const body = `static Z_String ${helper}_body(Z_Task_StringStorage *_z_stage1_task_storage) {`;
  assert.ok(source.includes(body));
  source = source.replace(body, `${body}
    while (!Z_Task_String_is_cancellation_requested(_z_stage1_task_storage)) {
      struct timespec pause = {0, 1000000}; nanosleep(&pause, NULL);
    }`);
  execute(`#include <time.h>
#define main z_fixture_main\n${source}\n#undef main
int main(void) {
  for (int mode = 0; mode < 2; ++mode) {
    for (int run = 0; run < 32; ++run) {
      Z_AsyncExecutor executor = {0};
      z_stage1_async_executor_init_external(&executor);
      Z_Task_String worker = ${helper}();
      Z_AsyncInvocation join = z_stage1_async_thread_await_Task_String_start(&executor, &worker);
      if (mode != 0) {
        z_stage1_async_enqueue(&executor, join.task);
        if (!z_stage1_async_run_one(&executor) || !join.task->external_completion) return 1;
      }
      join.destroy(join.task);
      Z_Task_String_deinit(&worker);
      if (executor.head != NULL || executor.tail != NULL) return 2;
      z_stage1_async_executor_destroy_external(&executor);
    }
  }
  return 0;
}`, "");
}, 240_000);

test("implicitly joins continuation-owned scopes on return and propagated error", () => {
  const input = resolve(projectRoot, "tests/fixtures/async-linear-owned-scope.zs");
  const expected = "released parent\n".repeat(4);
  execute(compileToC(readFileSync(input, "utf8"), input), expected);
  const source = emitOwnedScope();
  assert.match(source, /_z_scope_unwind:/);
  assert.match(source, /Z_TaskScope_retain\(.*_z_stage1_frame_binding_/);
  execute(source, expected);
}, 240_000);

test("releases every reference to a scope and its controls that are passed on by value", () => {
  // A TaskScope or TaskControl binding stays usable after it is passed on,
  // returned, or captured: the destination takes a reference of its own and
  // the source still releases its. Dropping the source's release leaked one
  // reference for each such use.
  const input = resolve(projectRoot, "tests/fixtures/native-scope-handle-references.zs");
  const emitted = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(emitted.status, 0, emitted.stderr || String(emitted.error));
  const source = emitted.stdout
    .replace("scope->refcount = 1;", "scope->refcount = 1; ++createdScopes;")
    .replace("free(scope);", "++releasedScopes; free(scope);")
    .replace("control->refcount = 1;", "control->refcount = 1; ++createdControls;")
    .replace("free(control);", "++releasedControls; free(control);");
  for (const counter of ["createdScopes", "releasedScopes", "createdControls", "releasedControls"]) {
    assert.ok(source.includes(`++${counter};`), counter);
  }
  execute(`static int createdScopes, releasedScopes, createdControls, releasedControls;
#define main z_fixture_main\n${source}\n#undef main
int main(void) {
  if (z_fixture_main() != 0) return 1;
  if (createdScopes != 1 || releasedScopes != 1) return 2;
  if (createdControls != 4 || releasedControls != 4) return 3;
  return 0;
}
`, "job 1\njob 2\njob 3\njob 4\naccepted true true true true\n");
}, 240_000);

test("cancels and drains locally owned scopes before releasing the parent at every suspension", () => {
  let source = emitOwnedScope();
  const start = source.match(/static Z_AsyncInvocation (\w+_start)\(void \*context_, Z_AsyncExecutor \*executor, bool argument0_, bool argument1_, Z_Message argument2_\)/)?.[1];
  assert.ok(start, "startup frame with owned input and two local scopes");
  source = source
    .replace("scope->refcount = 1;", "scope->refcount = 1; ++createdScopes;")
    .replace("free(scope);", "++releasedScopes; free(scope);")
    .replace("scope->pending += 1;", "scope->pending += 1; ++activeJobs;")
    .replace("scope->pending -= 1;", "scope->pending -= 1; --activeJobs; ++finishedJobs;")
    .replace("void Z_Guard_deinit(Z_Guard *self) {", "void Z_Guard_deinit(Z_Guard *self) { if (activeJobs != 0) abort(); ++guardDrops;")
    .replace("void Z_Message_deinit(Z_Message *self) {", "void Z_Message_deinit(Z_Message *self) { ++messageDrops;")
    .replace("void Z_Failure_deinit(Z_Failure *self) {", "void Z_Failure_deinit(Z_Failure *self) { ++errorDrops;");
  execute(`static int createdScopes, releasedScopes, activeJobs, finishedJobs, guardDrops, messageDrops, errorDrops;
#define main z_fixture_main\n${source}\n#undef main
int main(void) {
  for (int mode = 0; mode < 3; ++mode) {
    for (int early = 0; early <= 1; ++early) {
      for (int fail = 0; fail <= 1; ++fail) {
        for (int steps = 0; steps <= 40; ++steps) {
          // Scheduling on a scope gives the runtime cross-thread executors.
          Z_AsyncExecutor executor = {0};
          z_stage1_async_executor_init_external(&executor);
          createdScopes = releasedScopes = activeJobs = finishedJobs = guardDrops = messageDrops = errorDrops = 0;
          Z_AsyncInvocation parent = ${start}(NULL, &executor, early, fail,
            (Z_Message){ .text_ = Z_STRING_LITERAL("owned") });
          if (mode != 0 || steps != 0) z_stage1_async_enqueue(&executor, parent.task);
          for (int step = 0; step < steps && !parent.task->completed; ++step) {
            if (!z_stage1_async_run_one(&executor)) break;
          }
          if (mode == 2) {
            const bool alreadyCompleted = parent.task->completed;
            z_stage1_async_request_cancel(parent.task);
            for (int tick = 0; !parent.task->completed; ++tick)
              if (tick > 80 || !z_stage1_async_drive_one(&executor)) return 1;
            if (!alreadyCompleted && !parent.task->cancelled) return 2;
          }
          // Both cold and active destruction must drain the same unwind path.
          parent.destroy(parent.task);
          if (activeJobs != 0 || createdScopes != releasedScopes
            || finishedJobs != createdScopes || guardDrops != (steps == 0 ? 0 : 1)) {
            fprintf(stderr, "mode=%d early=%d fail=%d steps=%d created=%d released=%d jobs=%d finished=%d guards=%d\\n",
              mode, early, fail, steps, createdScopes, releasedScopes, activeJobs, finishedJobs, guardDrops);
            return 3;
          }
          if (messageDrops != (steps == 0 ? 1 : 2) || errorDrops > fail) return 4;
          if (executor.head != NULL || executor.tail != NULL || executor.timers != NULL) return 5;
          z_stage1_async_executor_destroy_external(&executor);
        }
      }
    }
  }
  return 0;
}`);
}, 240_000);

test("native re-entry schedules scope work while an outer Z poll is inside a host call", () => {
  let source = emitOwnedScope();
  const implementation = /static int32_t (__z_c_impl_\w*nativeEcho)\(int32_t value_\) \{/;
  assert.match(source, implementation);
  source = source.replace(implementation, "$& if (z_stage1_current_executor != NULL) abort(); boundaryHook();");
  execute(`static void (*boundaryHook)(void);
#define main z_fixture_main\n${source}\n#undef main
static int finished;
static Z_TaskScope *scope;
static Z_TaskControl *callbackControl;
static void test_poll(Z_AsyncTask *task) { ++finished; task->completed = true; }
static void test_destroy(Z_AsyncTask *task) { if (!task->completed) abort(); free(task); }
static Z_AsyncInvocation test_start(void *context, Z_AsyncExecutor *executor) {
  (void)context;
  Z_AsyncTask *task = calloc(1, sizeof(*task));
  task->poll = test_poll; task->executor = executor;
  return (Z_AsyncInvocation){ .task = task, .destroy = test_destroy };
}
static void native_callback(void) {
  callbackControl = z_stage1_task_scope_spawn_async(scope, test_start, NULL, NULL);
}
int main(void) {
  Z_AsyncExecutor executor = {0};
  z_stage1_async_executor_init_external(&executor);
  scope = z_stage1_task_scope_new(&executor);
  boundaryHook = native_callback;
  z_stage1_current_executor = &executor;
  Z_TaskControl *direct = z_stage1_task_scope_spawn_async(scope, test_start, NULL, NULL);
  if (finished != 0) return 1; // Normal polling admits work without recursion.
  if (nativeEcho(42) != 42 || finished != 2) return 2;
  if (z_stage1_current_executor != &executor) return 3; // Native entry restored it.
  z_stage1_current_executor = NULL;
  z_stage1_task_scope_join(scope, false);
  Z_TaskControl_release(direct); Z_TaskControl_release(callbackControl);
  if (scope->refcount != 1 || executor.head != NULL || executor.timers != NULL) return 4;
  Z_TaskScope_release(scope);
  z_stage1_async_executor_destroy_external(&executor);
  return 0;
}`);
}, 240_000);

test("preserves owned success and failure through sequential TaskScope joins", () => {
  const input = resolve(projectRoot, "tests/fixtures/async-linear-scope-join.zs");
  const expected = "released parent\n" + ("before close\nbetween joins\nafter cancel\n"
    + "released continuation\nreleased parent\n").repeat(2);
  execute(compileToC(readFileSync(input, "utf8"), input), expected);
  const source = emitScopeJoin();
  assert.match(source, /frame->child = z_stage1_task_scope_join_start/);
  execute(source, expected);
}, 240_000);

test("TaskScope join waiters suspend, fan out, cancel, and retain their scope through destruction", () => {
  let source = emitScopeJoin();
  const start = source.match(/static Z_AsyncInvocation (\w+_start)\(void \*context_, Z_AsyncExecutor \*executor, bool argument0_, bool argument1_, Z_Message argument2_, Z_TaskScope \* argument3_\)/)?.[1];
  assert.ok(start, "owned startup with a TaskScope parameter");
  source = source.replace("void Z_Message_deinit(Z_Message *self) {", "void Z_Message_deinit(Z_Message *self) { ++messageDrops;")
    .replace("void Z_Failure_deinit(Z_Failure *self) {", "void Z_Failure_deinit(Z_Failure *self) { ++errorDrops;")
    .replace("void Z_Guard_deinit(Z_Guard *self) {", "void Z_Guard_deinit(Z_Guard *self) { if (joining && finished != 1) abort();");
  const output = execute(`static int messageDrops, errorDrops, finished;\nstatic _Bool joining;
#define main z_fixture_main\n${source}\n#undef main
static int destroyed, released;
typedef struct TestChild { Z_AsyncTask task; bool entered; } TestChild;
static TestChild *active;
static void test_poll(Z_AsyncTask *task) {
  TestChild *child = (TestChild *)task;
  if (!child->entered) { child->entered = true; return; }
  ++finished;
  task->cancelled = task->cancellation_requested;
  task->completed = true;
}
static void test_cancel(Z_AsyncTask *task) {
  if (!task->queued) z_stage1_async_enqueue(task->executor, task);
}
static void test_destroy(Z_AsyncTask *task) {
  if (!task->completed) abort();
  ++destroyed; active = NULL; free(task);
}
static void test_release(void *context) { if (context != &released) abort(); ++released; }
static Z_AsyncInvocation test_start(void *context, Z_AsyncExecutor *executor) {
  if (context != &released) abort();
  active = calloc(1, sizeof(*active));
  active->task.poll = test_poll; active->task.request_cancel = test_cancel;
  active->task.executor = executor;
  return (Z_AsyncInvocation){ .task = &active->task, .destroy = test_destroy };
}
int main(void) {
  for (int mode = 0; mode < 6; ++mode) {
    Z_AsyncExecutor executor = {0};
    Z_TaskScope *scope = z_stage1_task_scope_new(mode == 5 ? NULL : &executor);
    finished = destroyed = released = 0;
    Z_TaskControl *control = z_stage1_task_scope_spawn_async(scope, test_start, &released, test_release);
    if (!control->accepted || scope->pending != 1 || active == NULL) return 1;
    Z_AsyncInvocation first = z_stage1_task_scope_join_start(scope, mode == 1 || mode == 5, &executor);
    if (mode == 3) {
      // Cold destruction must close admission and join admitted work too.
      first.destroy(first.task);
    } else {
      z_stage1_async_enqueue(&executor, first.task);
      if (!z_stage1_async_run_one(&executor)) return 2;
      if (mode != 1 && mode != 5 && (first.task->completed || scope->join_waiters == NULL)) return 3;
      if (mode == 0) {
        // A second waiter must not overwrite the first one.
        Z_AsyncInvocation second = z_stage1_task_scope_join_start(scope, false, &executor);
        z_stage1_async_enqueue(&executor, second.task);
        if (!z_stage1_async_run_one(&executor)) return 4;
        if (z_stage1_async_run_one(&executor)) return 5; // no busy polling
        z_stage1_async_enqueue(&executor, &active->task);
        for (int ticks = 0; !first.task->completed || !second.task->completed; ++ticks)
          if (ticks > 12 || !z_stage1_async_run_one(&executor)) return 6;
        second.destroy(second.task);
      } else if (mode == 2) {
        z_stage1_async_request_cancel(first.task);
      }
      if (mode != 4) {
        for (int ticks = 0; !first.task->completed; ++ticks)
          if (ticks > 12 || !z_stage1_async_run_one(&executor)) return 7;
        if (mode == 2 && !first.task->cancelled) return 8;
      }
      // Mode 4 drops the active waiter while its child is still suspended.
      first.destroy(first.task);
    }
    if (finished != 1 || destroyed != 1 || released != 1 || scope->pending != 0
      || scope->join_waiters != NULL || scope->jobs != NULL || !scope->closing) return 9;
    Z_TaskControl *rejected = z_stage1_task_scope_spawn_async(scope, test_start, &released, test_release);
    if (rejected->accepted || released != 2) return 10;
    Z_TaskControl_release(rejected);
    Z_TaskControl_release(control);
    if (scope->refcount != 1) return 11;
    Z_TaskScope_release(scope);
    if (executor.head != NULL || executor.tail != NULL) return 12;
  }
  for (int fail = 0; fail <= 1; ++fail) {
    for (int steps = 0; steps <= 18; ++steps) {
      Z_AsyncExecutor executor = {0};
      Z_TaskScope *scope = z_stage1_task_scope_new(&executor);
      finished = destroyed = released = messageDrops = errorDrops = 0;
      joining = false;
      Z_TaskControl *control = z_stage1_task_scope_spawn_async(scope, test_start, &released, test_release);
      Z_AsyncInvocation parent = ${start}(NULL, &executor, false, fail,
        (Z_Message){ .text_ = Z_STRING_LITERAL("owned") }, Z_TaskScope_retain(scope));
      z_stage1_async_enqueue(&executor, parent.task);
      for (int tick = 0; tick < steps && !parent.task->completed; ++tick) {
        if (!z_stage1_async_run_one(&executor)) break;
      }
      joining = scope->join_waiters != NULL;
      z_stage1_async_request_cancel(parent.task);
      for (int tick = 0; !parent.task->completed; ++tick)
        if (tick > 40 || !z_stage1_async_drive_one(&executor)) return 13;
      if (!parent.task->cancelled) return 14;
      parent.destroy(parent.task);
      // Cancellation before the join was reached does not close a passed-in
      // scope. The caller still owns it and must finish its independent jobs.
      if (scope->pending != 0) z_stage1_task_scope_join(scope, true);
      Z_TaskControl_release(control);
      if (messageDrops != (steps == 0 ? 1 : 2) || errorDrops > fail
        || finished != 1 || destroyed != 1 || released != 1 || scope->refcount != 1
        || scope->join_waiters != NULL || executor.head != NULL || executor.tail != NULL) return 15;
      Z_TaskScope_release(scope);
    }
  }
  // A naturally completing pending scope resumes the actual Z continuation,
  // without recomputing the owned Result or its side effects.
  for (int fail = 0; fail <= 1; ++fail) {
    Z_AsyncExecutor executor = {0};
    Z_TaskScope *scope = z_stage1_task_scope_new(&executor);
    finished = destroyed = released = messageDrops = errorDrops = 0;
    joining = false;
    Z_TaskControl *control = z_stage1_task_scope_spawn_async(scope, test_start, &released, test_release);
    Z_AsyncInvocation parent = ${start}(NULL, &executor, false, fail,
      (Z_Message){ .text_ = Z_STRING_LITERAL("owned") }, Z_TaskScope_retain(scope));
    z_stage1_async_enqueue(&executor, parent.task);
    for (int tick = 0; z_stage1_async_run_one(&executor); ++tick) if (tick > 30) return 16;
    if (parent.task->completed || scope->join_waiters == NULL || active == NULL) return 17;
    joining = true;
    z_stage1_async_enqueue(&executor, &active->task);
    for (int tick = 0; !parent.task->completed; ++tick)
      if (tick > 30 || !z_stage1_async_run_one(&executor)) return 18;
    if (parent.task->cancelled) return 19;
    parent.destroy(parent.task);
    Z_TaskControl_release(control);
    if (messageDrops != 2 || errorDrops != fail || finished != 1 || destroyed != 1
      || scope->refcount != 1 || executor.head != NULL || executor.tail != NULL) return 20;
    Z_TaskScope_release(scope);
  }
  return 0;
}`);
  assert.equal(output.match(/between joins/g)?.length, 2);
  assert.equal(output.match(/after cancel/g)?.length, 2);
}, 240_000);

test("frees each TaskScope job as it finishes, though nothing joins the scope", () => {
  execute(`#define main z_fixture_main\n${emitScopeJoin()}\n#undef main
static int finished, released;
static void test_poll(Z_AsyncTask *task) { ++finished; task->completed = true; }
static void test_destroy(Z_AsyncTask *task) { if (!task->completed) abort(); free(task); }
static void test_release(void *context) { if (context != &released) abort(); ++released; }
static Z_AsyncInvocation test_start(void *context, Z_AsyncExecutor *executor) {
  if (context != &released) abort();
  Z_AsyncTask *task = calloc(1, sizeof(*task));
  task->poll = test_poll; task->executor = executor;
  return (Z_AsyncInvocation){ .task = task, .destroy = test_destroy };
}
// Submitted from inside the scope's executor, a job waits in its queue.
static Z_TaskControl *submit(Z_TaskScope *scope, Z_AsyncExecutor *executor) {
  z_stage1_current_executor = executor;
  Z_TaskControl *control = z_stage1_task_scope_spawn_async(scope, test_start, &released, test_release);
  z_stage1_current_executor = NULL;
  return control;
}
int main(void) {
  Z_AsyncExecutor executor = {0};
  Z_TaskScope *scope = z_stage1_task_scope_new(&executor);
  // One control kept past its job's end; the others dropped before theirs.
  Z_TaskControl *held = submit(scope, &executor);
  for (int i = 0; i < 1000; ++i) Z_TaskControl_release(submit(scope, &executor));
  if (scope->pending != 1001 || scope->jobs == NULL) return 1;
  while (z_stage1_async_run_one(&executor)) {}
  if (finished != 1001 || released != 1001 || scope->pending != 0 || scope->closing || scope->jobs != NULL) return 2;
  if (held->job != NULL || z_stage1_task_control_request_cancel(held) || held->cancellation_requested) return 3;
  // A job another thread pins as it retires stays listed until that pin goes.
  Z_TaskControl *pinned = submit(scope, &executor);
  Z_TaskScopeJob *job = pinned->job;
  z_stage1_task_scope_lock(scope);
  job->pins += 1;
  z_stage1_task_scope_unlock(scope);
  while (z_stage1_async_run_one(&executor)) {}
  if (scope->pending != 0 || scope->jobs != job || job->scope_next != NULL || !job->retired) return 4;
  z_stage1_task_scope_unpin(scope, job);
  if (scope->jobs != NULL) return 5;
  Z_TaskControl_release(pinned);
  Z_TaskControl_release(held);
  if (scope->refcount != 1) return 6;
  Z_TaskScope_release(scope);
  return 0;
}`);
}, 240_000);

test("cancels TaskScope jobs from another thread through their executor's queue", () => {
  execute(`#define main z_fixture_main\n${emitOwnedScope()}\n#undef main
#include <pthread.h>
static int unwound;
// A child that finishes only once it is cancelled.
static void parked_poll(Z_AsyncTask *task) {
  if (!task->cancellation_requested) return;
  ++unwound;
  task->cancelled = true;
  task->completed = true;
}
static void parked_cancel(Z_AsyncTask *task) { if (!task->queued) z_stage1_async_enqueue(task->executor, task); }
static void parked_destroy(Z_AsyncTask *task) { if (!task->completed) abort(); free(task); }
static Z_AsyncInvocation parked_start(void *context, Z_AsyncExecutor *executor) {
  (void)context;
  Z_AsyncTask *task = calloc(1, sizeof(*task));
  task->poll = parked_poll; task->request_cancel = parked_cancel; task->executor = executor;
  return (Z_AsyncInvocation){ .task = task, .destroy = parked_destroy };
}
static void *cancel_control(void *control) { return z_stage1_task_control_request_cancel(control) ? control : NULL; }
static void *drop_scope(void *scope) { Z_TaskScope_release(scope); return NULL; }
static void *on_thread(void *(*body)(void *), void *argument) {
  pthread_t thread;
  void *result;
  if (pthread_create(&thread, NULL, body, argument) != 0 || pthread_join(thread, &result) != 0) abort();
  return result;
}
int main(void) {
  z_stage1_async_main_executor_start();
  Z_AsyncExecutor *executor = z_stage1_main_executor;
  // Made on main outside a task, the scope runs on main's executor.
  Z_TaskScope *scope = z_stage1_task_scope_new(NULL);
  Z_TaskControl *first = z_stage1_task_scope_spawn_async(scope, parked_start, NULL, NULL);
  Z_TaskControl *second = z_stage1_task_scope_spawn_async(scope, parked_start, NULL, NULL);
  while (z_stage1_async_run_one(executor)) {}
  if (scope->executor != executor || scope->pending != 2) return 1;
  // Another thread's request waits in main's queue: the job is main's.
  Z_TaskScopeJob *job = first->job;
  if (on_thread(cancel_control, first) != first || !first->cancellation_requested) return 2;
  if (executor->cancellations != &job->task || !job->task.cancel_queued || job->task.cancellation_requested) return 3;
  while (z_stage1_async_run_one(executor)) {}
  if (unwound != 1 || scope->pending != 1 || first->job != NULL || executor->cancellations != NULL) return 4;
  // So does the cancellation of a scope dropped on another thread.
  job = second->job;
  on_thread(drop_scope, scope);
  if (executor->cancellations != &job->task || job->task.cancellation_requested) return 5;
  while (z_stage1_async_run_one(executor)) {}
  if (unwound != 2 || scope->pending != 0 || scope->jobs != NULL || !second->cancellation_requested) return 6;
  Z_TaskControl_release(first);
  Z_TaskControl_release(second);
  return 0;
}`);
}, 240_000);

test("leaves a task's TaskScope executor to its own thread, and alone once its jobs retire", () => {
  execute(`#define main z_fixture_main\n${emitOwnedScope()}\n#undef main
#include <pthread.h>
static int unwound;
// A child that finishes only once it is cancelled.
static void parked_poll(Z_AsyncTask *task) {
  if (!task->cancellation_requested) return;
  ++unwound;
  task->cancelled = true;
  task->completed = true;
}
static void parked_cancel(Z_AsyncTask *task) { if (!task->queued) z_stage1_async_enqueue(task->executor, task); }
static void parked_destroy(Z_AsyncTask *task) { if (!task->completed) abort(); free(task); }
static Z_AsyncInvocation parked_start(void *context, Z_AsyncExecutor *executor) {
  (void)context;
  Z_AsyncTask *task = calloc(1, sizeof(*task));
  task->poll = parked_poll; task->request_cancel = parked_cancel; task->executor = executor;
  return (Z_AsyncInvocation){ .task = task, .destroy = parked_destroy };
}
static void *schedule_parked(void *scope) { return z_stage1_task_scope_spawn_async(scope, parked_start, NULL, NULL); }
static void *cancel_control(void *control) { return z_stage1_task_control_request_cancel(control) ? control : NULL; }
// What requestCancel and a scope's drop do once they have pinned a job.
static void *forward_cancel(void *job) { z_stage1_task_scope_cancel_job(((Z_TaskScopeJob *)job)->scope, job); return NULL; }
static void *on_thread(void *(*body)(void *), void *argument) {
  pthread_t thread;
  void *result;
  if (pthread_create(&thread, NULL, body, argument) != 0 || pthread_join(thread, &result) != 0) abort();
  return result;
}
int main(void) {
  z_stage1_async_main_executor_start();
  // An executor a task drives on this thread, as a worker drives its own.
  Z_AsyncExecutor executor = {0};
  z_stage1_async_executor_init_external(&executor);
  Z_TaskScope *scope = z_stage1_task_scope_new(&executor);
  // Work another thread schedules waits in the executor's queue for this thread.
  Z_TaskControl *control = on_thread(schedule_parked, scope);
  Z_TaskScopeJob *job = control->job;
  if (executor.posted_head != &job->task || executor.head != NULL || scope->refcount != 2) return 1;
  while (z_stage1_async_run_one(&executor)) {}
  if (scope->pending != 1 || job->child.task == NULL || executor.posted_head != NULL) return 2;
  // So does its request to cancel.
  if (on_thread(cancel_control, control) != control) return 3;
  if (executor.cancellations != &job->task || job->task.cancellation_requested || scope->refcount != 2) return 4;
  while (z_stage1_async_run_one(&executor)) {}
  if (unwound != 1 || scope->pending != 0 || scope->jobs != NULL || executor.cancellations != NULL) return 5;
  // A job another thread has pinned to cancel finishes, and this thread is
  // done with its executor before that thread forwards the request.
  Z_TaskControl *late = on_thread(schedule_parked, scope);
  while (z_stage1_async_run_one(&executor)) {}
  job = late->job;
  z_stage1_task_scope_lock(scope);
  job->pins += 1;
  z_stage1_task_scope_unlock(scope);
  if (!z_stage1_task_control_request_cancel(late)) return 6;
  while (z_stage1_async_run_one(&executor)) {}
  if (unwound != 2 || !job->retired || scope->jobs != job) return 7;
  z_stage1_async_executor_destroy_external(&executor);
  on_thread(forward_cancel, job);
  z_stage1_task_scope_unpin(scope, job);
  if (scope->jobs != NULL) return 8;
  Z_TaskControl_release(control);
  Z_TaskControl_release(late);
  if (scope->refcount != 1) return 9;
  Z_TaskScope_release(scope);
  return 0;
}`);
}, 240_000);

test("closes the TaskScopes made on a worker's executor before it goes", () => {
  execute(`#define main z_fixture_main\n${emitOwnedScope()}\n#undef main
#include <pthread.h>
static int finished, unwound;
static Z_TaskScope *inner;
// A child that finishes on its second poll.
typedef struct { Z_AsyncTask task; int polls; } Twice;
static void twice_poll(Z_AsyncTask *task) {
  if (((Twice *)task)->polls++ == 0) { z_stage1_async_enqueue(task->executor, task); return; }
  ++finished;
  task->completed = true;
}
static void done_destroy(Z_AsyncTask *task) { if (!task->completed) abort(); free(task); }
static Z_AsyncInvocation twice_start(void *context, Z_AsyncExecutor *executor) {
  (void)context;
  Twice *twice = calloc(1, sizeof(*twice));
  twice->task.poll = twice_poll; twice->task.executor = executor;
  return (Z_AsyncInvocation){ .task = &twice->task, .destroy = done_destroy };
}
// A child that makes another scope on its executor and gives it work.
static void nesting_poll(Z_AsyncTask *task) {
  inner = z_stage1_task_scope_new(task->executor);
  Z_TaskControl_release(z_stage1_task_scope_spawn_async(inner, twice_start, NULL, NULL));
  task->completed = true;
}
static Z_AsyncInvocation nesting_start(void *context, Z_AsyncExecutor *executor) {
  (void)context;
  Z_AsyncTask *task = calloc(1, sizeof(*task));
  task->poll = nesting_poll; task->executor = executor;
  return (Z_AsyncInvocation){ .task = task, .destroy = done_destroy };
}
// A child that finishes only once it is cancelled.
static void parked_poll(Z_AsyncTask *task) {
  if (!task->cancellation_requested) return;
  ++unwound;
  task->cancelled = true;
  task->completed = true;
}
static void parked_cancel(Z_AsyncTask *task) { if (!task->queued) z_stage1_async_enqueue(task->executor, task); }
static Z_AsyncInvocation parked_start(void *context, Z_AsyncExecutor *executor) {
  (void)context;
  Z_AsyncTask *task = calloc(1, sizeof(*task));
  task->poll = parked_poll; task->request_cancel = parked_cancel; task->executor = executor;
  return (Z_AsyncInvocation){ .task = task, .destroy = done_destroy };
}
// Submitted from inside the scope's executor, as a worker's task does.
static Z_TaskControl *submit(Z_TaskScope *scope, Z_AsyncInvocation (*start)(void *, Z_AsyncExecutor *)) {
  z_stage1_current_executor = scope->executor;
  Z_TaskControl *control = z_stage1_task_scope_spawn_async(scope, start, NULL, NULL);
  z_stage1_current_executor = NULL;
  return control;
}
static void *schedule_parked(void *scope) { return z_stage1_task_scope_spawn_async(scope, parked_start, NULL, NULL); }
static void *drop_scope(void *scope) { Z_TaskScope_release(scope); return NULL; }
static void *on_thread(void *(*body)(void *), void *argument) {
  pthread_t thread;
  void *result;
  if (pthread_create(&thread, NULL, body, argument) != 0 || pthread_join(thread, &result) != 0) abort();
  return result;
}
int main(void) {
  z_stage1_async_main_executor_start();
  // A worker's executor, on the heap here so that it can be spoiled once gone.
  Z_AsyncExecutor *executor = calloc(1, sizeof(*executor));
  executor->tracks_scopes = true;
  z_stage1_async_executor_init_external(executor);
  // It lists the scopes made on it, oldest first, and a scope leaves the list
  // when it is freed, so making and dropping scopes does not grow it.
  Z_TaskScope *kept = z_stage1_task_scope_new(executor);
  for (int i = 0; i < 1000; ++i) Z_TaskScope_release(z_stage1_task_scope_new(executor));
  Z_TaskScope *newest = z_stage1_task_scope_new(executor);
  if (executor->scopes != kept || kept->tracked_next != newest || newest->tracked_prev != kept
    || executor->scopes_tail != newest || newest->tracked_next != NULL || kept->refcount != 1) return 1;
  // Main's executor lists none.
  Z_TaskScope *on_main = z_stage1_task_scope_new(NULL);
  if (on_main->tracked || on_main->executor != z_stage1_main_executor || z_stage1_main_executor->scopes != NULL) return 2;
  Z_TaskScope_release(on_main);
  // Closing waits for every accepted job, and closes the scope a job makes.
  Z_TaskControl *slow = submit(kept, twice_start);
  Z_TaskControl *nesting = submit(newest, nesting_start);
  while (z_stage1_task_scope_close_next(executor, false)) {}
  if (finished != 2 || inner == NULL || executor->scopes != NULL || executor->scopes_tail != NULL) return 3;
  if (!kept->closing || kept->cancelling || kept->pending != 0 || kept->tracker != NULL
    || !inner->closing || inner->pending != 0 || inner->tracker != NULL) return 4;
  // Closing for a cancelled or failed worker cancels them instead.
  Z_TaskScope *parked_scope = z_stage1_task_scope_new(executor);
  Z_TaskControl *parked = submit(parked_scope, parked_start);
  while (z_stage1_async_run_one(executor)) {}
  if (parked_scope->pending != 1) return 5;
  while (z_stage1_task_scope_close_next(executor, true)) {}
  if (unwound != 1 || !parked_scope->cancelling || !parked->cancellation_requested || executor->scopes != NULL) return 6;
  // Another thread lets go of a scope while the executor closes it. Whichever
  // goes first, the scope leaves the list once and is freed once.
  for (int i = 0; i < 200; ++i) {
    pthread_t thread;
    if (pthread_create(&thread, NULL, drop_scope, z_stage1_task_scope_new(executor)) != 0) abort();
    while (z_stage1_task_scope_close_next(executor, false)) {}
    if (pthread_join(thread, NULL) != 0) abort();
    if (executor->scopes != NULL) return 7;
  }
  // With the executor gone, its closed scopes refuse work, cancel nothing,
  // close and drop without reaching it.
  z_stage1_async_executor_destroy_external(executor);
  memset(executor, 0xA5, sizeof(*executor));
  Z_TaskControl *late = on_thread(schedule_parked, kept);
  if (late->accepted || z_stage1_task_control_request_cancel(slow) || z_stage1_task_control_request_cancel(nesting)) return 8;
  // As \`await tasks.close()\` on main does, and a synchronous close.
  Z_AsyncInvocation join = z_stage1_task_scope_join_start(newest, false, z_stage1_main_executor);
  z_stage1_async_enqueue(z_stage1_main_executor, join.task);
  while (!join.task->completed) if (!z_stage1_async_run_one(z_stage1_main_executor)) abort();
  join.destroy(join.task);
  z_stage1_task_scope_join(inner, true);
  on_thread(drop_scope, kept);
  Z_TaskScope_release(newest);
  Z_TaskScope_release(inner);
  Z_TaskScope_release(parked_scope);
  Z_TaskControl_release(slow);
  Z_TaskControl_release(nesting);
  Z_TaskControl_release(parked);
  Z_TaskControl_release(late);
  free(executor);
  return 0;
}`);
}, 240_000);

test("closes a TaskScope made during a synchronous wait off main before the wait returns", () => {
  const input = resolve(projectRoot, "tests/fixtures/async-linear-blocking-scope.zs");
  const emitted = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(emitted.status, 0, emitted.stderr || String(emitted.error));
  execute(`#define main z_fixture_main\n${emitted.stdout}\n#undef main
#include <pthread.h>
static void *wait_for_hand(void *unused) { (void)unused; return _z_function_0_hand(); }
static void nothing(void *context) { (void)context; }
int main(void) {
  // Without a main executor, the operation runs where its scope does: on
  // the executor of the wait, which is gone once the wait returns.
  pthread_t thread;
  void *returned;
  if (pthread_create(&thread, NULL, wait_for_hand, NULL) != 0 || pthread_join(thread, &returned) != 0) abort();
  Z_TaskScope *tasks = returned;
  if (_z_function_0_tally(0) != 1 || !tasks->tracked || tasks->tracker != NULL || !tasks->closing || tasks->pending != 0) return 1;
  Z_TaskControl *late = z_stage1_task_scope_spawn(tasks, nothing, NULL, NULL);
  if (late->accepted) return 2;
  Z_TaskControl_release(late);
  Z_TaskScope_release(tasks);
  return 0;
}`);
}, 240_000);

test("composes early awaited returns with an owned awaited-local continuation", () => {
  const expected = "released before\nreleased later\nreleased before\n".repeat(4);
  execute(compileToC(readFileSync(fixture, "utf8"), fixture), expected);
  const source = emit();
  assert.match(source, /frame->_z_resume_state = 3/);
  assert.match(source, /frame->_z_resume_state == 3/);
  execute(source, expected);
}, 240_000);

test("keeps broader continuation shapes explicit instead of reporting a timer error", () => {
  const directory = mkdtempSync("/tmp/z-linear-tail-boundary-");
  try {
    const input = resolve(directory, "main.zs");
    const source = `import { thread } from "std/thread";
async function operation(): i32 { return 0; }
@thread(main)
async function startup(early: boolean): i32 {
  if (early) return await operation();
  const first = await operation();
  const second = await operation();
  return first + second;
}
@thread(main)
async function main(): i32 { return await startup(false); }`;
    compileToC(source, input);
    writeFileSync(input, source);
    const emitted = spawnSync(process.execPath, [cli, "self-host-emit", input], {
      encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
    });
    // A main-affine function no shape tier takes runs as a general frame.
    assert.equal(emitted.status, 0, emitted.stderr);
    execute(emitted.stdout);
    const ownedScope = `import { TaskScope as Scope } from "std/async";
import { thread } from "std/thread";
async function operation(): i32 { return 0; }
@thread(main)
async function startup(early: boolean): i32 {
  const updates = new Scope();
  if (early) return await operation();
  const outcome = await operation();
  await updates.cancel();
  return outcome;
}
@thread(main)
async function main(): i32 { return await startup(false); }`;
    compileToC(ownedScope, input);
    writeFileSync(input, ownedScope);
    const safeUnwind = spawnSync(process.execPath, [cli, "self-host-emit", input], {
      encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
    });
    assert.equal(safeUnwind.status, 0, safeUnwind.stderr);
    execute(safeUnwind.stdout);
    const nestedScope = ownedScope.replace(
      "const updates = new Scope();",
      "const updates = early ? new Scope() : new Scope();",
    );
    compileToC(nestedScope, input);
    writeFileSync(input, nestedScope);
    const rejectedScope = spawnSync(process.execPath, [cli, "self-host-emit", input], {
      encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
    });
    assert.notEqual(rejectedScope.status, 0);
    assert.match(rejectedScope.stderr, /Z0700.*nested TaskScope constructor.*root-local/);
    for (const method of ["close", "cancel"]) {
      const ordinaryReceiver = `import { thread } from "std/thread";
readonly class Other { async function ${method}(): void {} }
async function operation(): i32 { return 0; }
@thread(main)
async function startup(early: boolean, other: Other): i32 {
  if (early) return await operation();
  const value = await operation();
  await other.${method}();
  return value;
}
@thread(main)
async function main(): i32 { return await startup(false, new Other({})); }`;
      compileToC(ordinaryReceiver, input);
      writeFileSync(input, ordinaryReceiver);
      const emittedReceiver = spawnSync(process.execPath, [cli, "self-host-emit", input], {
        encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
      });
      if (method === "close") {
        // The main-affine function takes the general frame.
        assert.equal(emittedReceiver.status, 0, emittedReceiver.stderr);
        execute(emittedReceiver.stdout);
      } else {
        // The frame reads `other.cancel()` as a task join; it stays explicit.
        assert.notEqual(emittedReceiver.status, 0);
        assert.match(emittedReceiver.stderr, /Z0700.*awaiting `cancel\(\)` on something this function did not start/);
      }
    }
    const nested = `import { thread } from "std/thread";
struct Request { text: String; }
async function read(in request: Request): i32 { return i32(request.text.byteLength); }
@thread(main)
async function startup(early: boolean): i32 {
  if (early) {
    const request = Request({ text: "nested" });
    return await read(in request);
  }
  const request = Request({ text: "root" });
  const value = await read(in request);
  return value;
}
@thread(main)
async function main(): i32 { return await startup(false) - await startup(true) + 2; }`;
    assert.throws(() => compileToC(nested, input), /conditional-local binding needs lexical frame cleanup states/);
    writeFileSync(input, nested);
    // Natively each `request` is a frame local of its own.
    const repeated = spawnSync(process.execPath, [cli, "self-host-emit", input], {
      encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
    });
    assert.equal(repeated.status, 0, repeated.stderr);
    execute(repeated.stdout);
    // Main-bound throwing methods already admit ordinary two-await bodies.
    // The early-return diagnostic must not reject this existing path.
    const ordinary = `import { thread } from "std/thread";
struct Failure { code: i32; }
async function operation(): i32 throws Failure { return 0; }
readonly class Importer {
  @thread(main)
  async function read(): i32 throws Failure {
    const first = attempt await operation();
    const second = attempt await operation();
    return match (second) { success(value) => value; failure(error) => throw error; };
  }
}
@thread(main)
async function main(): i32 throws Failure {
  const importer = new Importer({});
  return try await importer.read();
}`;
    execute(compileToC(ordinary, input), "");
    writeFileSync(input, ordinary);
    const accepted = spawnSync(process.execPath, [cli, "self-host-emit", input], {
      encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
    });
    assert.equal(accepted.status, 0, accepted.stderr);
    execute(accepted.stdout, "");
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("joins early and continued children before releasing frame owners", () => {
  let source = emit();
  const start = source.match(/static Z_AsyncInvocation (\w+_start)\(void \*context_, Z_AsyncExecutor \*executor, bool argument0_, bool argument1_, Z_Message argument2_\)/)?.[1];
  assert.ok(start, "owned startup invocation");
  const messageDeinit = "void Z_Message_deinit(Z_Message *self) {";
  const errorDeinit = "void Z_Failure_deinit(Z_Failure *self) {";
  assert.ok(source.includes(messageDeinit));
  assert.ok(source.includes(errorDeinit));
  source = source.replace(messageDeinit, `${messageDeinit}\n  ++messageDrops;`)
    .replace(errorDeinit, `${errorDeinit}\n  ++errorDrops;`);
  source = `static int messageDrops, errorDrops;\n#define main z_fixture_main\n${source}\n#undef main
int main(void) {
  Z_AsyncExecutor executor = {0};
  for (int early = 0; early <= 1; ++early) {
    for (int fail = 0; fail <= 1; ++fail) {
      // Cold drop, pre-entry cancellation, child creation, child suspension,
      // child completion, parent resumption, and completed-result destruction.
      for (int steps = -1; steps <= 12; ++steps) {
        messageDrops = 0;
        errorDrops = 0;
        Z_AsyncInvocation parent = ${start}(NULL, &executor, early, fail,
          (Z_Message){ .text_ = Z_STRING_LITERAL("owned") });
        if (steps >= 0) {
          z_stage1_async_enqueue(&executor, parent.task);
          for (int step = 0; step < steps && !parent.task->completed; ++step) {
            if (!z_stage1_async_drive_one(&executor)) return 1;
          }
          z_stage1_async_request_cancel(parent.task);
          for (int tick = 0; !parent.task->completed; ++tick) {
            if (tick > 20 || !z_stage1_async_drive_one(&executor)) return 2;
          }
        }
        parent.destroy(parent.task);
        if (executor.head != NULL || executor.tail != NULL) return 3;
        if (messageDrops != (steps > 0 ? 2 : 1)) return 4;
        if (errorDrops > fail || (steps >= 12 && errorDrops != fail)) return 5;
      }
      // Dropping an active frame invokes its cancel/join path too.
      for (int steps = 1; steps <= 4; ++steps) {
        messageDrops = 0;
        Z_AsyncInvocation parent = ${start}(NULL, &executor, early, fail,
          (Z_Message){ .text_ = Z_STRING_LITERAL("owned") });
        z_stage1_async_enqueue(&executor, parent.task);
        for (int step = 0; step < steps; ++step) {
          if (!z_stage1_async_drive_one(&executor)) return 6;
        }
        parent.destroy(parent.task);
        if (executor.head != NULL || executor.tail != NULL || messageDrops != 2) return 7;
      }
    }
  }
  return 0;
}`;
  execute(source, "released later\nreleased before\n".repeat(32)
    + "released before\n".repeat(32));
}, 240_000);
