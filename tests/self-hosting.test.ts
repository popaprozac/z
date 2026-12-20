import {
  assert,
  check,
  cli,
  compileToC,
  compileToNative,
  decodeStage1DeclarationStream,
  decodeStage1ProgramBatchStream,
  decodeStage1ProgramStream,
  decodeStage1TokenStream,
  diagnostics,
  existsSync,
  hostToolchainTest,
  mkdirSync,
  mkdtempSync,
  projectRoot,
  readFileSync,
  readdirSync,
  resolve,
  rmSync,
  spawn,
  spawnSync,
  test,
  writeFileSync,
} from "./support/bootstrap.ts";
import { selfHostExecutableDifferentialCorpus } from "./support/self-host-fixtures.ts";
import { exerciseModuleHeaderBuilds } from "./support/module-header-builds.ts";

hostToolchainTest("releases captured class arguments and mutable deinit cleanup natively", () => {
  const directory = mkdtempSync("/tmp/z-native-capture-cleanup-");
  try {
    const input = resolve(directory, "main.zs");
    writeFileSync(input, `
      import console from "std/console";
      class Document {
        closed: boolean;
        constructor() { this.closed = false; }
        function close(inout this): void { this.closed = true; }
        deinit { if (this.closed) { console.log("closed"); } else { console.log("open"); } }
      }
      class Reservation {
        readonly document: Document;
        deinit { this.document.close(); }
      }
      function observe(reservation: Reservation): void { console.log("observed"); }
      function make(): () => void {
        const reservation = new Reservation({ document: new Document() });
        const callback: () => void = move (): void => observe(reservation);
        return callback;
      }
      function run(): void { const callback = make(); callback(); callback(); }
      function main(): i32 { run(); console.log("done"); return 0; }
    `);
    const emitted = spawnSync(process.execPath, [cli, "self-host-emit", input], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(emitted.status, 0, emitted.stderr);
    const source = resolve(directory, "main.c");
    writeFileSync(source, emitted.stdout);
    for (const optimization of ["-O0", "-O2"]) {
      const binary = resolve(directory, `probe${optimization}`);
      const compiled = spawnSync("clang", [source, optimization, "-std=c11", "-Wall", "-Wextra", "-Werror",
        "-fsanitize=undefined", "-fno-sanitize-recover=all", "-o", binary], { encoding: "utf8", timeout: 30_000 });
      assert.equal(compiled.status, 0, compiled.stderr);
      const result = spawnSync(binary, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
      assert.equal(result.status, 0, result.stderr);
      assert.equal(result.stderr, "");
      assert.equal(result.stdout, "observed\nobserved\nclosed\ndone\n");
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 180_000);

hostToolchainTest("transfers only the selected owned conditional arm", () => {
  const fixture = resolve(projectRoot, "tests/fixtures/native-conditional-owned.zs");
  const directory = mkdtempSync("/tmp/z-owned-conditional-");
  try {
    for (const mode of ["emit", "self-host-emit"]) {
      const emitted = spawnSync(process.execPath, [cli, mode, fixture], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL", maxBuffer: 8 * 1024 * 1024,
      });
      assert.equal(emitted.status, 0, emitted.stderr);
      for (const optimization of ["-O0", "-O2"]) {
        const binary = resolve(directory, "probe");
        const compiled = spawnSync("clang", ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror",
          optimization, "-fsanitize=undefined", "-fno-sanitize-recover=all", "-", "-o", binary], {
          input: emitted.stdout, encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL",
        });
        assert.equal(compiled.status, 0, compiled.stderr);
        const run = spawnSync(binary, [], { encoding: "utf8", timeout: 5_000, killSignal: "SIGKILL" });
        assert.equal(run.status, 0, run.stderr || String(run.signal));
      }
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 180_000);

hostToolchainTest("preserves checked thread-any cleanup through native modules and final-owner release", () => {
  const fixture = resolve(projectRoot, "tests/fixtures/self-host-emit-thread-any-deinit.zs");
  const source = readFileSync(fixture, "utf8");
  const directory = mkdtempSync("/tmp/z-native-deinit-any-");
  try {
    const marker = source.indexOf("async function main");
    writeFileSync(resolve(directory, "resources.zs"), source.slice(0, marker)
      .replace("struct Resource", "export struct Resource")
      .replace("readonly class SharedResource", "export readonly class SharedResource")
      .replace('"./thread-any-deinit.h"', JSON.stringify(resolve(projectRoot, "tests/fixtures/thread-any-deinit.h"))));
    const entry = resolve(directory, "main.zs");
    const genericEntry = resolve(directory, "generic.zs");
    writeFileSync(genericEntry, `import { Mutex } from "std/sync";
      import { thread } from "std/thread";
      struct Parcel<T> { value: T; @thread(any) deinit {} }
      readonly class Holder { value: Mutex<Parcel<i32>>; }
      async function main(): i32 {
        const owner = new Holder({value: Mutex(Parcel<i32>({value: 42}))});
        const worker = thread.spawn(move (): i32 => owner.value.withLock((in value): i32 => value.value));
        const answer = await worker;
        return answer - 42;
      }`);
    writeFileSync(entry, `import { Mutex } from "std/sync";
      import { thread } from "std/thread";
      import { Resource, SharedResource } from "./resources.zs";
      import { z_cleanup_begin } from ${JSON.stringify(resolve(projectRoot, "tests/fixtures/thread-any-deinit.h"))};
      ${source.slice(marker)}`);
    for (const input of [fixture, entry, genericEntry]) {
      const parity = spawnSync(process.execPath, [cli, "check", input, "--native-frontend"], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(parity.status, 0, parity.stderr);
      const emitted = spawnSync(process.execPath, [cli, "self-host-emit", input], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL", maxBuffer: 16 * 1024 * 1024,
      });
      assert.equal(emitted.status, 0, emitted.stderr);
      for (const optimization of ["-O0", "-O2"]) {
        const binary = resolve(directory, "probe");
        const compiled = spawnSync("clang", ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread",
          "-I", resolve(projectRoot, "tests/fixtures"), optimization, "-fsanitize=undefined", "-fno-sanitize-recover=all", "-", "-o", binary,
          // Its C import makes main wait for the worker in the main run loop.
          ...(process.platform === "darwin" ? ["-framework", "CoreFoundation"] : [])],
        { input: emitted.stdout, encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
        assert.equal(compiled.status, 0, compiled.stderr);
        for (let run = 0; run < 8; run++) {
          const executed = spawnSync(binary, [], { encoding: "utf8", timeout: 5_000, killSignal: "SIGKILL" });
          assert.equal(executed.status, 0, executed.stderr || String(executed.signal));
        }
      }
    }
    const invalid = [
      `struct Inner { deinit {} } struct Owner { inner: Inner; @thread(any) deinit {} }`,
      `@thread(main)\nclass UI { @thread(any) deinit {} }`,
      `@thread(main)\nfunction update(): void {} struct Owner { @thread(any) deinit { update(); } }`,
    ];
    for (const declarations of invalid) {
      writeFileSync(entry, `import { thread } from "std/thread"; ${declarations} function main(): i32 { return 0; }`);
      const result = spawnSync(process.execPath, [cli, "self-host-emit", entry], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.notEqual(result.status, 0, declarations);
      assert.match(result.stderr, /arbitrary thread|executor-bound|thread.main|thread capability/);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

hostToolchainTest("preserves native subclass syntax while requiring ABI evidence for stored native fields", () => {
  const fixture = resolve(projectRoot, "tests/fixtures/objc-subclass.zs");
  const result = spawnSync(process.execPath, [cli, "self-host-parse", fixture], {
    encoding: "utf8", timeout: 120_000,
  });
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /stage-1 parser matches/);
  const resolution = spawnSync(process.execPath, [cli, "self-host-emit", fixture], {
    encoding: "utf8", timeout: 180_000,
  });
  assert.equal(resolution.status, 1, resolution.stderr);
  assert.match(resolution.stderr, /Z0814/);
  assert.match(resolution.stderr, /native stored fields currently support owned String, scalars, plain native value records, strong imported Objective-C references, and Weak<T> or Option<Weak<T>>/);
  const directory = mkdtempSync("/tmp/z-subclass-parser-");
  try {
    const vocabulary = resolve(directory, "main.zs");
    writeFileSync(vocabulary, `
      class Vocabulary { override: i32; }
      function main(): i32 {
        const super = new Vocabulary({ override: 1 });
        const extends = 1;
        return super.override - extends;
      }
    `);
    const contextual = spawnSync(process.execPath, [cli, "self-host-parse", vocabulary], {
      encoding: "utf8", timeout: 30_000,
    });
    assert.equal(contextual.status, 0, contextual.stderr);
    writeFileSync(vocabulary, 'class Ordinary { override function value(): i32 as "value" { return 0; } }\nfunction main(): i32 { return 0; }\n');
    const ordinary = spawnSync(process.execPath, [cli, "self-host-emit", vocabulary], {
      encoding: "utf8", timeout: 30_000,
    });
    assert.equal(ordinary.status, 1, ordinary.stderr);
    assert.match(ordinary.stderr, /Z0814/);
    assert.match(ordinary.stderr, /`override` requires an imported Objective-C superclass/);
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 330_000);

test("checks async scope against the innermost native function context", () => {
  const directory = mkdtempSync("/tmp/z-async-scope-context-");
  try {
    const input = resolve(directory, "main.zs");
    for (const source of [
      "function main(): i32 { async scope {} return 0; }",
      "struct Runner { function run(): void { async scope {} } } function main(): i32 { return 0; }",
      "async function main(): i32 { const callback = (): void => { async scope {} }; return 0; }",
    ]) {
      writeFileSync(input, source);
      assert.throws(() => check(source, input), /async scope requires.*async function/);
      const result = spawnSync(process.execPath, [cli, "self-host-resolve", input], {
        encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL",
      });
      assert.equal(result.status, 1, result.stderr || String(result.error));
      assert.match(result.stderr, /Z0703.*async scope requires.*async function/);
    }
    const source = "async function main(): i32 { async scope {} return 0; }";
    writeFileSync(input, source);
    assert.doesNotThrow(() => check(source, input));
    const valid = spawnSync(process.execPath, [cli, "self-host-resolve", input], {
      encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL",
    });
    assert.equal(valid.status, 0, valid.stderr || String(valid.error));
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

hostToolchainTest("tokenizes real Z source with checked UTF-8 operations and TextBuffer", () => {
  const application = resolve(projectRoot, "examples/applications/source-inspector/main.zs");
  const lexer = resolve(projectRoot, "compiler/frontend/lexer.zs");
  const smoke = resolve(projectRoot, "examples/applications/source-inspector/lexer-smoke.zs");
  const smokeResult = spawnSync(process.execPath, [cli, "run", smoke], { encoding: "utf8" });
  assert.equal(smokeResult.status, 0, smokeResult.stderr);
  const generatorSmoke = resolve(projectRoot, "examples/applications/source-inspector/generator-smoke.zs");
  const generatorResult = spawnSync(process.execPath, [cli, "run", generatorSmoke], { encoding: "utf8" });
  assert.equal(generatorResult.status, 0, generatorResult.stderr);
  assert.equal(
    generatorResult.stdout,
    "identifier answer\nidentifier value\n"
      + "summary bytes=27 lines=2 tokens=7 identifiers=2\n"
      + "error 1:1 unexpected source byte 35\n",
  );
  const nativeGenerator = spawnSync(
    process.execPath,
    [cli, "check", generatorSmoke, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(nativeGenerator.status, 0, nativeGenerator.stderr);
  assert.match(nativeGenerator.stdout, /native frontend hybrid/);
  const result = spawnSync(process.execPath, [cli, "run", application, "--", lexer], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /lexer\.zs: \d+ lines, \d+ UTF-8 bytes/);
  assert.match(result.stdout, /\d+ tokens: \d+ identifiers, \d+ numbers/);
  assert.match(result.stdout, /\d+ strings/);
  assert.match(result.stdout, /first identifier: TextBuffer/);

  const parityInput = resolve(projectRoot, "tests/fixtures/self-host-lexer-input.zs");
  assert.doesNotThrow(() => check(readFileSync(parityInput, "utf8"), parityInput));
  const parityResult = spawnSync(process.execPath, [cli, "self-host-lex", parityInput, lexer], { encoding: "utf8" });
  assert.equal(parityResult.status, 0, parityResult.stderr);
  assert.match(parityResult.stdout, /self-host-lexer-input\.zs: stage-1 lexer matches \d+ tokens/);
  assert.match(parityResult.stdout, /lexer\.zs: stage-1 lexer matches \d+ tokens/);

  assert.throws(
    () => check("const value = 1; /* open", "unterminated-comment.zs"),
    /unterminated block comment/,
  );

  assert.throws(
    () => decodeStage1TokenStream("identifier\tnope\t0000000000000001\t0000000000000001\t61\n", parityInput),
    /malformed stage-1 token offset/,
  );
}, 60_000);

test("parses declarations, function bodies, and type shapes in native Z", () => {
  const fixture = resolve(projectRoot, "tests/fixtures/self-host-parser-input.zs");
  const asyncClosureFixture = resolve(
    projectRoot,
    "tests/fixtures/self-host-parser-async-closure.zs",
  );
  const lexer = resolve(projectRoot, "compiler/frontend/lexer.zs");
  const parser = resolve(projectRoot, "compiler/frontend/parser.zs");
  const result = spawnSync(
    process.execPath,
    [cli, "self-host-parse", fixture, asyncClosureFixture, lexer, parser, "--timings"],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /self-host-parser-input\.zs: stage-1 parser matches 20 declarations, 4 imports, 10 function signatures, 10 function bodies, and 6 type shapes/);
  assert.match(result.stdout, /self-host-parser-async-closure\.zs: stage-1 parser matches 4 declarations, 1 imports, 3 function signatures, 3 function bodies, and 0 type shapes/);
  assert.match(result.stdout, /lexer\.zs: stage-1 parser matches 21 declarations, 1 imports, 16 function signatures, 16 function bodies, and 4 type shapes/);
  assert.match(result.stdout, /parser\.zs: stage-1 parser matches \d+ declarations, \d+ imports, \d+ function signatures, \d+ function bodies, and \d+ type shapes/);
  assert.match(result.stdout, /stage-1 parser timing \(4 files, cache (?:hit|miss; seed compile \+ self-emission \+ native build \+ fixed-point verification included)\)/);
  assert.match(result.stdout, /native in-process batch \(host file I\/O \+ FFI \+ lex \+ parse \+ encode\): \d+\.\d{2} ms/);

  const directory = mkdtempSync("/tmp/z-self-host-parser-");
  const invalidPath = resolve(directory, "invalid.zs");
  writeFileSync(invalidPath, "function incomplete(): i32 {\n");
  const invalid = spawnSync(process.execPath, [cli, "self-host-parse", invalidPath], { encoding: "utf8" });
  assert.equal(invalid.status, 1);
  assert.match(invalid.stderr, /parser error at 1:\d+: unterminated the body of incomplete/);

  assert.throws(
    () => decodeStage1DeclarationStream("function\tmaybe\t0\t0000000000000000\t0000000000000001\t0000000000000001\t6d61696e\n", fixture),
    /malformed stage-1 declaration export state/,
  );
  assert.throws(
    () => decodeStage1ProgramStream("signature\t0000000000000000\t0000000000000001\t0000000000000001\tnot-hex\n", fixture),
    /malformed stage-1 function signature text/,
  );
  assert.throws(
    () => decodeStage1ProgramStream("shape\tfunction\t0000000000000000\t0000000000000001\t0000000000000001\t6d61696e\n", fixture),
    /malformed stage-1 type shape kind/,
  );
  assert.throws(
    () => decodeStage1ProgramStream("importShape\t0000000000000000\t0000000000000001\t0000000000000001\tnot-hex\n", fixture),
    /malformed stage-1 import shape text/,
  );
  assert.throws(
    () => decodeStage1ProgramStream("body\t0000000000000000\t0000000000000001\t0000000000000001\tnot-hex\n", fixture),
    /malformed stage-1 function body text/,
  );
  const batch = decodeStage1ProgramBatchStream(
    `file\t${Buffer.from(fixture).toString("hex")}\nfunction\t0\t0\t0000000000000000\t0000000000000001\t0000000000000001\t6d61696e\n`,
  );
  assert.equal(batch.get(fixture)?.declarations[0]?.name, "main");
  assert.throws(
    () => decodeStage1ProgramBatchStream("function\t0\t0\t0000000000000000\t0000000000000001\t0000000000000001\t6d61696e\n"),
    /before its file header/,
  );
}, 10_000);

test("keeps raw native bodies opaque across native lexer and parser parity", () => {
  const input = resolve(projectRoot, "examples/interop/raw/native-boundary.zs");
  const lexical = spawnSync(
    process.execPath,
    [cli, "self-host-lex", input],
    { encoding: "utf8" },
  );
  assert.equal(lexical.status, 0, lexical.stderr);
  assert.match(lexical.stdout, /native-boundary\.zs: stage-1 lexer matches \d+ tokens/);

  const structural = spawnSync(
    process.execPath,
    [cli, "self-host-parse", input],
    { encoding: "utf8" },
  );
  assert.equal(structural.status, 0, structural.stderr);
  assert.match(
    structural.stdout,
    /native-boundary\.zs: stage-1 parser matches 4 declarations, 0 imports, 4 function signatures, 4 function bodies, and 0 type shapes/,
  );

  const native = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(native.status, 0, native.stderr);
  const observedExpressions = native.stdout.match(
    /observes (\d+) expression stage-0 Z resolutions/,
  )?.[1];
  const authoritativeExpressions = native.stdout.match(
    /uses (\d+) expression native-authoritative contracts/,
  )?.[1];
  // The calls to the two raw functions resolve like any other call.
  assert.equal(observedExpressions, "10");
  assert.equal(authoritativeExpressions, observedExpressions);

  const rawEmissionDirectory = mkdtempSync("/tmp/z-native-raw-emission-");
  const rawEmissionInput = resolve(rawEmissionDirectory, "main.zs");
  writeFileSync(
    rawEmissionInput,
    "@raw(c)\nfunction add(left: i32, right: i32): i32 {\n"
      + "  return left + right;\n"
      + "}\n"
      + "function main(): i32 { return add(20, 22) - 42; }\n",
  );
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", rawEmissionInput],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /int32_t _z_function_\d+_add\(int32_t left, int32_t right\)[\s\S]*return left \+ right;/);
  assert.doesNotMatch(
    emission.stdout,
    /int32_t _z_function_\d+_add\(int32_t left, int32_t right\) \{\s*\(void\)left;\s*\(void\)right;\s*\}/,
  );

  const directory = mkdtempSync("/tmp/z-native-contextual-raw-");
  const ordinaryBinding = resolve(directory, "main.zs");
  writeFileSync(
    ordinaryBinding,
    "function main(): i32 {\n"
      + "  const raw: i32 = 42;\n"
      + "  const c: i32 = raw;\n"
      + "  return c - 42;\n"
      + "}\n",
  );
  const ordinary = spawnSync(
    process.execPath,
    [cli, "check", ordinaryBinding, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(ordinary.status, 0, ordinary.stderr);
}, 20_000);

test("keeps explicit immutable call-site borrows in native frontend parity", () => {
  const input = resolve(projectRoot, "tests/fixtures/native-explicit-in.zs");
  const result = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  assert.match(
    result.stdout,
    /uses 2 function, 0 method, and 0 constructor native-authoritative contracts/,
  );
  assert.match(
    result.stdout,
    /uses 11 expression native-authoritative contracts/,
  );
});

test("emits disjoint projected inout field paths natively", () => {
  const directory = mkdtempSync("/tmp/z-native-projected-inout-");
  const input = resolve(directory, "main.zs");
  writeFileSync(
    input,
    "struct Point { x: i32; y: i32; }\n"
      + "function adjust(inout x: i32, inout y: i32): void {\n"
      + "  x = x + 1;\n"
      + "  y = y - 1;\n"
      + "}\n"
      + "function main(): i32 {\n"
      + "  let point = Point({ x: 20, y: 22 });\n"
      + "  adjust(inout point.x, inout point.y);\n"
      + "  return point.x - point.y;\n"
      + "}\n",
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
  assert.match(emission.stdout, /adjust\(&\(point\.x\), &\(point\.y\)\);/);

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
      "-",
      "-o",
      executable,
    ],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);

  writeFileSync(
    input,
    readFileSync(input, "utf8").replace(
      "adjust(inout point.x, inout point.y);",
      "adjust(inout point.x, inout point.x);",
    ),
  );
  const duplicate = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", input],
    { encoding: "utf8" },
  );
  assert.equal(duplicate.status, 1);
  assert.match(
    duplicate.stderr,
    /overlapping inout and inout uses of "point\.x" in one call are not allowed/,
  );

  writeFileSync(
    input,
    "class Counter { value: i32; }\n"
      + "struct Holder { counter: Counter; }\n"
      + "function inspect(in counter: Counter): void {}\n"
      + "function main(): i32 {\n"
      + "  let holder = Holder({ counter: new Counter({ value: 42 }) });\n"
      + "  inspect(in holder.counter);\n"
      + "  return 0;\n"
      + "}\n",
  );
  const hiddenClassAlias = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", input],
    { encoding: "utf8" },
  );
  assert.equal(hiddenClassAlias.status, 1);
  assert.match(
    hiddenClassAlias.stderr,
    /projected capability access cannot borrow ARC class identity/,
  );

  writeFileSync(
    input,
    "struct Stats { visits: i32; }\n"
      + "class Document { title: String; revision: i32; stats: Stats; }\n"
      + "function adjust(inout first: i32, inout second: i32): void { first = first + 1; second = second + 1; }\n"
      + "function main(): i32 {\n"
      + "  const document = new Document({ title: \"Draft\", revision: 0, stats: Stats({ visits: 0 }) });\n"
      + "  const alias = document;\n"
      + "  const title = view document.title;\n"
      + "  alias.revision = alias.revision + 1;\n"
      + "  adjust(inout document.revision, inout alias.stats.visits);\n"
      + "  const length = i32(title.byteLength);\n"
      + "  alias.title = \"Published\";\n"
      + "  return length + document.revision + alias.stats.visits - 9;\n"
      + "}\n",
  );
  const classProjection = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(classProjection.status, 0, classProjection.stderr);

  writeFileSync(
    input,
    readFileSync(input, "utf8").replace(
      "alias.revision = alias.revision + 1;",
      "alias.title = \"Changed too early\";",
    ),
  );
  const aliasedViewMutation = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", input],
    { encoding: "utf8" },
  );
  assert.equal(aliasedViewMutation.status, 1);
  assert.match(
    aliasedViewMutation.stderr,
    /cannot mutate "alias\.title" while view "title" is live/,
  );
  rmSync(directory, { recursive: true, force: true });
}, 120_000);

test("keeps optional struct fields ownership-safe through native parsing and emission", () => {
  const directory = mkdtempSync("/tmp/z-native-optional-fields-");
  const input = resolve(directory, "main.zs");
  writeFileSync(
    input,
    "struct Resource {\n"
      + "  value: i32;\n"
      + "  deinit {}\n"
      + "}\n"
      + "\n"
      + "struct Envelope {\n"
      + "  payload?: Resource;\n"
      + "}\n"
      + "\n"
      + "function main(): i32 {\n"
      + "  const omitted = Envelope();\n"
      + "  const resource = Resource({ value: 42 });\n"
      + "  const lifted = Envelope({ payload: move resource });\n"
      + "  const option = Option<Resource>.some(Resource({ value: 42 }));\n"
      + "  const forwarded = Envelope({ payload: move option });\n"
      + "  const absent = match (in omitted.payload) {\n"
      + "    some(value) => value.value;\n"
      + "    none => 0;\n"
      + "  };\n"
      + "  const present = match (in lifted.payload) {\n"
      + "    some(value) => value.value;\n"
      + "    none => 0;\n"
      + "  };\n"
      + "  const forwardedValue = match (in forwarded.payload) {\n"
      + "    some(value) => value.value;\n"
      + "    none => 0;\n"
      + "  };\n"
      + "  return absent + present + forwardedValue - 84;\n"
      + "}\n",
  );

  const parsed = spawnSync(
    process.execPath,
    [cli, "self-host-parse", input],
    { encoding: "utf8" },
  );
  assert.equal(parsed.status, 0, parsed.stderr);
  assert.match(
    parsed.stdout,
    /main\.zs: stage-1 parser matches 3 declarations, 0 imports, 1 function signatures, 1 function bodies, and 2 type shapes/,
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
  assert.match(emission.stdout, /\.payload = \(Z___z_Option_Resource\)\{\.tag = Z___z_Option_ResourceTag_none\}/);
  assert.match(
    emission.stdout,
    /\.payload = \(Z___z_Option_Resource\)\{\.tag = Z___z_Option_ResourceTag_some, \.payload = \{ \.some = \(_z_stage1_live_resource = false, resource\)\}\}/,
  );
  assert.match(emission.stdout, /\.payload = \(_z_stage1_live_option = false, option\)/);
  assert.doesNotMatch(
    emission.stdout,
    /\.payload = \{ \.some = option/,
  );
  // The source owner is disarmed at transfer; shared cleanup may remain, but
  // must be conditional rather than destroying the moved value again.
  assert.match(emission.stdout, /if \(_z_stage1_live_resource\) Z_Resource_deinit\(&resource\);/);
  assert.doesNotMatch(emission.stdout, /^\s*Z_Resource_deinit\(&resource\);/m);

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
}, 20_000);

test("parses, lowers, and runs stable optional field and intrinsic call projection natively", () => {
  const directory = mkdtempSync("/tmp/z-native-optional-chain-");
  const input = resolve(directory, "main.zs");
  writeFileSync(
    input,
    "struct Item {\n"
      + "  value: i32;\n"
      + "}\n"
      + "\n"
      + "struct Envelope {\n"
      + "  item?: Item;\n"
      + "}\n"
      + "\n"
      + "function main(): i32 {\n"
      + "  const presentEnvelope = Envelope({ item: Item({ value: 42 }) });\n"
      + "  const present = presentEnvelope.item;\n"
      + "  const selected = present?.value;\n"
      + "  const absentEnvelope = Envelope();\n"
      + "  const absent = absentEnvelope.item;\n"
      + "  const missing = absent?.value;\n"
      + "  const text = Option<String>.some(\"z\");\n"
      + "  const byte = text?.byteAt(0);\n"
      + "  const selectedValue = match (selected) {\n"
      + "    some(value) => value;\n"
      + "    none => 0;\n"
      + "  };\n"
      + "  const missingValue = match (missing) {\n"
      + "    some(value) => value;\n"
      + "    none => 0;\n"
      + "  };\n"
      + "  const byteValue = match (byte) {\n"
      + "    some(value) => i32(value);\n"
      + "    none => 0;\n"
      + "  };\n"
      + "  return selectedValue + missingValue + byteValue - 164;\n"
      + "}\n",
  );

  const parsed = spawnSync(
    process.execPath,
    [cli, "self-host-parse", input],
    { encoding: "utf8" },
  );
  assert.equal(parsed.status, 0, parsed.stderr);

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
  // The receiver's payload is borrowed in place, and the member lifted.
  assert.match(
    emission.stdout,
    /->tag == Z___z_Option_ItemTag_some\) \{[^\n]*\.tag = Z___z_Option_i32Tag_some;/,
  );
  assert.match(emission.stdout, /z_string_byte_at/);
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
}, 20_000);

test("keeps unsupported native optional-chain shapes explicit", () => {
  // A stored value with cleanup is borrowed through `?.`, not copied. What
  // that borrow is for a class reference, stored or optional, has no rule yet.
  const directory = mkdtempSync("/tmp/z-native-optional-chain-boundaries-");
  const cases = [
    {
      name: "optional-field",
      source: `
        class Account { label: String; }
        struct Session { account?: Account; }
        function main(): i32 {
          const session = Option<Session>.some(Session({ account: new Account({ label: "a" }) }));
          const account = session?.account;
          return match (in account) { some(_) => 0; none => 1; };
        }
      `,
      expected: /main\.zs:6:36: error\[Z1000\]: field "account" holds a class reference with cleanup, which optional chaining cannot read in the native compiler yet; match on the receiver/,
    },
    {
      name: "class-field",
      source: `
        class Account { label: String; }
        struct Session { account: Account; }
        function main(): i32 {
          const session = Option<Session>.some(Session({ account: new Account({ label: "a" }) }));
          const account = session?.account;
          return match (in account) { some(_) => 0; none => 1; };
        }
      `,
      expected: /main\.zs:6:36: error\[Z1000\]: field "account" holds a class reference with cleanup, which optional chaining cannot read in the native compiler yet; match on the receiver/,
    },
  ] as const;

  for (const testCase of cases) {
    const caseDirectory = resolve(directory, testCase.name);
    mkdirSync(caseDirectory);
    const input = resolve(caseDirectory, "main.zs");
    writeFileSync(input, testCase.source);
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8" },
    );
    assert.equal(emission.status, 1);
    assert.match(emission.stderr, testCase.expected);
  }
  rmSync(directory, { recursive: true, force: true });
}, 40_000);

test("preserves local views through native lowering and C emission", () => {
  const input = resolve(projectRoot, "tests/fixtures/native-local-view.zs");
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
  assert.match(emission.stdout, /const Z_Node \* const node = &\(tree\.node\);/);
  assert.match(emission.stdout, /const Z___z_Array_i32 \* const numbers = &\(tree\.values\);/);
  assert.match(emission.stdout, /const Z_String \* const label = &\(tree\.label\);/);
  assert.match(emission.stdout, /Z___z_Array_i32_at\(&\(\(\*\(numbers\)\)\)/);
  assert.match(emission.stdout, /z_string_copy_bytes\(\(\*\(label\)\), (?:0|UINT64_C\(0\)), \(label\)->length\)/);
  assert.match(emission.stdout, /z_string_equal\(\(\*\(label\)\), Z_STRING_LITERAL\("ready"\)\)/);
  assert.match(emission.stdout, /observe\(node\)\), 5\)/);
  assert.doesNotMatch(emission.stdout, /Z_Node_deinit\(&\(node\)\)/);
  assert.doesNotMatch(emission.stdout, /Z___z_Array_i32_deinit\(&\(numbers\)\)/);
  assert.doesNotMatch(emission.stdout, /Z_String_deinit\(&\(label\)\)/);
  assert.match(emission.stdout, /Z_Tree_deinit\(&tree\)/);

  const directory = mkdtempSync("/tmp/z-native-local-view-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
}, 20_000);

test("infers chained collection method results during native lowering", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-chained-map-package/main.zs",
  );
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /Z_Item_retain\(_z_stage1_match_payload_/);
  assert.match(emission.stdout, /Z_Item_read\(_z_stage1_match_payload_/);

  const directory = mkdtempSync("/tmp/z-native-chained-map-get-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
}, 60_000);

test("tracks direct local view loans by fixed-layout field path natively", () => {
  const directory = mkdtempSync("/tmp/z-native-local-view-path-");
  const input = resolve(directory, "main.zs");
  const prefix = [
    "struct Document { title: String; revision: i32; }",
    "function increment(inout value: i32): void { value = value + 1; }",
    "function retitle(inout value: String): void { value = \"Published\"; }",
  ];

  try {
    writeFileSync(input, [
      ...prefix,
      "function main(): i32 {",
      "  let document = Document({ title: \"Draft\", revision: 0 });",
      "  const title = view document.title;",
      "  increment(inout document.revision);",
      "  const length = title.byteLength;",
      "  document.title = \"Published\";",
      "  return i32(length) - 5;",
      "}",
      "",
    ].join("\n"));
    const valid = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", input],
      { encoding: "utf8" },
    );
    assert.equal(valid.status, 0, valid.stderr);

    writeFileSync(input, [
      ...prefix,
      "function main(): i32 {",
      "  let document = Document({ title: \"Draft\", revision: 0 });",
      "  const title = view document.title;",
      "  document.title = \"Published\";",
      "  return i32(title.byteLength);",
      "}",
      "",
    ].join("\n"));
    const sameField = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", input],
      { encoding: "utf8" },
    );
    assert.equal(sameField.status, 1);
    assert.match(
      sameField.stderr,
      /cannot mutate "document\.title" while view "title" is live/,
    );

    writeFileSync(input, [
      ...prefix,
      "function main(): i32 {",
      "  let document = Document({ title: \"Draft\", revision: 0 });",
      "  const title = view document.title;",
      "  retitle(inout document.title);",
      "  return i32(title.byteLength);",
      "}",
      "",
    ].join("\n"));
    const sameFieldCall = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", input],
      { encoding: "utf8" },
    );
    assert.equal(sameFieldCall.status, 1);
    assert.match(
      sameFieldCall.stderr,
      /cannot mutate "document\.title" while view "title" is live/,
    );

    writeFileSync(input, [
      ...prefix,
      "function main(): i32 {",
      "  let document = Document({ title: \"Draft\", revision: 0 });",
      "  const title = view document.title;",
      "  document = Document({ title: \"Published\", revision: 1 });",
      "  return i32(title.byteLength);",
      "}",
      "",
    ].join("\n"));
    const parent = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", input],
      { encoding: "utf8" },
    );
    assert.equal(parent.status, 1);
    assert.match(
      parent.stderr,
      /cannot mutate "document" while view "title" is live/,
    );

    writeFileSync(input, [
      "struct Document { title: String; }",
      "function main(): i32 {",
      "  let documents = Array<Document>(Document({ title: \"Draft\" }));",
      "  const title = view documents[0].title;",
      "  documents.push(Document({ title: \"Published\" }));",
      "  return i32(title.byteLength);",
      "}",
      "",
    ].join("\n"));
    const indexed = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", input],
      { encoding: "utf8" },
    );
    assert.equal(indexed.status, 1);
    assert.match(
      indexed.stderr,
      /cannot mutate "documents" while view "title" is live/,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 120_000);

test("preserves multi-owner optional parameter views through native semantics and emission", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-resolve-parameter-optional-view.zs",
  );
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(
    emission.stdout,
    /typedef Z_Document const \* Z___z_NicheViewOption_Document;/,
  );
  assert.match(
    emission.stdout,
    /return &\(\(\(\(Z___z_Array_Document_ConstData\)\(\(\*active\)\.documents\)\.data\)\[z_stage1_bounds_index\(index, \(\(\*active\)\.documents\)\.length\)\]\)\);/,
  );
  assert.match(
    emission.stdout,
    /return &\(\(\(\(Z___z_Array_Document_ConstData\)\(\(\*archive\)\.documents\)\.data\)\[z_stage1_bounds_index\(index, \(\(\*archive\)\.documents\)\.length\)\]\)\);/,
  );

  const directory = mkdtempSync("/tmp/z-native-parameter-optional-view-");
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

    const composition = resolve(
      projectRoot,
      "tests/fixtures/self-host-resolve-parameter-view-composition.zs",
    );
    const compositionEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", composition],
      { encoding: "utf8" },
    );
    assert.equal(compositionEmission.status, 0, compositionEmission.stderr);
    assert.match(
      compositionEmission.stdout,
      /Z_DocumentSelection Z_Workspace_endpoints\(const Z_Workspace \*self\)/,
    );
    assert.match(
      compositionEmission.stdout,
      /const Z_Document \* const first = _z_destructure_[0-9]+\.first;/,
    );
    const compositionExecutable = resolve(directory, "composition");
    const compositionCompilation = spawnSync(
      "clang",
      ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", compositionExecutable],
      { encoding: "utf8", input: compositionEmission.stdout },
    );
    assert.equal(compositionCompilation.status, 0, compositionCompilation.stderr);
    const compositionExecution = spawnSync(compositionExecutable, [], {
      encoding: "utf8",
    });
    assert.equal(compositionExecution.status, 0, compositionExecution.stderr);

    const destructureInvalid = resolve(
      projectRoot,
      "tests/fixtures/self-host-reject-parameter-view-destructure-mutation.zs",
    );
    const destructureInvalidResult = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", destructureInvalid],
      { encoding: "utf8" },
    );
    assert.equal(destructureInvalidResult.status, 1);
    assert.match(
      destructureInvalidResult.stderr,
      /cannot mutate "workspace" while view "last" is live/,
    );

    const invalid = resolve(
      projectRoot,
      "tests/fixtures/self-host-resolve-parameter-optional-view-invalid.zs",
    );
    const archiveResult = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", invalid],
      { encoding: "utf8" },
    );
    assert.equal(archiveResult.status, 1);
    assert.match(
      archiveResult.stderr,
      /cannot mutate "archive" while view "found" is live/,
    );

    const armInvalid = resolve(directory, "invalid-arm.zs");
    writeFileSync(
      armInvalid,
      readFileSync(input, "utf8").replace(
        "      const id = document.id;\n      active.add(Document({ id: 24 }));",
        "      active.add(Document({ id: 24 }));\n      const id = document.id;",
      ),
    );
    const armResult = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", armInvalid],
      { encoding: "utf8" },
    );
    assert.equal(armResult.status, 1);
    assert.match(
      armResult.stderr,
      /cannot mutate "active" while view "document" is live/,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("returns retained parameter view aggregates through native semantics and emission", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-resolve-parameter-view-aggregate.zs",
  );
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(
    emission.stdout,
    /typedef struct Z_DocumentSpan \{\n  Z_Document const \* first;\n  Z_Document const \* last;/,
  );
  assert.match(
    emission.stdout,
    /return \(Z_DocumentSpan\)\{\.first = &/,
  );
  assert.doesNotMatch(emission.stdout, /malloc\(sizeof\(Z_DocumentSpan\)/);

  const directory = mkdtempSync("/tmp/z-native-parameter-view-aggregate-");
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

    const invalid = resolve(
      projectRoot,
      "tests/fixtures/self-host-reject-parameter-view-aggregate-mutation.zs",
    );
    const invalidResult = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", invalid],
      { encoding: "utf8" },
    );
    assert.equal(invalidResult.status, 1);
    assert.match(
      invalidResult.stderr,
      /cannot mutate "workspace" while view "selected" is live/,
    );

    const localEscape = resolve(directory, "local-escape.zs");
    writeFileSync(localEscape, [
      "struct Document { id: i32; }",
      "struct DocumentSpan { first: view Document; last: view Document; }",
      "function invalid(): DocumentSpan {",
      "  const documents = Array<Document>(Document({ id: 20 }), Document({ id: 22 }));",
      "  return DocumentSpan({",
      "    first: view documents[0],",
      "    last: view documents[1],",
      "  });",
      "}",
      "function main(): i32 { return 0; }",
      "",
    ].join("\n"));
    const localResult = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", localEscape],
      { encoding: "utf8" },
    );
    assert.equal(localResult.status, 1);
    assert.match(
      localResult.stderr,
      /must borrow every view field from one immutable input or receiver/,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("copies and moves owned fields through native object destructuring", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-owned-object-destructure.zs",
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
    /Z_FileRecord z_stage1_copy_FileRecord\(Z_FileRecord source\)/,
  );
  assert.match(
    emission.stdout,
    /\.label = z_stage1_copy_Label\(source\.label\)/,
  );
  assert.match(
    emission.stdout,
    /\.tags = z_stage1_copy___z_Array_String\(source\.tags\)/,
  );
  assert.match(
    emission.stdout,
    /\.state = z_stage1_copy_RecordState\(source\.state\)/,
  );
  assert.match(
    emission.stdout,
    /_z_stage1_live_original = false, original/,
  );
  assert.match(
    emission.stdout,
    /_z_destructure_\d+\.path = \(__typeof__\(_z_destructure_\d+\.path\)\)\{\}/,
  );
  assert.match(
    emission.stdout,
    /Z_FileRecord_deinit\(&_z_destructure_\d+\)/,
  );

  const directory = mkdtempSync("/tmp/z-native-owned-destructure-");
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

  const invalid = resolve(
    projectRoot,
    "tests/fixtures/self-host-reject-owned-object-destructure-use-after-move.zs",
  );
  const invalidResult = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", invalid],
    { encoding: "utf8" },
  );
  assert.equal(invalidResult.status, 1);
  assert.match(invalidResult.stderr, /use of moved value "record"/);
}, 240_000);

test("materializes concrete generic value structs through native ownership", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-generic-struct.zs",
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
    /typedef struct Z___z_mono_[A-Za-z0-9_]+ \{\s+int32_t first;\s+int32_t second;/,
  );
  assert.match(
    emission.stdout,
    /typedef struct Z___z_mono_[A-Za-z0-9_]+ \{\s+Z_String first;\s+Z_String second;/,
  );
  assert.match(
    emission.stdout,
    /z_string_copy\(words\.first\)/,
  );
  assert.match(
    emission.stdout,
    /Z_String_deinit\(&\(copied\.first\)\)/,
  );
  assert.match(
    emission.stdout,
    /_z_destructure_\d+\.first = \(__typeof__\(_z_destructure_\d+\.first\)\)\{\}/,
  );
  assert.match(
    emission.stdout,
    /Z___z_mono_[A-Za-z0-9_]+ Z___z_mono_[A-Za-z0-9_]+_create\(int32_t value\)/,
  );
  assert.match(
    emission.stdout,
    /Z___z_mono_[A-Za-z0-9_]+ Z___z_mono_[A-Za-z0-9_]+_create\(Z_String value\)/,
  );
  assert.match(
    emission.stdout,
    /Z___z_mono_[A-Za-z0-9_]+ number = Z___z_mono_[A-Za-z0-9_]+_create\(20\);/,
  );
  assert.match(
    emission.stdout,
    /static __attribute__\(\(unused\)\) void Z___z_mono_[A-Za-z0-9_]+_replace\(Z___z_mono_[A-Za-z0-9_]+ \*self, Z_String next\)/,
  );
  assert.match(
    emission.stdout,
    /static __attribute__\(\(unused\)\) bool Z___z_mono_[A-Za-z0-9_]+_occupied\(const Z___z_mono_[A-Za-z0-9_]+ \*self\)/,
  );
  assert.match(
    emission.stdout,
    /Z_String _z_stage1_assignment_(\d+) = next;\s+Z_String \*_z_stage1_assignment_slot_\1 = &\(self->value\);\s+Z_String_deinit\(_z_stage1_assignment_slot_\1\);\s+\*_z_stage1_assignment_slot_\1 = _z_stage1_assignment_\1;/,
  );
  assert.match(
    emission.stdout,
    /Z_String _z_stage1_return_\d+ = \(_z_stage1_live_this = false, self\.value\);/,
  );

  const moduleInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-generic-struct-modules/main.zs",
  );
  const moduleEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", moduleInput],
    { encoding: "utf8" },
  );
  assert.equal(moduleEmission.status, 0, moduleEmission.stderr);
  assert.equal(
    [
      ...moduleEmission.stdout.matchAll(
        /typedef struct Z___z_mono_[A-Za-z0-9_]+ \{/g,
      ),
    ].length,
    1,
    "one nominal specialization must cross the module ABI under every local spelling",
  );
  assert.match(
    moduleEmission.stdout,
    /Z___z_mono_[A-Za-z0-9_]+ Z___z_mono_[A-Za-z0-9_]+_create\(int32_t first, int32_t second\)/,
  );
  assert.match(
    moduleEmission.stdout,
    /Z___z_mono_[A-Za-z0-9_]+ pair = Z___z_mono_[A-Za-z0-9_]+_create\(20, 22\);/,
  );
  assert.match(
    moduleEmission.stdout,
    /Z___z_mono_[A-Za-z0-9_]+ _z_function_\d+_makePair\(int32_t first, int32_t second\)/,
  );
  assert.match(
    moduleEmission.stdout,
    /int32_t _z_function_\d+_total\(Z___z_mono_[A-Za-z0-9_]+ const \*pair\)/,
  );
  assert.match(
    moduleEmission.stdout,
    /static __attribute__\(\(unused\)\) void Z___z_mono_[A-Za-z0-9_]+_replaceSecond\(Z___z_mono_[A-Za-z0-9_]+ \*self, int32_t value\)/,
  );
  assert.match(
    moduleEmission.stdout,
    /Z___z_mono_[A-Za-z0-9_]+_replaceSecond\(&\(updated\), 23\);/,
  );

  const directory = mkdtempSync("/tmp/z-native-generic-struct-");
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

    const moduleExecutable = resolve(directory, "module-program");
    const moduleCompilation = spawnSync(
      "clang",
      ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", moduleExecutable],
      { encoding: "utf8", input: moduleEmission.stdout },
    );
    assert.equal(moduleCompilation.status, 0, moduleCompilation.stderr);
    const moduleExecution = spawnSync(moduleExecutable, [], { encoding: "utf8" });
    assert.equal(moduleExecution.status, 0, moduleExecution.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("executes statically dispatched trait constraints natively", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-static-trait.zs",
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
  assert.match(emission.stdout, /Z_Service_start\(&\(\(\*service\)\), value\)/);
  assert.doesNotMatch(emission.stdout, /service\.start/);

  const directory = mkdtempSync("/tmp/z-native-static-trait-");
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
}, 240_000);

test("specializes exported trait adapters for private downstream types", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-static-trait-modules/main.zs",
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
    /Z_PrivateLifecycle_start\(&\(\(_z_stage1_callable_environment->service\)\), &\(\(\*context\)\)\)/,
  );
  assert.doesNotMatch(emission.stdout, /service\.start/);

  const directory = mkdtempSync("/tmp/z-native-static-trait-modules-");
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
    assert.equal(execution.stdout, "released owned\n");
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("specializes exported generic methods for private downstream types", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-static-trait-method-modules/main.zs",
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
    /Z_PrivateLifecycle_start\(&\(service\)\)/,
  );
  assert.doesNotMatch(emission.stdout, /service\.start/);

  const directory = mkdtempSync("/tmp/z-native-static-trait-method-modules-");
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
    assert.equal(execution.stdout, "released private\n");
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("forwards constrained generic parameters into imported generic methods", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-generic-constraint-forwarding/main.zs",
  );
  const invalid = resolve(
    projectRoot,
    "tests/fixtures/self-host-generic-constraint-forwarding/invalid.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const stage0Execution = spawnSync(
    process.execPath,
    [cli, "run", input],
    { encoding: "utf8" },
  );
  assert.equal(stage0Execution.status, 0, stage0Execution.stderr);

  for (const command of [
    ["check", invalid],
    ["self-host-resolve", invalid],
  ]) {
    const rejection = spawnSync(process.execPath, [cli, ...command], {
      encoding: "utf8",
    });
    assert.equal(rejection.status, 1, rejection.stderr);
    assert.match(
      rejection.stderr,
      /T does not satisfy Service for T in "(?:ServicesBuilder\.)?register"/,
    );
  }

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
  );
  assert.equal(emission.status, 0, emission.stderr);
  const directory = mkdtempSync("/tmp/z-native-generic-constraint-forwarding-");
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
}, 240_000);

test("resolves trait conformance for a factory-returned imported type", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-imported-trait-factory/main.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-imported-trait-factory-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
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
}, 240_000);

test("transfers one retained captured callable into aggregate storage", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-callables.zs",
  );
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(
    emission.stdout,
    /Z_TransformAdapter_new\(Z_Function_[A-Za-z0-9_]+_retain\(operation\)\)/,
  );
  assert.doesNotMatch(
    emission.stdout,
    /Z_TransformAdapter_new\(Z_Function_[A-Za-z0-9_]+_retain\(Z_Function_[A-Za-z0-9_]+_retain\(operation\)\)\)/,
  );
}, 240_000);

test("lowers early try closures and transfers cleanup-bearing match payloads once", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-try-closure-owned-match.zs",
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
    /static void z_stage1_callable__z_function_\d+_run_\d+_call\([\s\S]*if \(\(\*value\) != 42\)/,
  );
  assert.match(
    emission.stdout,
    /bool _z_stage1_live__z_stage1_match_payload_\d+_\d+ = true;/,
  );
  assert.match(
    emission.stdout,
    /Z_Record current = \(_z_stage1_live__z_stage1_match_payload_\d+_\d+ = false, _z_stage1_match_payload_\d+_\d+\);/,
  );

  const directory = mkdtempSync("/tmp/z-native-try-closure-match-");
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
}, 240_000);

test("transfers nested TaskControl ownership through matches and Map storage once", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-task-control-owned-match.zs",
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
    /Z_Request request = \(_z_stage1_live__z_stage1_match_payload_\d+_\d+ = false, _z_stage1_match_payload_\d+_\d+\);/,
  );
  assert.match(
    emission.stdout,
    /Z___z_Map_3_u64Request_set\(&\(requests\), UINT64_C\(1\), \(_z_stage1_live_request = false, request\)\);/,
  );

  const directory = mkdtempSync("/tmp/z-native-task-control-owned-match-");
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
}, 240_000);

test("executes one scheduler-yield suspension in an imported async function", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-function-modules/main.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-function-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(
      emission.stdout,
      /frame->result = _z_function_\d+_loadValue\(frame->argument0\);/,
    );
    assert.match(emission.stdout, /if \(task->cancellation_requested\)/);
    assert.match(
      emission.stdout,
      /frame->_z_resume_state = 1;\n    z_stage1_async_enqueue\(task->executor, task\);/,
    );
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
}, 240_000);

test("retains a class receiver and owned result across async method suspension", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-method-yield.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-method-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(emission.stdout, /frame->receiver = Z_Service_retain\(receiver\);/);
    assert.match(emission.stdout, /Z_Service_release\(frame->receiver\);/);
    assert.match(emission.stdout, /frame->result = Z_Service_invoke\(/);
    assert.match(emission.stdout, /if \(task->cancellation_requested\)/);
    assert.match(emission.stdout, /frame->live_result = true;/);
    assert.match(emission.stdout, /frame->live_result = false;/);
    assert.match(emission.stdout, /Z_Response_deinit\(&frame->result\);/);
    const compilation = spawnSync(
      "clang",
      ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
      { encoding: "utf8", input: emission.stdout },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8" });
    assert.equal(execution.status, 0, execution.stderr);
    assert.equal(execution.stdout, "released async service\n");
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("materializes typed errors from directly awaited async methods", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-method-throws.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-method-error-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(
      emission.stdout,
      /Z___z_Result_i32_DecodeError result;/,
    );
    assert.match(
      emission.stdout,
      /frame->result = Z_Decoder_decode\(frame->receiver\);/,
    );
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
}, 240_000);

test("joins a native worker task from an async class method", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-method-thread-await.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-method-thread-await-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(
      emission.stdout,
      /frame->child = z_stage1_async_thread_await_Task___z_Result_usize_ReadError_start/,
    );
    assert.doesNotMatch(
      emission.stdout,
      /frame->result = Z_Reader_measure\(frame->receiver/,
    );
    assert.match(emission.stdout, /frame->receiver = Z_Reader_retain\(receiver\);/);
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
}, 240_000);

test("joins a fallible void native worker task from an async class method", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-method-thread-await-void.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-method-thread-await-void-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(
      emission.stdout,
      /frame->child = z_stage1_async_thread_await_Task___z_Result_void_WriteError_start/,
    );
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
}, 240_000);

test("keeps typed worker try propagation inside the worker result context", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-thread-worker-result-context.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-worker-result-context-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.doesNotMatch(
      emission.stdout,
      /\.payload = \{ \.success = _z_function_\d+_loadText\(/,
    );
    assert.doesNotMatch(
      emission.stdout,
      /Z___z_Result_void_FileError _z_stage1_failure/,
    );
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
}, 240_000);

test("joins a non-throwing void native worker task", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-thread-void.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-thread-void-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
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
}, 240_000);

test("preserves owned requests and typed errors across a placed async service call", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-service-owned-error.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-service-owned-error-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    // `dispatch` is a general frame: the Result and the arm's locals live in
    // it, and the placed call hops to main, moving `request` and retaining
    // `service`.
    assert.match(
      emission.stdout,
      /Z___z_Result_String_ServiceError _z_binding_called;/,
    );
    assert.match(emission.stdout, /Z_AsyncInvocation child;/);
    assert.match(
      emission.stdout,
      /z_stage1_async_main_executor\(\), Z_Service_retain\(_z_stage1_frame_binding_service\), \(_z_stage1_live_request = false, _z_stage1_frame_binding_request\)\)\);/,
    );
    assert.match(emission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
    assert.match(
      emission.stdout,
      /switch \(_z_stage1_match_[0-9]+\.tag\)/,
    );
    assert.match(emission.stdout, /Z_ServiceError_deinit\(&_z_stage1_frame_binding_scratch\)/);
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
}, 240_000);

test("retains owned arguments and results across a dynamic child await", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-tail-callable.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-tail-callable-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(emission.stdout, /Z_AsyncInvocation child;/);
    assert.match(emission.stdout, /frame->task\.request_cancel = .*_cancel;/);
    assert.match(emission.stdout, /z_stage1_async_request_cancel\(frame->child\.task\)/);
    assert.match(emission.stdout, /frame->child\.task->waiter = task;/);
    assert.match(emission.stdout, /frame->child\.take_result\(frame->child\.task, &frame->result\)/);
    assert.match(emission.stdout, /live_argument0/);
    const compilation = spawnSync(
      "clang",
      ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
      { encoding: "utf8", input: emission.stdout },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8" });
    assert.equal(execution.status, 0, execution.stderr);
    assert.equal(execution.stdout, "released relay source\n");
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("transfers an owned async closure parameter into its awaited child", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-owned-closure-parameter.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-owned-closure-parameter-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(
      emission.stdout,
      /task->executor, \(frame->live_argument0 = false, resource\)\)/,
    );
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
}, 240_000);

test("retains a class receiver while its method awaits a dynamic child", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-tail-method.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-tail-method-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(emission.stdout, /frame->receiver = Z_Relay_retain\(receiver\);/);
    assert.match(emission.stdout, /Z_Relay_release\(frame->receiver\);/);
    assert.match(emission.stdout, /Z_AsyncInvocation child;/);
    assert.match(emission.stdout, /frame->child\.task->waiter = task;/);
    assert.match(emission.stdout, /frame->task\.request_cancel = .*_cancel;/);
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
      "released method source\nreleased relay method\n",
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("keeps a cleanup-bearing method local alive across a dynamic child", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-prefixed-tail-method.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-prefixed-tail-method-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(emission.stdout, /Z_Request _z_local_forwarded;/);
    assert.match(emission.stdout, /bool _z_stage1_live_forwarded;/);
    assert.match(
      emission.stdout,
      /#define _z_stage1_frame_binding_forwarded \(frame->_z_local_forwarded\)/,
    );
    assert.match(
      emission.stdout,
      /_start\([^\n]*&\(_z_stage1_frame_binding_forwarded\)\)/,
    );
    assert.match(
      emission.stdout,
      /if \(_z_stage1_live_forwarded\) \{ Z_Request_deinit\(&_z_stage1_frame_binding_forwarded\); _z_stage1_live_forwarded = false; \}/,
    );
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
      "released forwarded request\nreleased forwarded request\nreleased prefixed source\nreleased prefixed relay\n",
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("propagates a synchronous typed failure before a dynamic tail await", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-prefix-try.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-prefix-try-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(emission.stdout, /requireRun\(shouldFail\)/);
    assert.match(emission.stdout, /frame->result = .*\.payload\.failure/);
    assert.match(emission.stdout, /Z_RunLifetime_deinit\(&lifetime\)/);
    const compilation = spawnSync(
      "clang",
      ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
      { encoding: "utf8", input: emission.stdout },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8" });
    assert.equal(execution.status, 0, execution.stderr);
    assert.equal(execution.stdout, "released run 1\n");
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("selects an immediate method result before a dynamic child path", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-branch-tail-method.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-branch-tail-method-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(
      emission.stdout,
      /if \(\(!enabled\) \|\| \(separator == UINT64_C\(0\)\)\) \{[\s\S]*frame->result = Z_STRING_LITERAL\("disabled"\);[\s\S]*task->completed = true;[\s\S]*return;/,
    );
    assert.match(emission.stdout, /size_t separator = UINT64_C\(0\);/);
    assert.doesNotMatch(emission.stdout, /frame->separator/);
    assert.match(emission.stdout, /while \(\(separator </);
    assert.match(emission.stdout, /frame->child\.task->waiter = task;/);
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
}, 240_000);

test("preserves synchronous work around branched tail awaits", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-branched-prefix-function.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-branched-prefix-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(emission.stdout, /frame->_z_local_permission/);
    assert.match(emission.stdout, /frame->child\.task->waiter = task;/);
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
}, 240_000);

test("moves a matched async handler into its suspending method frame", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-match-tail-method.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-match-tail-method-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(emission.stdout, /bool _z_stage1_async_live_/);
    assert.match(
      emission.stdout,
      /_z_stage1_live_option = false;[\s\S]*switch \(_z_stage1_match_/,
    );
    assert.match(
      emission.stdout,
      /\.payload\.some;[\s\S]*_start\([^\n]*task->executor/,
    );
    assert.match(emission.stdout, /frame->child\.task->waiter = task;/);
    assert.match(
      emission.stdout,
      /case Z_OperationOptionTag_none:[\s\S]*frame->result = Z_STRING_LITERAL\("missing"\);[\s\S]*task->completed = true;/,
    );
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
}, 240_000);

test("moves a matched async handler into a free-function frame", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-match-tail-function.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-match-tail-function-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(emission.stdout, /Z_Request _z_local_forwarded;/);
    assert.match(emission.stdout, /bool _z_stage1_async_live_/);
    assert.match(
      emission.stdout,
      /\.payload\.some;[\s\S]*frame->child\.task->waiter = task;/,
    );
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
}, 240_000);

test("continues a free-function frame after an awaited method result", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-linear-method.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-linear-method-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(emission.stdout, /Z_String _z_local_loaded;/);
    assert.match(
      emission.stdout,
      /_start_invocation\(task->executor, source, &\(\(\*request\)\)\)/,
    );
    assert.match(
      emission.stdout,
      /take_result\(frame->child\.task, &_z_stage1_frame_binding_loaded\);[\s\S]*frame->_z_resume_state = 2;/,
    );
    assert.match(
      emission.stdout,
      /frame->_z_resume_state = 2;[\s\S]*frame->result = \([^;]*_z_stage1_frame_binding_loaded\);/,
    );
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
}, 240_000);

test("continues a throwing method frame after materializing an awaited method Result", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-linear-attempt-method.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-linear-attempt-method-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(
      emission.stdout,
      /Z___z_Result___z_Option_String_DialogError selected = z_stage1_async_callable_await_Z_TransferService_importFile_/,
    );
    assert.match(
      emission.stdout,
      /Z___z_Result___z_Option_String_DialogError result = frame->result;/,
    );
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
}, 240_000);

test("resumes a reusable function through two awaited children", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-double-await.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-double-await-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(emission.stdout, /uint32_t _z_resume_state;[\s\S]*Z_String _z_local_loaded;[\s\S]*Z_String _z_local_separator;[\s\S]*Z_String _z_local_decorated;[\s\S]*Z_AsyncInvocation child;/);
    assert.match(
      emission.stdout,
      /frame->_z_resume_state = 1;[\s\S]*frame->child\.take_result\(frame->child\.task, &_z_stage1_frame_binding_loaded\);[\s\S]*frame->_z_resume_state = 2;/,
    );
    assert.match(
      emission.stdout,
      /frame->_z_resume_state = 2;[\s\S]*frame->child\.take_result\(frame->child\.task, &_z_stage1_frame_binding_decorated\);[\s\S]*frame->_z_resume_state = 3;/,
    );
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
}, 240_000);

test("resumes a class method through two awaited children", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-double-await-method.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-double-await-method-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(
      emission.stdout,
      /uint32_t _z_resume_state;[\s\S]*int32_t _z_local_first;[\s\S]*int32_t _z_local_second;[\s\S]*Z_AsyncInvocation child;/,
    );
    assert.match(
      emission.stdout,
      /frame->_z_resume_state = 1;[\s\S]*frame->child\.take_result\(frame->child\.task, &_z_stage1_frame_binding_first\);[\s\S]*frame->_z_resume_state = 2;/,
    );
    assert.match(
      emission.stdout,
      /frame->_z_resume_state = 2;[\s\S]*frame->child\.take_result\(frame->child\.task, &_z_stage1_frame_binding_second\);[\s\S]*frame->_z_resume_state = 3;/,
    );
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
}, 240_000);

test("routes a service result before publishing it on the main executor", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-service-main-publication.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-service-main-publication-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    // `handle` is a general frame: both results live in it across suspension,
    // and the placed call hops to the main executor (directly when `handle`
    // already runs there).
    assert.match(
      emission.stdout,
      /Z_RoutedResponse _z_binding_routed;[\s\S]*Z_PublishedResponse _z_binding_published;/,
    );
    assert.match(
      emission.stdout,
      /frame->child = z_stage1_async_hop_start\(task->executor, Z_\w+_start\(z_stage1_callable_\w+_value\(\), z_stage1_async_main_executor\(\)/,
    );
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
        "published routed service response",
        "released routed routed service response",
        "observed routed service response",
        "released published routed service response",
        "released request service response",
        "",
      ].join("\n"),
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("awaits a method from a captured generic async closure", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-captured-method.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-captured-method-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(emission.stdout, /_environment \*environment;/);
    assert.match(emission.stdout, /frame->environment = environment;/);
    assert.match(
      emission.stdout,
      /_start_invocation\(task->executor, source, request\)/,
    );
    assert.match(
      emission.stdout,
      /take_result\(frame->child\.task, &frame->result\);/,
    );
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
}, 240_000);

test("materializes a stored async closure failure as Result", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-callable-attempt-method.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-callable-attempt-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(
      emission.stdout,
      /frame->child\.take_result\(frame->child\.task, &frame->result\);/,
    );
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
}, 240_000);

test("inherits main-executor lowering for an async class method", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-inherited-main-method.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-inherited-main-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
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
}, 240_000);

test("composes owned matches, ARC arguments, and post-await control flow", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-service-composition.zs",
  );
  const parity = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(parity.status, 0, parity.stderr);

  const directory = mkdtempSync("/tmp/z-native-async-service-composition-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(
      emission.stdout,
      /_z_stage1_live_decoded = false;[\s\S]*switch \(_z_stage1_match_/,
    );
    assert.match(
      emission.stdout,
      /_z_stage1_live__z_stage1_match_payload_.* = false[\s\S]*Z_Service_retain\(service\)/,
    );
    assert.match(
      emission.stdout,
      /_z_stage1_live_outcome = false;[\s\S]*switch \(_z_stage1_match_/,
    );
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
}, 240_000);

test("rejects a suspending value-struct receiver before native lowering", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-async-struct-method-invalid.zs",
  );
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 1);
  // The resolver rejects it as Stage 0 does: a borrowed struct receiver cannot
  // stay live in a suspended frame.
  assert.match(emission.stderr, /6:9: error\[Z0704\]: an async struct method must take ownership with `move this` in the first async tier/);
  assert.doesNotMatch(emission.stderr, /internal compiler error/);
});

test("retains a readonly class receiver captured by a non-consuming method", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-readonly-method-capture.zs",
  );
  const directory = mkdtempSync("/tmp/z-native-readonly-method-capture-");
  try {
    const executable = resolve(directory, "program");
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(
      emission.stdout,
      /Z_Snapshot \*Z_Snapshot_retain\(const Z_Snapshot \*borrowed\)/,
    );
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
}, 240_000);

test("materializes demand-driven generic ARC classes natively", () => {
  const cases = [
    {
      input: resolve(
        projectRoot,
        "tests/fixtures/self-host-emit-generic-class.zs",
      ),
      expectedStdout: "drop 2\ndrop 1\n",
      specializationCount: 2,
    },
    {
      input: resolve(
        projectRoot,
        "tests/fixtures/self-host-emit-generic-class-modules/main.zs",
      ),
      expectedStdout: "private drop 7\nmodule drop 3\n",
      specializationCount: 2,
    },
    {
      input: resolve(
        projectRoot,
        "tests/fixtures/self-host-emit-generic-class-transitive/main.zs",
      ),
      expectedStdout: "event 42\nconstructed callback\n",
      specializationCount: 1,
    },
    {
      input: resolve(
        projectRoot,
        "tests/fixtures/self-host-emit-generic-class-nested/main.zs",
      ),
      expectedStdout: "nested worker value 42\n",
      specializationCount: 2,
    },
  ];
  const directory = mkdtempSync("/tmp/z-native-generic-class-");
  try {
    for (const [index, testCase] of cases.entries()) {
      const parity = spawnSync(
        process.execPath,
        [cli, "check", testCase.input, "--native-frontend"],
        { encoding: "utf8" },
      );
      assert.equal(parity.status, 0, parity.stderr);

      const emission = spawnSync(
        process.execPath,
        [cli, "self-host-emit", testCase.input],
        { encoding: "utf8" },
      );
      assert.equal(emission.status, 0, emission.stderr);
      assert.equal(
        [...emission.stdout.matchAll(
          /typedef struct Z___z_mono_[A-Za-z0-9_]+ \{\s+size_t _z_refcount;/g,
        )].length,
        testCase.specializationCount,
      );
      assert.equal(
        [...emission.stdout.matchAll(
          /static inline __attribute__\(\(unused\)\) Z___z_mono_[A-Za-z0-9_]+ \*Z___z_mono_[A-Za-z0-9_]+_retain\([^;{]*\) \{/g,
        )].length,
        testCase.specializationCount,
      );
      assert.equal(
        [...emission.stdout.matchAll(
          /static __attribute__\(\(unused\)\) void Z___z_mono_[A-Za-z0-9_]+_release\([^;{]*\) \{/g,
        )].length,
        testCase.specializationCount,
      );
      if (index < 2) {
        assert.match(
          emission.stdout,
          /const shared(?:Number|Words)? = Z___z_mono_[A-Za-z0-9_]+_retain\(/,
        );
      }
      if (index === 0) {
        assert.match(
          emission.stdout,
          /static __attribute__\(\(unused\)\) void Z___z_mono_[A-Za-z0-9_]+_replace\(Z___z_mono_[A-Za-z0-9_]+ \*self, Z_String value\)/,
        );
        assert.match(
          emission.stdout,
          /Z_String_deinit\(&self->value\)/,
        );
      }

      const executable = resolve(directory, `program-${index}`);
      const compilation = spawnSync(
        "clang",
        ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
        { encoding: "utf8", input: emission.stdout },
      );
      assert.equal(compilation.status, 0, compilation.stderr);
      const execution = spawnSync(executable, [], { encoding: "utf8" });
      assert.equal(execution.status, 0, execution.stderr);
      assert.equal(execution.stdout, testCase.expectedStdout);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("executes non-throwing class constructors in fixed-point output", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-class-constructor.zs",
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
    /Z_Manager \*Z_Manager_new\(int32_t value\)/,
  );
  assert.match(
    emission.stdout,
    /Z_Window \*Z_Window_new\(Z_String title, Z_Weak manager\)/,
  );
  assert.match(emission.stdout, /Z_String \*_z_stage1_assignment_slot_(\d+) = &\(self->title\);[\s\S]*\*_z_stage1_assignment_slot_\1 = _z_stage1_assignment_\1;/);
  assert.match(emission.stdout, /Z_Weak \*_z_stage1_assignment_slot_(\d+) = &\(self->manager\);[\s\S]*\*_z_stage1_assignment_slot_\1 = _z_stage1_assignment_\1;/);
  assert.match(
    emission.stdout,
    /Z_Window \* __attribute__\(\(unused\)\) _z_stage1_match_payload_\d+_\d+ = _z_stage1_match_\d+\.payload\.success;/,
  );

  const directory = mkdtempSync("/tmp/z-native-class-constructor-");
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
}, 240_000);

test("zeroes and upgrades ARC weak references in fixed-point output", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-weak.zs",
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
  assert.match(emission.stdout, /typedef struct Z_WeakControl/);
  assert.match(emission.stdout, /Z_WeakControl \*_z_weak;/);
  assert.match(emission.stdout, /_z_stage1_weak_control->value = NULL;/);
  assert.match(emission.stdout, /Z_Session_weak_upgrade\(Z_Weak weak\)/);
  assert.match(emission.stdout, /Z_Session_weak_retain\(observer\)/);
  assert.match(
    emission.stdout,
    /copyObserver\(Z_Session_weak_retain\(sharedObserver\)\)/,
  );
  assert.match(
    emission.stdout,
    /Z_SessionObserver_new\(Z_Session_weak_retain\(observer\)\)/,
  );
  assert.match(
    emission.stdout,
    /typedef struct Z_(Function_[A-Za-z0-9_]+) \{[\s\S]*?typedef struct Z_Controller \{[\s\S]*?Z_\1 handler;/,
  );
  assert.match(
    emission.stdout,
    /typedef struct z_stage1_callable_Z_Controller_install_[0-9]+_environment \{[\s\S]*?Z_Weak owner;/,
  );
  assert.match(
    emission.stdout,
    /Z_Controller_weak_deinit\(&environment->owner\)/,
  );
  assert.match(
    emission.stdout,
    /Z_Function_[A-Za-z0-9_]+_deinit\(&self->handler\)/,
  );
  assert.match(
    emission.stdout,
    /_z_stage1_assignment_[0-9]+ = Z_Function_[A-Za-z0-9_]+_retain\(controller->handler\)/,
  );

  const directory = mkdtempSync("/tmp/z-native-weak-");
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
      "released session 42\nreleased controller 9\nreleased session 7\n",
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("preserves weak identity for generic ARC class specializations", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-generic-weak.zs",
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
    /Z___z_mono_[A-Za-z0-9_]+_weak_upgrade\(Z_Weak weak\)/,
  );
  assert.match(
    emission.stdout,
    /Z___z_mono_[A-Za-z0-9_]+_weak\(const Z___z_mono_[A-Za-z0-9_]+ \*borrowed\)/,
  );

  const directory = mkdtempSync("/tmp/z-native-generic-weak-");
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
      "released cell 1\nreleased cell 2\n",
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("preserves weak generic class identity across modules", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-generic-weak-modules/main.zs",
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
    /Z___z_mono_[A-Za-z0-9_]+_weak_upgrade\(Z_Weak weak\)/,
  );

  const directory = mkdtempSync("/tmp/z-native-module-generic-weak-");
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
      "released module cell 1\nreleased module cell 2\n",
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("evaluates generic value-struct defaults per native construction", () => {
  const inputs = [
    resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-generic-defaults.zs",
    ),
    resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-generic-defaults-modules/main.zs",
    ),
  ];
  const directory = mkdtempSync("/tmp/z-native-generic-defaults-");
  try {
    for (const [index, input] of inputs.entries()) {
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
        /Z___z_mono_[A-Za-z0-9_]+___default_attempts\(void\)/,
      );
      assert.match(
        emission.stdout,
        /Z___z_mono_[A-Za-z0-9_]+___default_history\(void\)/,
      );
      assert.match(
        emission.stdout,
        /\.attempts = Z___z_mono_[A-Za-z0-9_]+___default_attempts\(\)/,
      );
      assert.match(
        emission.stdout,
        /\.history = Z___z_mono_[A-Za-z0-9_]+___default_history\(\)/,
      );

      const executable = resolve(directory, `program-${index}`);
      const compilation = spawnSync(
        "clang",
        ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
        { encoding: "utf8", input: emission.stdout },
      );
      assert.equal(compilation.status, 0, compilation.stderr);
      const execution = spawnSync(executable, [], { encoding: "utf8" });
      assert.equal(execution.status, 0, execution.stderr);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("evaluates ordinary value-struct defaults across native modules", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-struct-defaults-modules/main.zs",
  );
  const directory = mkdtempSync("/tmp/z-native-struct-defaults-");
  try {
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8" },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(emission.stdout, /Z_Application___default_builder\(\)/);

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
}, 240_000);

test("specializes generic value-struct deinit through native cleanup", () => {
  const cases = [
    {
      input: resolve(
        projectRoot,
        "tests/fixtures/self-host-emit-generic-deinit.zs",
      ),
      expectedStdout: "drop 2\ndrop 1\n",
      specializationCount: 2,
    },
    {
      input: resolve(
        projectRoot,
        "tests/fixtures/self-host-emit-generic-deinit-modules/main.zs",
      ),
      expectedStdout: "module drop 3\n",
      specializationCount: 1,
    },
  ];
  const directory = mkdtempSync("/tmp/z-native-generic-deinit-");
  try {
    for (const [index, testCase] of cases.entries()) {
      const parity = spawnSync(
        process.execPath,
        [cli, "check", testCase.input, "--native-frontend"],
        { encoding: "utf8" },
      );
      assert.equal(parity.status, 0, parity.stderr);

      const emission = spawnSync(
        process.execPath,
        [cli, "self-host-emit", testCase.input],
        { encoding: "utf8" },
      );
      assert.equal(emission.status, 0, emission.stderr);
      assert.equal(
        [...emission.stdout.matchAll(
          /static __attribute__\(\(unused\)\) void Z___z_mono_[A-Za-z0-9_]+_deinit\([^)]*\) \{/g,
        )].length,
        testCase.specializationCount,
      );
      const executable = resolve(directory, `program-${index}`);
      const compilation = spawnSync(
        "clang",
        ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
        { encoding: "utf8", input: emission.stdout },
      );
      assert.equal(compilation.status, 0, compilation.stderr);
      const execution = spawnSync(executable, [], { encoding: "utf8" });
      assert.equal(execution.status, 0, execution.stderr);
      assert.equal(execution.stdout, testCase.expectedStdout);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("specializes independently generic aggregate methods natively", () => {
  const inputs = [
    resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-generic-methods.zs",
    ),
    resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-generic-methods-modules/main.zs",
    ),
  ];
  const directory = mkdtempSync("/tmp/z-native-generic-methods-");
  try {
    for (const [index, input] of inputs.entries()) {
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
        /Z_[A-Za-z0-9_]+_[A-Za-z0-9_]+__Function_[A-Za-z0-9_]+\(/,
      );
      assert.doesNotMatch(emission.stdout, /preserve<i32>/);
      if (index === 0) {
        assert.match(
          emission.stdout,
          /Z_String Z_[A-Za-z0-9_]+_choose__Function_[A-Za-z0-9_]+\(/,
        );
        assert.match(emission.stdout, /Z_String_deinit\(&selected\)/);
      }

      const executable = resolve(directory, `program-${index}`);
      const compilation = spawnSync(
        "clang",
        ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
        { encoding: "utf8", input: emission.stdout },
      );
      assert.equal(compilation.status, 0, compilation.stderr);
      const execution = spawnSync(executable, [], { encoding: "utf8" });
      assert.equal(execution.status, 0, execution.stderr);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("specializes demand-driven generic free functions natively", () => {
  const inputs = [
    resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-generic-functions.zs",
    ),
    resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-generic-functions-modules/main.zs",
    ),
  ];
  const directory = mkdtempSync("/tmp/z-native-generic-functions-");
  try {
    for (const [index, input] of inputs.entries()) {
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
        /[A-Za-z0-9_]+__Function_[A-Za-z0-9_]+\(/,
      );
      assert.doesNotMatch(emission.stdout, /identity<i32>|preserve<String>/);
      if (index === 0) {
        const i32IdentityDefinitions = emission.stdout.match(
          /int32_t _z_function_\d+_identity__Function_[A-Za-z0-9_]+\(int32_t value\) \{/g,
        ) ?? [];
        assert.equal(i32IdentityDefinitions.length, 1);
        assert.match(
          emission.stdout,
          /Z___z_Result_String_GenericFunctionError _z_function_\d+_require__Function_[A-Za-z0-9_]+\(Z_String value, bool fail\)/,
        );
        assert.match(emission.stdout, /Z_String_deinit\(&value\)/);
      } else {
        assert.match(
          emission.stdout,
          /_z_function_[0-9]+_identity__Function_[A-Za-z0-9_]+/,
        );
      }

      const executable = resolve(directory, `program-${index}`);
      const compilation = spawnSync(
        "clang",
        ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
        { encoding: "utf8", input: emission.stdout },
      );
      assert.equal(compilation.status, 0, compilation.stderr);
      const execution = spawnSync(executable, [], { encoding: "utf8" });
      assert.equal(execution.status, 0, execution.stderr);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("emits static struct and class methods as direct native calls", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-static-method.zs",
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
    /Z_Range Z_Range_normalized\(int32_t left, int32_t right\)/,
  );
  assert.match(
    emission.stdout,
    /Z___z_Result_Range_InvalidRange Z_Range_checked\(int32_t left, int32_t right\)/,
  );
  assert.match(
    emission.stdout,
    /int32_t Z_NumberPolicy_clamp\(int32_t value, int32_t minimum, int32_t maximum\)/,
  );
  assert.match(
    emission.stdout,
    /\.payload = \{ \.success = Z_Range_normalized\(left, right\)/,
  );
  assert.match(
    emission.stdout,
    /Z_Range normalized = Z_Range_normalized\(9, 2\);/,
  );
  assert.match(
    emission.stdout,
    /int32_t clamped = Z_NumberPolicy_clamp\(50, 0, 10\);/,
  );
  assert.doesNotMatch(
    emission.stdout,
    /Z_Range_normalized\([^)]*self/,
  );

  const directory = mkdtempSync("/tmp/z-native-static-method-");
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
}, 240_000);

test("materializes populated Array temporaries for native call-scoped borrows", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-borrowed-array-temporary.zs",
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
    /Z___z_Array_i32 _z_stage1_borrow_\d+ = Z___z_Array_i32_from/,
  );
  assert.match(
    emission.stdout,
    /sum\(&\(_z_stage1_borrow_\d+\)\)/,
  );
  assert.match(
    emission.stdout,
    /Z___z_Array_i32_deinit\(&_z_stage1_borrow_\d+\)/,
  );

  const directory = mkdtempSync("/tmp/z-native-borrowed-array-temporary-");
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
}, 240_000);

test("scopes borrowed temporaries to short-circuit operands and loop conditions in both compilers", () => {
  const input = resolve(projectRoot, "tests/fixtures/short-circuit-borrowed-temporaries.zs");
  // A skipped right operand makes no temporary and runs no call; a loop
  // condition makes its temporaries again on every iteration.
  const expected = [
    "or taken", "evaluated 2", "or right", "named r1", "evaluated 1", "named n22", "both",
    "evaluated 2", "evaluated 2", "evaluated 2", "named m00", "named m11", "n=3 m=2", "",
  ].join("\n");
  const stage0 = compileToC(readFileSync(input, "utf8"), input);
  const native = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", timeout: 120_000, maxBuffer: 16 * 1024 * 1024,
  });
  assert.equal(native.status, 0, native.stderr);
  const directory = mkdtempSync("/tmp/z-short-circuit-temporaries-");
  try {
    for (const [tier, generated] of [["stage0", stage0], ["native", native.stdout]]) {
      for (const optimization of ["-O0", "-O2"]) {
        const executable = resolve(directory, tier + optimization);
        const built = spawnSync("clang", ["-x", "c", "-std=c11", optimization, "-Wall", "-Wextra", "-Werror",
          "-fsanitize=undefined", "-fno-sanitize-recover=all", "-", "-o", executable], {
          encoding: "utf8", input: generated, timeout: 30_000,
        });
        assert.equal(built.status, 0, `${tier}: ${built.stderr}`);
        const run = spawnSync(executable, [], { encoding: "utf8", timeout: 10_000 });
        assert.equal(run.status, 0, `${tier}${optimization}: ${run.stderr}`);
        assert.equal(run.stdout, expected, `${tier}${optimization}`);
      }
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("lends cleanup-bearing aggregate temporaries for one call in both compilers", () => {
  const input = resolve(projectRoot, "tests/fixtures/borrowed-aggregate-temporaries.zs");
  // Each fresh aggregate lent with `in` is destroyed exactly once, right after
  // its call, on every call shape. A skipped operand or ternary branch
  // creates no temporary and evaluates nothing.
  const expected = [
    "released call", "call 6", "released m6", "method 12", "released ctor", "ctor 4", "label 7",
    "released discarded", "released cond", "released loop", "released loop", "released loop", "count 4",
    "released else!", "pick 5", "evaluated 2", "pick text 6", "released ret1", "early 4",
    "released good", "released bad", "good 4", "bad rejected", "",
  ].join("\n");
  const stage0 = compileToC(readFileSync(input, "utf8"), input);
  const native = spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", timeout: 120_000, maxBuffer: 16 * 1024 * 1024,
  });
  assert.equal(native.status, 0, native.stderr);
  const directory = mkdtempSync("/tmp/z-borrowed-aggregate-temporaries-");
  try {
    for (const [tier, generated] of [["stage0", stage0], ["native", native.stdout]]) {
      for (const optimization of ["-O0", "-O2"]) {
        const executable = resolve(directory, tier + optimization);
        const built = spawnSync("clang", ["-x", "c", "-std=c11", optimization, "-Wall", "-Wextra", "-Werror",
          "-fsanitize=address,undefined", "-fno-sanitize-recover=all", "-", "-o", executable], {
          encoding: "utf8", input: generated, timeout: 30_000,
        });
        assert.equal(built.status, 0, `${tier}: ${built.stderr}`);
        const run = spawnSync(executable, [], { encoding: "utf8", timeout: 10_000 });
        assert.equal(run.status, 0, `${tier}${optimization}: ${run.stderr}`);
        assert.equal(run.stdout, expected, `${tier}${optimization}`);
      }
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("emits the String runtime when String appears only inside another type", () => {
  const source = `function empty(in values: Array<String>): boolean { return values.length == 0; }
    function main(): i32 { return empty(Array<String>()) ? 0 : 1; }`;
  const directory = mkdtempSync("/tmp/z-string-runtime-nested-");
  try {
    const executable = resolve(directory, "program");
    const built = spawnSync("clang", ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable], {
      encoding: "utf8", input: compileToC(source, "nested-string.zs"), timeout: 30_000,
    });
    assert.equal(built.status, 0, built.stderr);
    assert.equal(spawnSync(executable, [], { encoding: "utf8" }).status, 0);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("rejects unknown dynamic Array methods in both semantic frontends", () => {
  const directory = mkdtempSync("/tmp/z-native-array-methods-");
  const input = resolve(directory, "main.zs");
  const sources = [
    `function main(): i32 {
      let values = Array<i32>(); values.unshift(1); return 0;
    }`,
    `class Collection {
      values: Array<i32>;
      function add(inout this): void { this.values.unshift(1); }
    }`,
    `type Values = Array<i32>;
    function add(inout values: Values): void { values.unshift(1); }`,
    `import { Values } from "./model.zs";
    function add(inout values: Values): void { values.unshift(1); }`,
    `function inspect(in values: readonly Array<i32>): void { values.unshift(1); }`,
    `struct Holder { values: Array<i32>; }
    function inspect(in holder: Holder): void {
      const observed = view holder.values; observed.unshift(1);
    }`,
  ];
  try {
    writeFileSync(resolve(directory, "model.zs"), "export type Values = Array<i32>;\n");
    for (const source of sources) {
      writeFileSync(input, source);
      // Check native resolution directly: a Stage 0-first parity check could
      // reject the input before exercising the missing native diagnostic.
      for (const command of ["check", "self-host-resolve"]) {
        const result = spawnSync(process.execPath, [cli, command, input], {
          encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
        });
        assert.equal(result.status, 1, `${command}\n${source}\n${result.stderr}`);
        assert.match(result.stderr, /Array has no method "unshift"/);
      }
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 180_000);

test("rejects readonly intermediate assignment paths in both semantic frontends", () => {
  const directory = mkdtempSync("/tmp/z-native-readonly-paths-");
  const input = resolve(directory, "main.zs");
  const sources = [
    `class State { count: i32; }
    class Owner {
      readonly state: State;
      function update(inout this): void { this.state.count = 1; }
    }`,
    `struct State { count: i32; }
    struct Owner { readonly state: State; }
    function update(inout owner: Owner): void { owner.state.count = 1; }`,
    `import { Owner } from "./model.zs";
    function update(inout owner: Owner): void { owner.state.count = 1; }`,
    `class State { count: i32; }
    struct Middle { inner: State; }
    struct Owner { readonly state: Middle; }
    function update(inout owner: Owner): void { owner.state.inner.count = 1; }`,
    `class State { count: i32; }
    struct Owner<T> { readonly state: T; }
    type Application = Owner<State>;
    function update(inout owner: Application): void { owner.state.count = 1; }`,
    `class State { count: i32; }
    struct Owner { readonly state: Array<State>; }
    function update(inout owner: Owner): void { owner.state[0].count = 1; }`,
    `class State { count: i32; }
    class Owner {
      readonly state: State;
      constructor(state: State) { this.state = state; this.state.count = 1; }
    }`,
  ];
  try {
    writeFileSync(resolve(directory, "model.zs"),
      "export class State { count: i32; }\nexport struct Owner { readonly state: State; }\n");
    for (const source of sources) {
      writeFileSync(input, source);
      for (const command of ["check", "self-host-resolve"]) {
        const result = spawnSync(process.execPath, [cli, command, input], {
          encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
        });
        assert.equal(result.status, 1, `${command}\n${source}\n${result.stderr}`);
        assert.match(result.stderr, /cannot assign to readonly field "state"/);
      }
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 180_000);

test("checks where task and await may hop to a main-thread function in both semantic frontends", () => {
  const directory = mkdtempSync("/tmp/z-native-placement-context-");
  const input = resolve(directory, "main.zs");
  const rejected: Array<[string, RegExp]> = [
    // A synchronous helper has no task scope to own the child.
    [`import console from "std/console";
import { thread } from "std/thread";
@thread(main)
function report(): void {
  console.log("nope");
}
function helper(): void {
  task report();
}
async function main(): i32 {
  const worker = thread.spawn((): void => {
    helper();
  });
  await worker;
  return 0;
}`, /:8:3: (error(\[Z0703\])?: )?task requires an enclosing async function/],
    [`import { thread } from "std/thread";
@thread(main)
function value(): i32 { return 1; }
function helper(): i32 {
  return await value();
}
function main(): i32 { return helper(); }`,
    /:5:10: (error(\[Z0701\])?: )?await requires an enclosing async function/],
  ];
  // Directly in a synchronous worker body, and in a closure nested in one.
  const accepted = [`import console from "std/console";
import { thread } from "std/thread";
@thread(main)
function report(): void {
  console.log("direct");
}
async function main(): i32 {
  const worker = thread.spawn((): void => {
    task report();
  });
  await worker;
  return 0;
}`, `import console from "std/console";
import { thread } from "std/thread";
@thread(main)
function report(): void {
  console.log("nested");
}
async function main(): i32 {
  const worker = thread.spawn((): void => {
    const nested = (): void => {
      task report();
    };
    nested();
  });
  await worker;
  return 0;
}`];
  try {
    for (const [source, expected] of rejected) {
      writeFileSync(input, source);
      for (const command of ["check", "self-host-resolve"]) {
        const result = spawnSync(process.execPath, [cli, command, input], {
          encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
        });
        assert.notEqual(result.status, 0, `${command}: ${source}`);
        assert.match(result.stderr, expected, command);
      }
    }
    for (const source of accepted) {
      writeFileSync(input, source);
      for (const command of ["check", "self-host-resolve"]) {
        const result = spawnSync(process.execPath, [cli, command, input], {
          encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
        });
        assert.equal(result.status, 0, `${command}: ${result.stderr}`);
      }
    }
    // Natively, a task must be started directly in the thread.spawn closure.
    writeFileSync(input, accepted[1]);
    const nested = spawnSync(process.execPath, [cli, "self-host-emit", input], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.notEqual(nested.status, 0);
    assert.match(nested.stderr,
      /:10:7: error\[Z0700\]: .*inside a closure nested in a worker is not executable in the native compiler yet/);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("rejects class construction without new and non-reference T | null in both semantic frontends", () => {
  const directory = mkdtempSync("/tmp/z-native-construction-nullability-");
  const input = resolve(directory, "main.zs");
  const rejected: Array<[string, RegExp]> = [
    [`class Box {
  value: i32;
}
function main(): i32 {
  const box = Box({ value: 1 });
  return box.value - 1;
}`, /:5:15: (error: )?class construction requires new Box\(\{ \.\.\. \}\)/],
    [`class Holder<T> { value: T; }
type Alias = Holder<i32>;
function main(): i32 { const held = Alias({ value: 1 }); return held.value - 1; }`,
    /:3:37: (error: )?class construction requires new Holder<i32>\(\{ \.\.\. \}\)/],
    [`class Box { value: i32; constructor(value: i32) { this.value = value; } }
function main(): i32 { const box = Box(1); return box.value - 1; }`,
    /:2:36: (error: )?class construction requires new Box\(\{ \.\.\. \}\)/],
    [`struct Point { x: i32; }
function take(value: Point | null): i32 { return 0; }
function main(): i32 { return 0; }`,
    /:2:22: (error: )?"Point \| null" currently requires an imported Objective-C reference type/],
    [`class Box { value: i32; }
struct Holder { box: Box | null; }
function main(): i32 { return 0; }`,
    /:2:22: (error: )?"Box \| null" currently requires an imported Objective-C reference type/],
    [`function main(): i32 { const value: i32 | null = null; return 0; }`,
    /:1:37: (error: )?"i32 \| null" currently requires an imported Objective-C reference type/],
    [`struct Point { x: i32; }
function visit(callback: (value: i32) => Point | null): i32 { return 0; }
function main(): i32 { return 0; }`,
    /:2:26: (error: )?"Point \| null" currently requires an imported Objective-C reference type/],
  ];
  const accepted = `class Box { value: i32; }
struct Point { x: i32; }
function main(): i32 {
  const box = new Box({ value: 1 });
  const point = Point({ x: 1 });
  return box.value - point.x;
}`;
  try {
    for (const [source, expected] of rejected) {
      writeFileSync(input, source);
      for (const command of ["check", "self-host-resolve"]) {
        const result = spawnSync(process.execPath, [cli, command, input], {
          encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
        });
        assert.equal(result.status, 1, `${command}\n${source}\n${result.stderr}`);
        assert.match(result.stderr, expected, `${command}\n${source}`);
      }
    }
    writeFileSync(input, accepted);
    for (const command of ["check", "self-host-resolve"]) {
      const result = spawnSync(process.execPath, [cli, command, input], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(result.status, 0, `${command}\n${result.stderr}`);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 180_000);

test("checks scoped child-task borrows of whole bindings and struct fields in both semantic frontends", () => {
  const directory = mkdtempSync("/tmp/z-native-task-loans-");
  const input = resolve(directory, "main.zs");
  const prelude = `import { delay } from "std/time";
import { thread } from "std/thread";
struct Point { x: i32; y: i32; }
struct Inner { x: i32; y: i32; }
struct Holder { inner: Inner; count: i32; }
class Counter { value: i32; }
struct Shared { counter: Counter; count: i32; }
struct Wrapper { shared: Shared; count: i32; }
async function bump(inout value: i32): void { await delay(1); value = value + 1; }
async function bumpBoth(inout first: i32, inout second: i32): void { await delay(1); first = first + 1; second = second + 1; }
async function observe(in value: i32): i32 { await delay(1); return value; }
async function inspect(in point: Point): i32 { await delay(1); return point.x; }
async function replace(inout point: Point): void { point.x = 0; }
async function fill(out point: Point): void { point = Point({ x: 1, y: 1 }); }
async function share(inout shared: Shared): void { return; }
async function sum(values: Slice<i32>): i32 { return values[0]; }
function touch(inout point: Point): void { point.x = 2; }
`;
  // Each body becomes `main`; an expected `line:column: error` is the
  // diagnostic both frontends must report, and null means both accept.
  const cases: Array<[string, string, string | null]> = [
    ["acceptance", `let point = Point({ x: 40, y: 41 });
  async scope {
    const x = task bump(inout point.x);
    task bump(inout point.y);
    await x;
    point.x = point.x + 1;
  }
  return (point.x == 42 && point.y == 42) ? 0 : 1;`, null],
    ["direct-await", `let point = Point({ x: 41, y: 0 });
  await bump(inout point.x);
  const seen = await observe(in point.x);
  return seen - 42;`, null],
    ["two-fields-one-child", `let point = Point({ x: 41, y: 41 });
  async scope {
    const both = task bumpBoth(inout point.x, inout point.y);
    await both;
    point.x = point.x + 0;
  }
  return 0;`, null],
    ["cancel-release", `let point = Point({ x: 41, y: 41 });
  async scope {
    const x = task bump(inout point.x);
    await x.cancel();
    point.x = 42;
  }
  return 0;`, null],
    ["scope-exit-release", `let point = Point({ x: 40, y: 41 });
  async scope {
    task bump(inout point.x);
    task bump(inout point.y);
  }
  point.x = point.x + 1;
  return 0;`, null],
    ["sibling-access", `let holder = Holder({ inner: Inner({ x: 1, y: 1 }), count: 0 });
  async scope {
    const x = task bump(inout holder.inner.x);
    holder.inner.y = holder.inner.y + 1;
    holder.count = 1;
    await x;
  }
  return 0;`, null],
    ["every-path-join", `let point = Point({ x: 41, y: 0 });
  const normal = true;
  async scope {
    const x = task bump(inout point.x);
    if (normal) {
      await x;
    } else {
      await x.cancel();
    }
    point.x = point.x + 1;
  }
  return 0;`, null],
    ["same-field", `let point = Point({ x: 40, y: 41 });
  async scope {
    task bump(inout point.x);
    task bump(inout point.x);
  }
  return 0;`, "22:27: error[Z0704]: cannot borrow \"point.x\" as inout while an active inout loan exists"],
    ["whole-borrow", `let point = Point({ x: 40, y: 41 });
  async scope {
    task bump(inout point.x);
    task replace(inout point);
  }
  return 0;`, "22:18: error[Z0704]: cannot borrow \"point\" as inout while an active inout loan exists"],
    ["whole-read", `let point = Point({ x: 40, y: 41 });
  async scope {
    task bump(inout point.x);
    const seen = await inspect(in point);
  }
  return 0;`, "22:35: error[Z0704]: cannot read \"point\" while a child task mutably borrows it"],
    ["whole-replace", `let point = Point({ x: 40, y: 41 });
  async scope {
    task bump(inout point.x);
    point = Point({ x: 0, y: 0 });
  }
  return 0;`, "22:5: error[Z0704]: cannot mutate \"point\" while a child task borrows it"],
    ["one-branch-join", `let point = Point({ x: 40, y: 41 });
  const join = true;
  async scope {
    const x = task bump(inout point.x);
    if (join) { await x; }
    point.x = 1;
  }
  return 0;`, "24:5: error[Z0704]: cannot read \"point.x\" while a child task mutably borrows it"],
    ["other-loan-after-join", `let point = Point({ x: 40, y: 41 });
  async scope {
    const x = task bump(inout point.x);
    task bump(inout point.y);
    await x;
    point.x = point.x + 1;
    const seen = point.y;
  }
  return 0;`, "25:18: error[Z0704]: cannot read \"point.y\" while a child task mutably borrows it"],
    ["in-field-then-write", `let point = Point({ x: 42, y: 0 });
  async scope {
    task observe(in point.x);
    point.y = 1;
    point.x = 1;
  }
  return 0;`, "23:11: error[Z0704]: cannot mutate \"point.x\" while a child task borrows it"],
    ["sync-inout-same-field", `let point = Point({ x: 40, y: 41 });
  async scope {
    task observe(in point.x);
    touch(inout point);
  }
  return 0;`, "22:11: error[Z0704]: cannot mutate \"point\" while a child task borrows it"],
    ["class-root-field", `let counter = new Counter({ value: 1 });
  await bump(inout counter.value);
  return 0;`, "20:28: error[Z0704]: a projected borrow across an async suspension requires a stored value-struct field without ARC class or view storage"],
    ["arc-storage-field", `let wrapper = Wrapper({ shared: Shared({ counter: new Counter({ value: 1 }), count: 0 }), count: 0 });
  await share(inout wrapper.shared);
  return 0;`, "20:29: error[Z0704]: a projected borrow across an async suspension requires a stored value-struct field without ARC class or view storage"],
    ["no-scope", `let point = Point({ x: 40, y: 41 });
  const x = task bump(inout point.x);
  await x;
  return 0;`, "20:35: error[Z0704]: child-task mutable borrow of \"point\" requires an explicit async scope"],
    ["in-no-scope", `const point = Point({ x: 40, y: 41 });
  const seen = task inspect(point);
  return await seen;`, "20:29: error[Z0704]: child-task borrow of \"point\" requires an explicit async scope"],
    ["slice-no-scope", `let values = [1, 2, 3];
  const total = task sum(values);
  return await total;`, "20:26: error[Z0704]: child-task Slice borrow of \"values\" requires an explicit async scope"],
    ["out-child", `let point = Point({ x: 40, y: 41 });
  async scope {
    task fill(out point);
  }
  return 0;`, "21:15: error[Z0704]: child-task output borrow of \"point\" is not supported"],
    ["in-then-inout", `let point = Point({ x: 40, y: 41 });
  async scope {
    task inspect(point);
    task replace(inout point);
  }
  return 0;`, "22:18: error[Z0704]: cannot borrow \"point\" as inout while an active in loan exists"],
    ["in-then-mutate", `let point = Point({ x: 40, y: 41 });
  async scope {
    task inspect(point);
    point.x = 1;
  }
  return 0;`, "22:11: error[Z0704]: cannot mutate \"point\" while a child task borrows it"],
    ["loop-join", `let point = Point({ x: 40, y: 41 });
  let index = 0;
  while (index < 1) {
    async scope {
      const child = task replace(inout point);
      await child;
      point.x = 2;
    }
    index = index + 1;
  }
  return 0;`, "25:7: error[Z0704]: cannot read \"point\" while a child task mutably borrows it"],
  ];
  try {
    for (const [name, body, expected] of cases) {
      writeFileSync(input, `${prelude}async function main(): i32 {\n  ${body}\n}\n`);
      for (const command of ["check", "self-host-resolve"]) {
        const result = spawnSync(process.execPath, [cli, command, input], {
          encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
        });
        if (expected === null) {
          assert.equal(result.status, 0, `${command} ${name}\n${result.stderr}`);
        } else {
          assert.equal(result.status, 1, `${command} ${name}\n${result.stderr}`);
          assert.ok(result.stderr.includes(`main.zs:${expected}`), `${command} ${name}\n${result.stderr}`);
        }
      }
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 600_000);

test("runs scoped async field borrows natively as Stage 0 does", () => {
  const directory = mkdtempSync("/tmp/z-native-field-borrows-");
  const prelude = `import { delay } from "std/time";
struct Point { x: i32; y: i32; }
struct Inner { x: i32; y: i32; }
struct Holder { inner: Inner; count: i32; }
async function bump(inout value: i32): void { await delay(1); value = value + 1; }
async function bumpBoth(inout first: i32, inout second: i32): void { await delay(1); first = first + 1; second = second + 1; }
async function bumpLater(inout value: i32): void { await delay(1000); value = value + 100; }
async function bumpOrFail(inout value: i32, fail: boolean): void throws i32 {
  await delay(1);
  value = value + 1;
  if (fail) throw 7;
}
async function both(inout point: Point): void {
  async scope {
    task bump(inout point.x);
    task bump(inout point.y);
  }
}
async function directHelper(): i32 {
  let point = Point({ x: 41, y: 0 });
  await bump(inout point.x);
  return point.x;
}
async function observe(in value: i32): i32 { await delay(1); return value; }
`;
  // Each body becomes `main` and must return 0 from both compilers.
  const cases: Array<[string, string]> = [
    ["acceptance", `let point = Point({ x: 40, y: 41 });
  async scope {
    const x = task bump(inout point.x);
    task bump(inout point.y);
    await x;
    point.x = point.x + 1;
  }
  return (point.x == 42 && point.y == 42) ? 0 : 1;`],
    ["two-fields-one-child", `let point = Point({ x: 41, y: 41 });
  async scope {
    const pair = task bumpBoth(inout point.x, inout point.y);
    await pair;
  }
  return (point.x == 42 && point.y == 42) ? 0 : 1;`],
    ["nested-fields", `let holder = Holder({ inner: Inner({ x: 41, y: 41 }), count: 0 });
  async scope {
    const x = task bump(inout holder.inner.x);
    task bump(inout holder.inner.y);
    holder.count = 5;
    await x;
  }
  return (holder.inner.x == 42 && holder.inner.y == 42 && holder.count == 5) ? 0 : 1;`],
    ["borrowed-parameter-root", `let point = Point({ x: 41, y: 41 });
  await both(inout point);
  return (point.x == 42 && point.y == 42) ? 0 : 1;`],
    ["throwing-child", `let point = Point({ x: 41, y: 41 });
  async scope {
    const x = task bumpOrFail(inout point.x, true);
    task bump(inout point.y);
    const outcome = attempt await x;
    const code = match (outcome) {
      success => 0;
      failure(error) => error;
    };
    if (code != 7) return 2;
  }
  return (point.x == 42 && point.y == 42) ? 0 : 1;`],
    ["cancel-in-flight", `let point = Point({ x: 41, y: 41 });
  async scope {
    const x = task bumpLater(inout point.x);
    task bump(inout point.y);
    await delay(1);
    await x.cancel();
    point.x = point.x + 1;
  }
  return (point.x == 42 && point.y == 42) ? 0 : 1;`],
    ["direct-await-helper", `const value = await directHelper();
  return value == 42 ? 0 : 1;`],
    ["implicit-in-field", `let point = Point({ x: 42, y: 0 });
  async scope {
    const seen = task observe(point.x);
    point.y = 42;
    const value = await seen;
    point.y = point.y - value;
  }
  return point.y;`],
  ];
  try {
    for (const [name, body] of cases) {
      const input = resolve(directory, `${name}.zs`);
      writeFileSync(input, `${prelude}async function main(): i32 {\n  ${body}\n}\n`);
      const stage0 = spawnSync(process.execPath, [cli, "run", input], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(stage0.status, 0, `stage0 ${name}\n${stage0.stderr}`);
      const native = spawnSync(process.execPath, [cli, "self-host-emit", input], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL", maxBuffer: 16 * 1024 * 1024,
      });
      assert.equal(native.status, 0, `native ${name}\n${native.stderr}`);
      if (name === "acceptance") {
        // The child borrows the field in place, not a copy of it.
        assert.match(native.stdout, /&\(_z_stage1_frame_binding_point\.x\)/);
        assert.match(native.stdout, /&\(_z_stage1_frame_binding_point\.y\)/);
      }
      const executable = resolve(directory, name);
      const built = spawnSync("clang", ["-x", "c", "-std=c11", "-O0", "-Wall", "-Wextra", "-Werror", "-pthread",
        "-fsanitize=address,undefined", "-fno-sanitize-recover=all", "-", "-o", executable], {
        encoding: "utf8", input: native.stdout, timeout: 60_000,
      });
      assert.equal(built.status, 0, `${name}\n${built.stderr}`);
      const run = spawnSync(executable, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
      assert.equal(run.status, 0, `native ${name}\n${run.stderr}`);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 600_000);

hostToolchainTest("preserves valid Array methods and readonly reference operations natively", () => {
  const input = resolve(projectRoot, "tests/fixtures/self-host-array-readonly-controls.zs");
  const directory = mkdtempSync("/tmp/z-native-readonly-controls-");
  try {
    for (const command of ["check", "self-host-resolve"]) {
      const result = spawnSync(process.execPath, [cli, command, input], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(result.status, 0, result.stderr);
    }
    for (const command of ["emit", "self-host-emit"]) {
      const emitted = spawnSync(process.execPath, [cli, command, input], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(emitted.status, 0, emitted.stderr);
      for (const optimization of ["-O0", "-O2"]) {
        const executable = resolve(directory, "probe");
        const compilation = spawnSync("clang", ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror",
          optimization, "-fsanitize=undefined", "-fno-sanitize-recover=all", "-", "-o", executable], {
          encoding: "utf8", input: emitted.stdout, timeout: 30_000, killSignal: "SIGKILL",
        });
        assert.equal(compilation.status, 0, compilation.stderr);
        const execution = spawnSync(executable, [], {
          encoding: "utf8", timeout: 5_000, killSignal: "SIGKILL",
        });
        assert.equal(execution.status, 0, execution.stderr || String(execution.signal));
      }
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 180_000);

test("clears dynamic Arrays through native semantic and emission parity", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-array-clear.zs",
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
  assert.match(emission.stdout, /Z___z_Array_Resource_clear\(&\(self->values\)\)/);
  assert.match(emission.stdout, /while \(self->length > 0\).*Z_Resource_deinit/s);

  const directory = mkdtempSync("/tmp/z-native-array-clear-");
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
}, 240_000);

test("composes native Array destructuring, zero-copy rest, and Slice parameters", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-array-destructure.zs",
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
    /const Z___z_Array_i32 \* const _z_array_destructure_\d+ = &\(batch\.values\)/,
  );
  assert.match(
    emission.stdout,
    /->length < 3 \? abort\(\) : \(void\)0/,
  );
  assert.match(
    emission.stdout,
    /\*Z___z_Array_i32_at_unchecked\(_z_array_destructure_\d+, 2\)/,
  );
  assert.match(
    emission.stdout,
    /const Z_Document \* const current = &\(\(\*Z___z_Array_Document_at_unchecked\(_z_array_destructure_\d+, 0\)\)\)/,
  );
  assert.match(
    emission.stdout,
    /typedef struct Z___z_Slice_i32 \{\s+void \*data;\s+size_t length;\s+\} Z___z_Slice_i32;/,
  );
  assert.match(
    emission.stdout,
    /const Z___z_Slice_i32 remaining = Z___z_Array_i32_slice_unchecked\(_z_array_destructure_\d+, 1\)/,
  );
  assert.match(
    emission.stdout,
    /\*Z___z_Slice_i32_at\(&\(remaining\), 1\)/,
  );
  assert.match(
    emission.stdout,
    /const Z___z_Slice_i32 nothing = Z___z_Array_i32_slice_unchecked\(_z_array_destructure_\d+, 0\)/,
  );
  assert.match(
    emission.stdout,
    /const Z___z_Slice_Document remainingDocuments = Z___z_Array_Document_slice_unchecked\(_z_array_destructure_\d+, 1\)/,
  );
  assert.match(
    emission.stdout,
    /\*Z___z_Slice_Document_at\(&\(remainingDocuments\), 0\)/,
  );
  assert.match(
    emission.stdout,
    /int32_t _z_function_\d+_addFirstTwo\(Z___z_Slice_i32 values\)/,
  );
  assert.match(
    emission.stdout,
    /addFirstTwo\(Z___z_Array_i32_slice_unchecked\(&\(batch\.values\), 0\)\)/,
  );
  assert.match(
    emission.stdout,
    /firstTitleLength\(Z___z_Array_Document_slice_unchecked\(&\(documents\), 0\)\)/,
  );

  const directory = mkdtempSync("/tmp/z-native-array-destructure-");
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

  const missingView = resolve(
    projectRoot,
    "tests/fixtures/self-host-reject-array-destructure-without-view.zs",
  );
  const missingViewResult = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", missingView],
    { encoding: "utf8" },
  );
  assert.equal(missingViewResult.status, 1);
  assert.match(
    missingViewResult.stderr,
    /destructuring ownership-bearing Document elements requires an explicit view/,
  );

  const liveView = resolve(
    projectRoot,
    "tests/fixtures/self-host-reject-array-destructure-live-view-mutation.zs",
  );
  const liveViewResult = spawnSync(
    process.execPath,
    [cli, "self-host-resolve", liveView],
    { encoding: "utf8" },
  );
  assert.equal(liveViewResult.status, 1);
  assert.match(
    liveViewResult.stderr,
    /cannot mutate "documents" while view "current" is live/,
  );
}, 240_000);

test("keeps native inferred binding evidence inside its declaration scope", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-parameter-scope.zs",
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
    /size_t _z_function_\d+_inspectRecords\(Z___z_Array_Record const \*records\)/,
  );
  assert.match(emission.stdout, /return _z_function_\d+_takeLength\(&\(\(\*records\)\)\);/);
  assert.doesNotMatch(emission.stdout, /takeLength\(\(\*records\)\)/);

  const directory = mkdtempSync("/tmp/z-native-parameter-scope-");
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
}, 20_000);

test("keeps native test expectations in parser and semantic parity", () => {
  const input = resolve(projectRoot, "tests/fixtures/native-test-expectations.zs");
  const result = spawnSync(
    process.execPath,
    [cli, "check", input, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  assert.match(
    result.stdout,
    /uses 2 inferred local binding native-authoritative contracts/,
  );
  assert.match(
    result.stdout,
    /uses 10 expression native-authoritative contracts/,
  );
});

test("owns Mutex fields through native aggregate lowering", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-mutex-field.zs",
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
  assert.match(emission.stdout, /typedef struct Z_Mutex_RuntimeState/);
  assert.match(emission.stdout, /pthread_mutex_init/);
  assert.match(emission.stdout, /Z_Mutex_RuntimeState_deinit/);
  assert.match(
    emission.stdout,
    /static __attribute__\(\(unused\)\) int32_t Z_Application_answer\(const Z_Application \*self\)/,
  );
  assert.match(
    emission.stdout,
    /static __attribute__\(\(unused\)\) void Z_Application_publish\(Z_Application \*self, int32_t status\)/,
  );
  assert.match(emission.stdout, /Z_Application_publish\(installed, 7\)/);
  assert.match(emission.stdout, /pthread_mutex_lock/);
  assert.match(emission.stdout, /pthread_mutex_unlock/);
  assert.match(emission.stdout, /mutex_with_lock_Z_Application_increment_[0-9]+_body/);
  assert.match(emission.stdout, /int32_t const \*completed/);
  assert.match(
    emission.stdout,
    /Z_Snapshot_release\(snapshot\);[\s\S]*return _z_stage1_return_/,
  );
  assert.match(emission.stdout, /PTHREAD_MUTEX_INITIALIZER/);
  assert.match(
    emission.stdout,
    /__atomic_fetch_sub\(&self->_z_refcount, 1, __ATOMIC_ACQ_REL\)/,
  );

  const directory = mkdtempSync("/tmp/z-native-mutex-field-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
  rmSync(directory, { recursive: true, force: true });
}, 30_000);

test("emits and runs source-backed std/json through the native Z AST", () => {
  const input = resolve(projectRoot, "tests/fixtures/std-json-smoke.zs");
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /const Z___z_Map_6_StringJsonValue_Entry entry = .*?\.entries\[/);
  assert.match(emission.stdout, /Z_TEMPLATE_U64/);
  assert.match(emission.stdout, /Z_TEMPLATE_F64/);
  assert.doesNotMatch(emission.stdout, /json\.(?:parse|stringify)/);

  const directory = mkdtempSync("/tmp/z-self-host-json-");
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
}, 120_000);

test("derives typed JSON codecs through the native Z AST", () => {
  const input = resolve(projectRoot, "tests/fixtures/std-json-typed.zs");
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /Z_JsonDerivedReader/);
  assert.doesNotMatch(
    emission.stdout,
    /the compiler did not materialize json\.decode<T>/,
  );

  const directory = mkdtempSync("/tmp/z-self-host-json-typed-");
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
}, 120_000);

test("rejects ambiguous and unsupported Option JSON codecs natively", () => {
  const directory = mkdtempSync("/tmp/z-self-host-json-option-negative-");
  const input = resolve(directory, "main.zs");
  try {
    for (const [type, message] of [
      ["Option<Option<String>>", /JSON null cannot distinguish none from some\(none\)/],
      ["Option<f32>", /4:102: error: cannot derive JSON for "Value" because field "value" has unsupported type "Option<f32>"/],
      ["Array<Option<String>>", /field "value" has unsupported type "Array<Option<String>>"/],
    ] as const) {
      writeFileSync(input, `
        import json from "std/json";
        struct Value { value: ${type}; }
        function encode(in value: Value): String throws json.JsonEncodeError { return try json.encode(in value); }
        function main(): i32 { return 0; }
      `);
      const emission = spawnSync(process.execPath, [cli, "self-host-emit", input], {
        encoding: "utf8",
        timeout: 120000,
      });
      assert.equal(emission.status, 1, emission.stderr);
      assert.match(emission.stderr, message);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 240_000);

test("emits nested value-producing matches through the native Z AST", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-nested-value-match.zs",
  );
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);

  const directory = mkdtempSync("/tmp/z-self-host-nested-value-match-");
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
}, 120_000);

test("emits and runs the first program directly from the native Z AST", () => {
  const input = resolve(projectRoot, "tests/fixtures/self-host-emit-input.zs");
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /int32_t _z_function_\d+_add\(int32_t a, int32_t b\);/);
  assert.match(emission.stdout, /const int32_t answer = _z_function_\d+_add\(20, 22\);/);

  const directory = mkdtempSync("/tmp/z-self-host-emit-");
  const executable = resolve(directory, "program");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 42, execution.stderr);

  const defaultsInput = resolve(
    projectRoot,
    "examples/language/basics/struct-defaults.zs",
  );
  const defaultsEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", defaultsInput],
    { encoding: "utf8" },
  );
  assert.equal(defaultsEmission.status, 0, defaultsEmission.stderr);
  assert.match(
    defaultsEmission.stdout,
    /Z_RequestOptions defaults = \(Z_RequestOptions\)\{\.retries = 3, \.timeoutMilliseconds = 1000, \.headers = /,
  );
  assert.match(
    defaultsEmission.stdout,
    /Z_RequestOptions patient = \(Z_RequestOptions\)\{\.retries = 3, \.timeoutMilliseconds = 5000/,
  );
  const defaultsExecutable = resolve(directory, "defaults");
  const defaultsCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", defaultsExecutable],
    { encoding: "utf8", input: defaultsEmission.stdout },
  );
  assert.equal(defaultsCompilation.status, 0, defaultsCompilation.stderr);
  const defaultsExecution = spawnSync(defaultsExecutable, [], { encoding: "utf8" });
  assert.equal(defaultsExecution.status, 0, defaultsExecution.stderr);
  assert.equal(defaultsExecution.stdout, "defaults=3, equivalent=3, timeout=5000\n");

  const mapInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-map.zs",
  );
  const mapEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", mapInput],
    { encoding: "utf8" },
  );
  assert.equal(mapEmission.status, 0, mapEmission.stderr);
  assert.match(mapEmission.stdout, /_rehash\(.*?calloc\(capacity, sizeof\(size_t\)\)/s);
  assert.match(mapEmission.stdout, /_set\(&\(indices\), Z_STRING_LITERAL\("answer"\), 42\)/);
  assert.match(mapEmission.stdout, /_get\(&\(indices\), Z_STRING_LITERAL\("answer"\)\)/);
  const mapExecutable = resolve(directory, "map");
  const mapCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", mapExecutable],
    { encoding: "utf8", input: mapEmission.stdout },
  );
  assert.equal(mapCompilation.status, 0, mapCompilation.stderr);
  const mapExecution = spawnSync(mapExecutable, [], { encoding: "utf8" });
  assert.equal(mapExecution.status, 42, mapExecution.stderr);

  const setInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-set.zs",
  );
  const setEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", setInput],
    { encoding: "utf8" },
  );
  assert.equal(setEmission.status, 0, setEmission.stderr);
  assert.match(setEmission.stdout, /_rehash\(.*?calloc\(capacity, sizeof\(size_t\)\)/s);
  assert.match(setEmission.stdout, /_add\(&\(names\), Z_STRING_LITERAL\("alpha"\)\)/);
  assert.match(setEmission.stdout, /_has\(&\(names\), Z_STRING_LITERAL\("missing"\)\)/);
  const setExecutable = resolve(directory, "set");
  const setCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", setExecutable],
    { encoding: "utf8", input: setEmission.stdout },
  );
  assert.equal(setCompilation.status, 0, setCompilation.stderr);
  const setExecution = spawnSync(setExecutable, [], { encoding: "utf8" });
  assert.equal(setExecution.status, 42, setExecution.stderr);

  const transitiveTypeInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-transitive-types/main.zs",
  );
  const transitiveTypeEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", transitiveTypeInput],
    { encoding: "utf8" },
  );
  assert.equal(transitiveTypeEmission.status, 0, transitiveTypeEmission.stderr);
  assert.match(
    transitiveTypeEmission.stdout,
    /int32_t _z_function_\d+_readValue\(Z_Wrapper const \*wrapper\).*?_z_stage1_match_payload_\d+_\d+\.value/s,
  );
  const transitiveTypeExecutable = resolve(directory, "transitive-types");
  const transitiveTypeCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", transitiveTypeExecutable],
    { encoding: "utf8", input: transitiveTypeEmission.stdout },
  );
  assert.equal(transitiveTypeCompilation.status, 0, transitiveTypeCompilation.stderr);
  const transitiveTypeExecution = spawnSync(
    transitiveTypeExecutable,
    [],
    { encoding: "utf8" },
  );
  assert.equal(transitiveTypeExecution.status, 42, transitiveTypeExecution.stderr);

  const matchTryInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-match-try.zs",
  );
  const matchTryEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", matchTryInput],
    { encoding: "utf8" },
  );
  assert.equal(matchTryEmission.status, 0, matchTryEmission.stderr);
  assert.match(
    matchTryEmission.stdout,
    /case Z___z_Option_i32Tag_some:.*?return _z_function_\d+_readValue\(_z_stage1_match_payload_\d+_\d+\);/s,
  );
  const matchTryExecutable = resolve(directory, "match-try");
  const matchTryCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", matchTryExecutable],
    { encoding: "utf8", input: matchTryEmission.stdout },
  );
  assert.equal(matchTryCompilation.status, 0, matchTryCompilation.stderr);
  const matchTryExecution = spawnSync(
    matchTryExecutable,
    [],
    { encoding: "utf8" },
  );
  assert.equal(matchTryExecution.status, 42, matchTryExecution.stderr);

  const moduleInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-modules/main.zs",
  );
  const moduleEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", moduleInput],
    { encoding: "utf8" },
  );
  assert.equal(moduleEmission.status, 0, moduleEmission.stderr);
  assert.match(
    moduleEmission.stdout,
    /typedef struct Z_Point.*?int32_t _z_function_\d+_add\(int32_t first, int32_t second\);.*?Z_Point _z_function_\d+_makePoint\(int32_t x, int32_t y\);.*?int32_t _z_function_\d+_sum\(Z_Point point\);.*?int32_t main\(void\);/s,
  );
  assert.match(
    moduleEmission.stdout,
    /typedef struct Z_Session \{.*?Z_Resource resource;.*?static __attribute__\(\(unused\)\) void Z_Session_deinit\(Z_Session \*self\) \{.*?Z_Resource_deinit\(&self->resource\);.*?int32_t _z_function_\d+_resourceId\(Z_Session session\) \{.*?Z_Session_deinit\(&session\);/s,
  );
  assert.match(
    moduleEmission.stdout,
    /typedef struct Z_ResourceState \{.*?Z_Resource ready;.*?static __attribute__\(\(unused\)\) void Z_ResourceState_deinit\(Z_ResourceState \*self\) \{.*?Z_Resource_deinit\(&self->payload\.ready\);.*?int32_t _z_function_\d+_stateId\(Z_ResourceState value\) \{.*?case Z_ResourceStateTag_ready:.*?Z_Resource_deinit\(&_z_stage1_match_payload_\d+_\d+\);/s,
  );
  assert.match(
    moduleEmission.stdout,
    /int32_t main\(void\) \{.*?Z_Point point = _z_function_\d+_makePoint\(20, 20\);.*?Z_Point directPoint = \(Z_Point\)\{\.x = 1, \.y = 1\};.*?Z_Resource resource = _z_function_\d+_makeResource\(0\);.*?Z_Session session = \(Z_Session\)\{\.resource = resource\};.*?Z_ResourceState current = _z_function_\d+_makeState\(0\);.*?Z_ResourceState direct = \(Z_ResourceState\)\{\.tag = Z_ResourceStateTag_ready, \.payload = \{ \.ready = _z_function_\d+_makeResource\(0\)\}\};.*?Z_ResourceState empty = \(Z_ResourceState\)\{\.tag = Z_ResourceStateTag_empty\};/s,
  );
  assert.equal(
    moduleEmission.stdout.match(/Z_Resource_deinit\(&self->resource\);/g)?.length,
    1,
  );
  const moduleMainBody = moduleEmission.stdout.slice(
    moduleEmission.stdout.indexOf("int32_t main(void) {"),
  );
  assert.doesNotMatch(moduleMainBody, /Z_Resource_deinit\(&resource\);/);
  const moduleExecutable = resolve(directory, "modules");
  const moduleCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", moduleExecutable],
    { encoding: "utf8", input: moduleEmission.stdout },
  );
  assert.equal(moduleCompilation.status, 0, moduleCompilation.stderr);
  const moduleExecution = spawnSync(moduleExecutable, [], { encoding: "utf8" });
  assert.equal(moduleExecution.status, 42, moduleExecution.stderr);

  const collisionA = resolve(directory, "collision-a.zs");
  const collisionB = resolve(directory, "collision-b.zs");
  const collisionMain = resolve(directory, "collision-main.zs");
  writeFileSync(
    collisionA,
    "function helper(value: i32): i32 { return value; }\n"
      + "export function first(value: i32): i32 { return helper(value); }\n",
  );
  writeFileSync(
    collisionB,
    "function helper(value: i32): i32 { return value; }\n"
      + "export function second(value: i32): i32 { return helper(value); }\n",
  );
  writeFileSync(
    collisionMain,
    "import { first } from \"./collision-a.zs\";\n"
      + "import { second } from \"./collision-b.zs\";\n"
      + "function main(): i32 { return first(20) + second(22); }\n",
  );
  const collisionEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", collisionMain],
    { encoding: "utf8" },
  );
  assert.equal(collisionEmission.status, 0, collisionEmission.stderr);
  assert.equal(
    collisionEmission.stdout.match(
      /int32_t _z_function_\d+_helper\(int32_t value\)/g,
    )?.length,
    4,
  );
  assert.doesNotMatch(
    collisionEmission.stdout,
    /(?:^|\n)int32_t helper\(int32_t value\)/,
  );
  const collisionExecutable = resolve(directory, "collision-modules");
  const collisionCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", collisionExecutable],
    { encoding: "utf8", input: collisionEmission.stdout },
  );
  assert.equal(collisionCompilation.status, 0, collisionCompilation.stderr);
  const collisionExecution = spawnSync(
    collisionExecutable,
    [],
    { encoding: "utf8" },
  );
  assert.equal(collisionExecution.status, 42, collisionExecution.stderr);

  const typeCollisionA = resolve(directory, "type-collision-a.zs");
  const typeCollisionB = resolve(directory, "type-collision-b.zs");
  const typeCollisionMain = resolve(directory, "type-collision-main.zs");
  writeFileSync(
    typeCollisionA,
    "struct Value { amount: i32; deinit {} }\n"
      + "enum State { ready Value, }\n"
      + "export function first(amount: i32): i32 {\n"
      + "  const discarded = State.ready(Value({ amount: 0 }));\n"
      + "  const state = State.ready(Value({ amount }));\n"
      + "  return match (state) { ready(value) => value.amount; };\n"
      + "}\n",
  );
  writeFileSync(
    typeCollisionB,
    "struct Value { amount: i32; deinit {} }\n"
      + "enum State { ready Value, }\n"
      + "export function second(amount: i32): i32 {\n"
      + "  const discarded = State.ready(Value({ amount: 0 }));\n"
      + "  const state = State.ready(Value({ amount }));\n"
      + "  return match (state) { ready(value) => value.amount; };\n"
      + "}\n",
  );
  writeFileSync(
    typeCollisionMain,
    "import { first } from \"./type-collision-a.zs\";\n"
      + "import { second } from \"./type-collision-b.zs\";\n"
      + "function main(): i32 { return first(20) + second(22); }\n",
  );
  const typeCollisionEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", typeCollisionMain],
    { encoding: "utf8" },
  );
  assert.equal(typeCollisionEmission.status, 0, typeCollisionEmission.stderr);
  assert.equal(
    typeCollisionEmission.stdout.match(
      /typedef struct Z_module_\d+_Value \{/g,
    )?.length,
    2,
  );
  assert.equal(
    typeCollisionEmission.stdout.match(
      /typedef struct Z_module_\d+_State \{/g,
    )?.length,
    2,
  );
  assert.doesNotMatch(
    typeCollisionEmission.stdout,
    /typedef struct Z_(?:Value|State) \{/,
  );
  assert.equal(
    typeCollisionEmission.stdout.match(
      /static __attribute__\(\(unused\)\) void Z_module_\d+_State_deinit\(Z_module_\d+_State \*self\)/g,
    )?.length,
    4,
  );
  const typeCollisionExecutable = resolve(directory, "type-collision-modules");
  const typeCollisionCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", typeCollisionExecutable],
    { encoding: "utf8", input: typeCollisionEmission.stdout },
  );
  assert.equal(typeCollisionCompilation.status, 0, typeCollisionCompilation.stderr);
  const typeCollisionExecution = spawnSync(
    typeCollisionExecutable,
    [],
    { encoding: "utf8" },
  );
  assert.equal(typeCollisionExecution.status, 42, typeCollisionExecution.stderr);

  const exportedCollisionA = resolve(directory, "exported-collision-a.zs");
  const exportedCollisionB = resolve(directory, "exported-collision-b.zs");
  const exportedCollisionMain = resolve(directory, "exported-collision-main.zs");
  writeFileSync(
    exportedCollisionA,
    "export function duplicate(value: i32): i32 { return value; }\n",
  );
  writeFileSync(
    exportedCollisionB,
    "export function duplicate(value: i32): i32 { return value; }\n",
  );
  writeFileSync(
    exportedCollisionMain,
    "import { duplicate as first } from \"./exported-collision-a.zs\";\n"
      + "import { duplicate as second } from \"./exported-collision-b.zs\";\n"
      + "function main(): i32 { return first(20) + second(22); }\n",
  );
  const exportedCollisionEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", exportedCollisionMain],
    { encoding: "utf8" },
  );
  assert.equal(exportedCollisionEmission.status, 0, exportedCollisionEmission.stderr);
  const exportedCollisionExecutable = resolve(directory, "exported-collision-modules");
  const exportedCollisionCompilation = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", exportedCollisionExecutable,
  ], { encoding: "utf8", input: exportedCollisionEmission.stdout, timeout: 30_000, killSignal: "SIGKILL" });
  assert.equal(exportedCollisionCompilation.status, 0, exportedCollisionCompilation.stderr);
  const exportedCollisionExecution = spawnSync(exportedCollisionExecutable, [], {
    encoding: "utf8", timeout: 5_000, killSignal: "SIGKILL",
  });
  assert.equal(exportedCollisionExecution.status, 42, exportedCollisionExecution.stderr);

  const exportedTypeCollisionA = resolve(
    directory,
    "exported-type-collision-a.zs",
  );
  const exportedTypeCollisionB = resolve(
    directory,
    "exported-type-collision-b.zs",
  );
  const exportedTypeCollisionMain = resolve(
    directory,
    "exported-type-collision-main.zs",
  );
  writeFileSync(
    exportedTypeCollisionA,
    "export struct Shared { value: i32; }\n",
  );
  writeFileSync(
    exportedTypeCollisionB,
    "export struct Shared { value: i32; }\n",
  );
  writeFileSync(
    exportedTypeCollisionMain,
    "import { Shared as First } from \"./exported-type-collision-a.zs\";\n"
      + "import { Shared as Second } from \"./exported-type-collision-b.zs\";\n"
      + "function main(): i32 {\n"
      + "  const first = First({ value: 40 });\n"
      + "  const second = Second({ value: 2 });\n"
      + "  return first.value + second.value;\n"
      + "}\n",
  );
  // Each module's `Shared` is emitted under its module's name.
  const exportedTypeCollisionEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", exportedTypeCollisionMain],
    { encoding: "utf8" },
  );
  assert.equal(exportedTypeCollisionEmission.status, 0, exportedTypeCollisionEmission.stderr);
  const exportedTypeCollisionExecutable = resolve(directory, "exported-type-collision");
  const exportedTypeCollisionCompilation = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", exportedTypeCollisionExecutable,
  ], { encoding: "utf8", input: exportedTypeCollisionEmission.stdout, timeout: 30_000, killSignal: "SIGKILL" });
  assert.equal(exportedTypeCollisionCompilation.status, 0, exportedTypeCollisionCompilation.stderr);
  const exportedTypeCollisionExecution = spawnSync(exportedTypeCollisionExecutable, [], {
    encoding: "utf8", timeout: 5_000, killSignal: "SIGKILL",
  });
  assert.equal(exportedTypeCollisionExecution.status, 42, exportedTypeCollisionExecution.stderr);

  const controlFlowInput = resolve(projectRoot, "tests/fixtures/self-host-emit-control-flow.zs");
  const controlFlowEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", controlFlowInput],
    { encoding: "utf8" },
  );
  assert.equal(controlFlowEmission.status, 0, controlFlowEmission.stderr);
  assert.match(controlFlowEmission.stdout, /while \(current <= limit\)/);
  assert.match(controlFlowEmission.stdout, /if \(answer == 120\)/);
  const controlFlowExecutable = resolve(directory, "control-flow");
  const controlFlowCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", controlFlowExecutable],
    { encoding: "utf8", input: controlFlowEmission.stdout },
  );
  assert.equal(controlFlowCompilation.status, 0, controlFlowCompilation.stderr);
  const controlFlowExecution = spawnSync(controlFlowExecutable, [], { encoding: "utf8" });
  assert.equal(controlFlowExecution.status, 0, controlFlowExecution.stderr);

  const nativeIntegerInput = resolve(directory, "native-integers.zs");
  writeFileSync(
    nativeIntegerInput,
    "function addSize(value: usize): usize { return value + 2; }\n"
      + "function doubleByte(value: u8): u8 { return value * 2; }\n"
      + "function halveSize(value: usize): usize { return value / 2; }\n"
      + "function remainderByte(value: u8): u8 { return value % 5; }\n"
      + "function halveSigned(value: i32): i32 { return value / 2; }\n"
      + "function discard(values: Array<i32>): usize { return 0; }\n"
      + "function main(): i32 {\n"
      + "  const size: usize = 20;\n"
      + "  const byte: u8 = 11;\n"
      + "  if (addSize(size) == 22 && doubleByte(byte) == 22 && halveSize(size) == 10 && remainderByte(byte) == 1 && halveSigned(42) == 21) return 0;\n"
      + "  return 1;\n"
      + "}\n",
  );
  const nativeIntegerEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", nativeIntegerInput],
    { encoding: "utf8" },
  );
  assert.equal(nativeIntegerEmission.status, 0, nativeIntegerEmission.stderr);
  assert.match(
    nativeIntegerEmission.stdout,
    /size_t _z_function_\d+_addSize\(size_t value\).*?z_stage1_checked_add_usize\(value, (?:2|UINT64_C\(2\))\)/s,
  );
  assert.match(
    nativeIntegerEmission.stdout,
    /uint8_t _z_function_\d+_doubleByte\(uint8_t value\).*?z_stage1_checked_multiply_u8\(value, 2\)/s,
  );
  assert.match(
    nativeIntegerEmission.stdout,
    /size_t _z_function_\d+_halveSize\(size_t value\).*?z_stage1_checked_divide_usize\(value, (?:2|UINT64_C\(2\))\)/s,
  );
  assert.match(
    nativeIntegerEmission.stdout,
    /uint8_t _z_function_\d+_remainderByte\(uint8_t value\).*?z_stage1_checked_remainder_u8\(value, 5\)/s,
  );
  assert.match(
    nativeIntegerEmission.stdout,
    /int32_t _z_function_\d+_halveSigned\(int32_t value\).*?z_stage1_checked_divide_i32\(value, 2\)/s,
  );
  assert.match(
    nativeIntegerEmission.stdout,
    /typedef struct Z___z_Array_i32 \{.*?void \*data;.*?size_t length;.*?size_t capacity;.*?static __attribute__\(\(unused\)\) void Z___z_Array_i32_deinit\(Z___z_Array_i32 \*self\).*?size_t _z_function_\d+_discard\(Z___z_Array_i32 values\).*?Z___z_Array_i32_deinit\(&values\);/s,
  );
  const nativeIntegerExecutable = resolve(directory, "native-integers");
  const nativeIntegerCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", nativeIntegerExecutable],
    { encoding: "utf8", input: nativeIntegerEmission.stdout },
  );
  assert.equal(nativeIntegerCompilation.status, 0, nativeIntegerCompilation.stderr);
  const nativeIntegerExecution = spawnSync(
    nativeIntegerExecutable,
    [],
    { encoding: "utf8" },
  );
  assert.equal(nativeIntegerExecution.status, 0, nativeIntegerExecution.stderr);

  const nativeStringInput = resolve(directory, "native-string.zs");
  writeFileSync(
    nativeStringInput,
    "import { TextBuffer } from \"std/text\";\n"
      + "function inspect(value: String): usize {\n"
      + "  const middle = value.copyBytes(1, 4);\n"
      + "  if (middle == \"ell\" && value.byteAt(0) == 104 && value.byteLength == 5 && !value.isEmpty) {\n"
      + "    return middle.byteLength;\n"
      + "  }\n"
      + "  return 0;\n"
      + "}\n"
      + "function borrowedLength(in value: String): usize { return value.byteLength; }\n"
      + "function initialize(out value: usize): void { value = 20; }\n"
      + "function increment(inout value: usize): void { value = value + 2; }\n"
      + "function build(): String {\n"
      + "  let output = TextBuffer();\n"
      + "  output.append(\"he\");\n"
      + "  output.appendBytes(\"llo!\", 0, 1);\n"
      + "  output.appendAscii(108);\n"
      + "  output.appendCodePoint(111);\n"
      + "  return output.finish();\n"
      + "}\n"
      + "function main(): i32 {\n"
      + "  let answer: usize;\n"
      + "  const built = build();\n"
      + "  initialize(out answer);\n"
      + "  increment(inout answer);\n"
      + "  if (inspect(\"hello\") == 3 && borrowedLength(\"ok\") == 2 && answer == 22 && built == \"hello\") return 0;\n"
      + "  return 1;\n"
      + "}\n",
  );
  const nativeStringEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", nativeStringInput],
    { encoding: "utf8" },
  );
  assert.equal(nativeStringEmission.status, 0, nativeStringEmission.stderr);
  assert.match(
    nativeStringEmission.stdout,
    /Z_String _z_function_\d+_inspect\(Z_String value\)|size_t _z_function_\d+_inspect\(Z_String value\)/,
  );
  assert.match(nativeStringEmission.stdout, /z_string_copy_bytes\(value, (?:1|UINT64_C\(1\)), (?:4|UINT64_C\(4\))\)/);
  assert.match(nativeStringEmission.stdout, /z_string_equal\(middle, Z_STRING_LITERAL\("ell"\)\)/);
  assert.match(nativeStringEmission.stdout, /z_string_byte_at\(value, (?:0|UINT64_C\(0\))\)/);
  assert.match(nativeStringEmission.stdout, /Z_String_deinit\(&middle\)/);
  assert.match(nativeStringEmission.stdout, /Z_String_deinit\(&value\)/);
  assert.match(
    nativeStringEmission.stdout,
    /size_t _z_function_\d+_borrowedLength\(Z_String const \*value\).*?\(\(\*value\)\)\.length/s,
  );
  assert.match(
    nativeStringEmission.stdout,
    /void _z_function_\d+_initialize\(size_t \*value\).*?\(\*value\) = (?:20|UINT64_C\(20\));/s,
  );
  assert.match(
    nativeStringEmission.stdout,
    /void _z_function_\d+_increment\(size_t \*value\).*?\(\*value\) = z_stage1_checked_add_usize\(\(\*value\), (?:2|UINT64_C\(2\))\);/s,
  );
  assert.match(
    nativeStringEmission.stdout,
    /_z_function_\d+_borrowedLength\(Z_STRING_LITERAL_ADDRESS\("ok"\)\)/,
  );
  assert.match(nativeStringEmission.stdout, /z_text_buffer_append\(&\(output\), Z_STRING_LITERAL\("he"\)\)/);
  assert.match(nativeStringEmission.stdout, /z_text_buffer_append_bytes\(&\(output\), Z_STRING_LITERAL\("llo!"\), (?:0|UINT64_C\(0\)), (?:1|UINT64_C\(1\))\)/);
  assert.match(nativeStringEmission.stdout, /z_text_buffer_append_ascii\(&\(output\), 108\)/);
  assert.match(nativeStringEmission.stdout, /z_text_buffer_append_code_point\(&\(output\), 111\)/);
  assert.doesNotMatch(
    nativeStringEmission.stdout,
    /Z_String_deinit\(&output\)/,
  );
  assert.match(nativeStringEmission.stdout, /Z_String_deinit\(&built\)/);
  const nativeStringExecutable = resolve(directory, "native-string");
  const nativeStringCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", nativeStringExecutable],
    { encoding: "utf8", input: nativeStringEmission.stdout },
  );
  assert.equal(nativeStringCompilation.status, 0, nativeStringCompilation.stderr);
  const nativeStringExecution = spawnSync(
    nativeStringExecutable,
    [],
    { encoding: "utf8" },
  );
  assert.equal(nativeStringExecution.status, 0, nativeStringExecution.stderr);

  const overflowInput = resolve(directory, "overflow.zs");
  writeFileSync(
    overflowInput,
    "function main(): i32 {\n"
      + "  const maximum: i32 = 2147483647;\n"
      + "  return maximum + 1;\n"
      + "}\n",
  );
  const overflowEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", overflowInput],
    { encoding: "utf8" },
  );
  assert.equal(overflowEmission.status, 0, overflowEmission.stderr);
  assert.match(overflowEmission.stdout, /z_stage1_checked_add_i32\(maximum, 1\)/);
  const overflowExecutable = resolve(directory, "overflow");
  const overflowCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", overflowExecutable],
    { encoding: "utf8", input: overflowEmission.stdout },
  );
  assert.equal(overflowCompilation.status, 0, overflowCompilation.stderr);
  const overflowExecution = spawnSync(overflowExecutable, [], { encoding: "utf8" });
  assert.notEqual(overflowExecution.status, 0);

  const structInput = resolve(projectRoot, "tests/fixtures/self-host-emit-struct.zs");
  const structEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", structInput],
    { encoding: "utf8" },
  );
  assert.equal(structEmission.status, 0, structEmission.stderr);
  assert.match(structEmission.stdout, /typedef struct Z_Point/);
  assert.match(structEmission.stdout, /Z_Point point = \(Z_Point\)\{\.x = 20, \.y = 22\};/);
  const structExecutable = resolve(directory, "struct");
  const structCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", structExecutable],
    { encoding: "utf8", input: structEmission.stdout },
  );
  assert.equal(structCompilation.status, 0, structCompilation.stderr);
  const structExecution = spawnSync(structExecutable, [], { encoding: "utf8" });
  assert.equal(structExecution.status, 42, structExecution.stderr);

  const enumInput = resolve(projectRoot, "tests/fixtures/self-host-emit-enum.zs");
  const enumEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", enumInput],
    { encoding: "utf8" },
  );
  assert.equal(enumEmission.status, 0, enumEmission.stderr);
  assert.match(enumEmission.stdout, /typedef enum Z_Mode/);
  assert.match(enumEmission.stdout, /Z_Mode_active/);
  assert.match(
    enumEmission.stdout,
    /Z_Snapshot snapshot = \(Z_Snapshot\)\{\.mode = Z_Mode_active, \.count = 2\};/,
  );
  const enumExecutable = resolve(directory, "enum");
  const enumCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", enumExecutable],
    { encoding: "utf8", input: enumEmission.stdout },
  );
  assert.equal(enumCompilation.status, 0, enumCompilation.stderr);
  const enumExecution = spawnSync(enumExecutable, [], { encoding: "utf8" });
  assert.equal(enumExecution.status, 42, enumExecution.stderr);

  const payloadEnumInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-payload-enum.zs",
  );
  const payloadEnumEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", payloadEnumInput],
    { encoding: "utf8" },
  );
  assert.equal(payloadEnumEmission.status, 0, payloadEnumEmission.stderr);
  assert.match(payloadEnumEmission.stdout, /typedef enum Z_ReadingTag/);
  assert.match(
    payloadEnumEmission.stdout,
    /typedef struct Z_Reading.*?int32_t count;.*?\} payload;/s,
  );
  assert.match(
    payloadEnumEmission.stdout,
    /return \(Z_Reading\)\{\.tag = Z_ReadingTag_count, \.payload = \{ \.count = value\}\};/,
  );
  assert.match(
    payloadEnumEmission.stdout,
    /return \(Z_Reading\)\{\.tag = Z_ReadingTag_idle\};/,
  );
  assert.match(
    payloadEnumEmission.stdout,
    /Z_Reading _z_stage1_match_\d+ = reading;\n  switch \(_z_stage1_match_\d+\.tag\).*?case Z_ReadingTag_count: \{\n      const int32_t __attribute__\(\(unused\)\) _z_stage1_match_payload_\d+_\d+ = _z_stage1_match_\d+\.payload\.count;\n      return _z_stage1_match_payload_\d+_\d+;/s,
  );
  const payloadEnumExecutable = resolve(directory, "payload-enum");
  const payloadEnumCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", payloadEnumExecutable],
    { encoding: "utf8", input: payloadEnumEmission.stdout },
  );
  assert.equal(payloadEnumCompilation.status, 0, payloadEnumCompilation.stderr);
  const payloadEnumExecution = spawnSync(payloadEnumExecutable, [], { encoding: "utf8" });
  assert.equal(payloadEnumExecution.status, 42, payloadEnumExecution.stderr);

  const optionInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-option.zs",
  );
  const optionEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", optionInput],
    { encoding: "utf8" },
  );
  assert.equal(optionEmission.status, 0, optionEmission.stderr);
  assert.match(optionEmission.stdout, /typedef enum Z___z_Option_i32Tag/);
  assert.match(
    optionEmission.stdout,
    /Z___z_Option_i32Tag_some,.*?Z___z_Option_i32Tag_none/s,
  );
  assert.match(
    optionEmission.stdout,
    /return \(Z___z_Option_i32\)\{\.tag = Z___z_Option_i32Tag_some, \.payload = \{ \.some = value\}\};/,
  );
  assert.match(
    optionEmission.stdout,
    /return \(Z___z_Option_i32\)\{\.tag = Z___z_Option_i32Tag_none\};/,
  );
  assert.match(
    optionEmission.stdout,
    /_z_function_\d+_inspect\(Z___z_Option_i32 option\).*?switch \(_z_stage1_match_\d+\.tag\)/s,
  );
  assert.match(
    optionEmission.stdout,
    /static __attribute__\(\(unused\)\) void Z___z_Option_Resource_deinit\(Z___z_Option_Resource \*self\) \{.*?case Z___z_Option_ResourceTag_some:.*?Z_Resource_deinit\(&self->payload\.some\);/s,
  );
  assert.match(
    optionEmission.stdout,
    /inspectResource\(Z___z_Option_Resource option\).*?Z_Resource __attribute__\(\(unused\)\) _z_stage1_match_payload_\d+_\d+ = _z_stage1_match_\d+\.payload\.some;.*?Z_Resource_deinit\(&_z_stage1_match_payload_\d+_\d+\);/s,
  );
  assert.match(
    optionEmission.stdout,
    /discardResource\(void\).*?__attribute__\(\(unused\)\) Z___z_Option_Resource held = _z_function_\d+_resource\(0\);.*?Z___z_Option_Resource_deinit\(&held\);/s,
  );
  assert.match(
    optionEmission.stdout,
    /Z___z_Option_i32 scalar = \(Z___z_Option_i32\)\{\.tag = Z___z_Option_i32Tag_some, \.payload = \{ \.some = 42\}\};/,
  );
  assert.match(
    optionEmission.stdout,
    /Z___z_Option_i32 noScalar = \(Z___z_Option_i32\)\{\.tag = Z___z_Option_i32Tag_none\};/,
  );
  assert.match(
    optionEmission.stdout,
    /present \? \(Z___z_Option_String\)\{\.tag = Z___z_Option_StringTag_some, \.payload = \{ \.some = Z_STRING_LITERAL\("z"\)\}\} : \(Z___z_Option_String\)\{\.tag = Z___z_Option_StringTag_none\}/,
  );
  assert.match(
    optionEmission.stdout,
    /Z___z_Option_Note storedNote = .*?_z_stage1_live_note = false, note/s,
  );
  assert.match(
    optionEmission.stdout,
    /Z___z_Option_User storedUser = .*?\.payload = \{ \.some = Z_User_retain\(user\)/s,
  );
  assert.match(
    optionEmission.stdout,
    /userId\(Z___z_Option_User const \*option\).*?const Z___z_Option_User \* const _z_stage1_match_\d+ = &\(\(\*option\)\);.*?_z_stage1_match_\d+->payload\.some.*?return _z_stage1_match_payload_/s,
  );
  assert.doesNotMatch(optionEmission.stdout, /Option\.(?:some|none)/);
  const optionExecutable = resolve(directory, "option");
  const optionCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", optionExecutable],
    { encoding: "utf8", input: optionEmission.stdout },
  );
  assert.equal(optionCompilation.status, 0, optionCompilation.stderr);
  const optionExecution = spawnSync(optionExecutable, [], { encoding: "utf8" });
  assert.equal(optionExecution.status, 42, optionExecution.stderr);

  const resultInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-result.zs",
  );
  const resultEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", resultInput],
    { encoding: "utf8" },
  );
  assert.equal(resultEmission.status, 0, resultEmission.stderr);
  assert.match(resultEmission.stdout, /typedef enum Z___z_Result_i32_ProblemTag/);
  assert.match(
    resultEmission.stdout,
    /return \(Z___z_Result_i32_Problem\)\{\.tag = Z___z_Result_i32_ProblemTag_failure, \.payload = \{ \.failure = \(Z_Problem\)\{\.code = 7\}\}\};/,
  );
  assert.match(
    resultEmission.stdout,
    /return \(Z___z_Result_i32_Problem\)\{\.tag = Z___z_Result_i32_ProblemTag_success, \.payload = \{ \.success = 42\}\};/,
  );
  assert.match(
    resultEmission.stdout,
    /Z___z_Result_i32_Problem result = _z_function_\d+_relay\(shouldFail\);.*?case Z___z_Result_i32_ProblemTag_success:.*?case Z___z_Result_i32_ProblemTag_failure:/s,
  );
  assert.match(
    resultEmission.stdout,
    /static __attribute__\(\(unused\)\) void Z___z_Result_Resource_Problem_deinit\(Z___z_Result_Resource_Problem \*self\) \{.*?case Z___z_Result_Resource_ProblemTag_success:.*?Z_Resource_deinit\(&self->payload\.success\);.*?case Z___z_Result_Resource_ProblemTag_failure:.*?Z_Problem_deinit\(&self->payload\.failure\);/s,
  );
  assert.match(
    resultEmission.stdout,
    /inspectResource\(bool shouldFail\).*?Z_Resource __attribute__\(\(unused\)\) _z_stage1_match_payload_\d+_\d+ = _z_stage1_match_\d+\.payload\.success;.*?Z_Resource_deinit\(&_z_stage1_match_payload_\d+_\d+\);.*?Z_Problem __attribute__\(\(unused\)\) _z_stage1_match_payload_\d+_\d+ = _z_stage1_match_\d+\.payload\.failure;.*?Z_Problem_deinit\(&_z_stage1_match_payload_\d+_\d+\);/s,
  );
  assert.match(
    resultEmission.stdout,
    /discardResult\(void\).*?__attribute__\(\(unused\)\) Z___z_Result_Resource_Problem result = _z_function_\d+_loadResource\(false\);.*?Z___z_Result_Resource_Problem_deinit\(&result\);/s,
  );
  assert.match(
    resultEmission.stdout,
    /_z_function_\d+_relay\(bool shouldFail\).*?_z_stage1_return_\d+ = _z_function_\d+_load\(shouldFail\);\n  Z_Resource_deinit\(&audit\);\n  return _z_stage1_return_\d+;/s,
  );
  assert.match(
    resultEmission.stdout,
    /adjusted\(bool shouldFail\).*?_z_stage1_try_\d+ = _z_function_\d+_load\(shouldFail\);.*?if \(_z_stage1_try_\d+\.tag == Z___z_Result_i32_ProblemTag_failure\).*?Z_Resource_deinit\(&audit\);\n    return _z_stage1_failure_\d+;.*?value = _z_stage1_try_\d+\.payload\.success;/s,
  );
  assert.match(
    resultEmission.stdout,
    /typedef struct Z___z_Result_void_Problem \{.*?union \{\n    Z_Problem failure;\n  \} payload;/s,
  );
  assert.match(
    resultEmission.stdout,
    /validate\(bool shouldFail\).*?return \(Z___z_Result_void_Problem\)\{\.tag = Z___z_Result_void_ProblemTag_failure, \.payload = \{ \.failure = .*?return \(Z___z_Result_void_Problem\)\{\.tag = Z___z_Result_void_ProblemTag_success\};/s,
  );
  assert.match(
    resultEmission.stdout,
    /relayVoid\(bool shouldFail\).*?_z_stage1_try_\d+ = _z_function_\d+_validate\(shouldFail\);.*?if \(_z_stage1_try_\d+\.tag == Z___z_Result_void_ProblemTag_failure\).*?Z_Resource_deinit\(&audit\);\n    return _z_stage1_failure_\d+;.*?Z___z_Result_void_Problem _z_stage1_return_\d+ = .*?Z_Resource_deinit\(&audit\);/s,
  );
  const resultExecutable = resolve(directory, "result");
  const resultCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", resultExecutable],
    { encoding: "utf8", input: resultEmission.stdout },
  );
  assert.equal(resultCompilation.status, 0, resultCompilation.stderr);
  const resultExecution = spawnSync(resultExecutable, [], { encoding: "utf8" });
  assert.equal(resultExecution.status, 42, resultExecution.stderr);

  const ownedEnumInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-owned-enum.zs",
  );
  const ownedEnumEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", ownedEnumInput],
    { encoding: "utf8" },
  );
  assert.equal(ownedEnumEmission.status, 0, ownedEnumEmission.stderr);
  assert.match(
    ownedEnumEmission.stdout,
    /typedef struct Z_Resource \{[\s\S]*typedef enum Z_ResourceStateTag[\s\S]*typedef struct Z_Container \{/,
  );
  assert.match(
    ownedEnumEmission.stdout,
    /static __attribute__\(\(unused\)\) void Z_ResourceState_deinit\(Z_ResourceState \*self\) \{[\s\S]*case Z_ResourceStateTag_ready:[\s\S]*Z_Resource_deinit\(&self->payload\.ready\);/,
  );
  assert.match(
    ownedEnumEmission.stdout,
    /static __attribute__\(\(unused\)\) void Z_Container_deinit\(Z_Container \*self\) \{[\s\S]*Z_ResourceState_deinit\(&self->state\);/,
  );
  assert.match(
    ownedEnumEmission.stdout,
    /_z_function_\d+_inspect\(Z_ResourceState state\).*?Z_ResourceState _z_stage1_match_\d+ = state;\n  switch \(_z_stage1_match_\d+\.tag\).*?case Z_ResourceStateTag_ready: \{\n      Z_Resource __attribute__\(\(unused\)\) _z_stage1_match_payload_\d+_\d+ = _z_stage1_match_\d+\.payload\.ready;.*?_z_stage1_return_\d+ = _z_stage1_match_payload_\d+_\d+\.id;\n      Z_Resource_deinit\(&_z_stage1_match_payload_\d+_\d+\);\n      if \(_z_stage1_live_state\) Z_ResourceState_deinit\(&state\);\n      return/s,
  );
  const inspectDefinition = ownedEnumEmission.stdout.match(
    /int32_t _z_function_\d+_inspect\(Z_ResourceState state\) \{[^]*?\n\}/,
  )?.[0] ?? "";
  assert.doesNotMatch(
    inspectDefinition,
    /^\s*Z_ResourceState_deinit\(&state\)/m,
  );
  assert.match(
    inspectDefinition,
    /bool _z_stage1_live_state = true;\n  _z_stage1_live_state = false;\n  Z_ResourceState _z_stage1_match_\d+ = state;/,
  );
  assert.match(
    ownedEnumEmission.stdout,
    /inspectValue\(Z_ResourceState state\).*?Z_ResourceState _z_stage1_match_\d+ = state;.*?case Z_ResourceStateTag_ready: \{\n      Z_Resource __attribute__\(\(unused\)\) _z_stage1_match_payload_\d+_\d+ = _z_stage1_match_\d+\.payload\.ready;\n      int32_t _z_stage1_return_\d+ = _z_stage1_match_payload_\d+_\d+\.id;\n      Z_Resource_deinit\(&_z_stage1_match_payload_\d+_\d+\);\n      if \(_z_stage1_live_state\) Z_ResourceState_deinit\(&state\);\n      return/s,
  );
  assert.match(
    ownedEnumEmission.stdout,
    /inspectLocal\(Z_ResourceState state\) \{\n  \(void\)state;\n  bool _z_stage1_live_state = true;\n  __attribute__\(\(unused\)\) int32_t value;\n  _z_stage1_live_state = false;\n  Z_ResourceState _z_stage1_match_\d+ = state;\n  switch \(_z_stage1_match_\d+\.tag\).*?value = _z_stage1_match_payload_\d+_\d+\.id;\n      Z_Resource_deinit\(&_z_stage1_match_payload_\d+_\d+\);.*?int32_t _z_stage1_return_\d+ = value;\n  if \(_z_stage1_live_state\) Z_ResourceState_deinit\(&state\);\n  return _z_stage1_return_\d+;/s,
  );
  assert.match(
    ownedEnumEmission.stdout,
    /selectResource\(Z_ResourceState state\).*?Z_ResourceState _z_stage1_match_\d+ = state;.*?case Z_ResourceStateTag_ready: \{\n      Z_Resource __attribute__\(\(unused\)\) _z_stage1_match_payload_\d+_\d+ = _z_stage1_match_\d+\.payload\.ready;\n      bool _z_stage1_live__z_stage1_match_payload_\d+_\d+ = true;\n      Z_Resource _z_stage1_return_\d+ = \(_z_stage1_live__z_stage1_match_payload_\d+_\d+ = false, _z_stage1_match_payload_\d+_\d+\);\n      if \(_z_stage1_live__z_stage1_match_payload_\d+_\d+\) Z_Resource_deinit\(&_z_stage1_match_payload_\d+_\d+\);\n      if \(_z_stage1_live_state\) Z_ResourceState_deinit\(&state\);\n      return _z_stage1_return_\d+;/s,
  );
  const ownedLocalDefinition = ownedEnumEmission.stdout.match(
    /int32_t _z_function_\d+_inspectOwnedLocal\(void\) \{[^]*?\n\}/,
  )?.[0] ?? "";
  assert.match(
    ownedLocalDefinition,
    /Z_Resource selected;[\s\S]*selected = \(_z_stage1_live__z_stage1_match_payload_\d+_\d+ = false, _z_stage1_match_payload_\d+_\d+\);[\s\S]*Z_Resource_deinit\(&selected\);/,
  );
  assert.doesNotMatch(
    ownedLocalDefinition,
    /^\s*Z_Resource_deinit\(&_z_stage1_match_payload_\d+_\d+\)/m,
  );
  assert.match(
    ownedEnumEmission.stdout,
    /inspectCall\(void\) \{\n  Z_ResourceState _z_stage1_match_\d+ = _z_function_\d+_makeState\(42\);\n  switch \(_z_stage1_match_\d+\.tag\)/,
  );
  assert.match(
    ownedEnumEmission.stdout,
    /inspectReturnBlock\(Z_ResourceState state\).*?Z_Resource audit = .*?_z_stage1_return_\d+ = audit\.id;\n        Z_Resource_deinit\(&audit\);\n        Z_Resource_deinit\(&_z_stage1_match_payload_\d+_\d+\);\n        if \(_z_stage1_live_state\) Z_ResourceState_deinit\(&state\);\n        return/s,
  );
  assert.match(
    ownedEnumEmission.stdout,
    /inspectLocalBlock\(Z_ResourceState state\) \{\n  \(void\)state;\n  bool _z_stage1_live_state = true;\n  __attribute__\(\(unused\)\) int32_t value;.*?value = audit\.id;\n        Z_Resource_deinit\(&audit\);.*?Z_Resource_deinit\(&_z_stage1_match_payload_\d+_\d+\);.*?int32_t _z_stage1_return_\d+ = value;\n  if \(_z_stage1_live_state\) Z_ResourceState_deinit\(&state\);\n  return _z_stage1_return_\d+;/s,
  );
  assert.match(
    ownedEnumEmission.stdout,
    /inspectIf\(Z_ResourceState state, bool inspectNow\) \{\n  \(void\)state;\n  \(void\)inspectNow;\n  bool _z_stage1_live_state = true;.*?_z_stage1_live_state = false;\n    Z_ResourceState _z_stage1_match_\d+ = state;\n    switch \(_z_stage1_match_\d+\.tag\).*?Z_Resource_deinit\(&_z_stage1_match_payload_\d+_\d+\);\n        if \(_z_stage1_live_state\) Z_ResourceState_deinit\(&state\);/s,
  );
  assert.match(
    ownedEnumEmission.stdout,
    /observe\(void\).*?Z_Container_deinit\(&container\);\n  Z_ResourceState_deinit\(&state\);\n  return/s,
  );
  const ownedEnumExecutable = resolve(directory, "owned-enum");
  const ownedEnumCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", ownedEnumExecutable],
    { encoding: "utf8", input: ownedEnumEmission.stdout },
  );
  assert.equal(ownedEnumCompilation.status, 0, ownedEnumCompilation.stderr);
  const ownedEnumExecution = spawnSync(ownedEnumExecutable, [], { encoding: "utf8" });
  assert.equal(ownedEnumExecution.status, 42, ownedEnumExecution.stderr);

  const cleanupInput = resolve(projectRoot, "tests/fixtures/self-host-emit-cleanup.zs");
  const cleanupEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", cleanupInput],
    { encoding: "utf8" },
  );
  assert.equal(cleanupEmission.status, 0, cleanupEmission.stderr);
  assert.match(
    cleanupEmission.stdout,
    /_z_stage1_return_\d+ = resource\.id;\n  Z_Resource_deinit\(&resource\);\n  return _z_stage1_return_\d+;/,
  );
  const cleanupExecutable = resolve(directory, "cleanup");
  const cleanupCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", cleanupExecutable],
    { encoding: "utf8", input: cleanupEmission.stdout },
  );
  assert.equal(cleanupCompilation.status, 0, cleanupCompilation.stderr);
  const cleanupExecution = spawnSync(cleanupExecutable, [], { encoding: "utf8" });
  assert.equal(cleanupExecution.status, 42, cleanupExecution.stderr);

  const moveInput = resolve(projectRoot, "tests/fixtures/self-host-emit-move.zs");
  const moveEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", moveInput],
    { encoding: "utf8" },
  );
  assert.equal(moveEmission.status, 0, moveEmission.stderr);
  assert.match(moveEmission.stdout, /int32_t _z_function_\d+_relay\(Z_Resource resource\) \{\n  \(void\)resource;\n  return _z_function_\d+_inspect\(resource\);\n\}/);
  const moveExecutable = resolve(directory, "move");
  const moveCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", moveExecutable],
    { encoding: "utf8", input: moveEmission.stdout },
  );
  assert.equal(moveCompilation.status, 0, moveCompilation.stderr);
  const moveExecution = spawnSync(moveExecutable, [], { encoding: "utf8" });
  assert.equal(moveExecution.status, 42, moveExecution.stderr);

  const localCleanupInput = resolve(projectRoot, "tests/fixtures/self-host-emit-local-cleanup.zs");
  const localCleanupEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", localCleanupInput],
    { encoding: "utf8" },
  );
  assert.equal(localCleanupEmission.status, 0, localCleanupEmission.stderr);
  assert.match(
    localCleanupEmission.stdout,
    /observeLocal\(void\).*?_z_stage1_return_\d+ = .*?;\n  Z_Resource_deinit\(&resource\);\n  return/s,
  );
  assert.match(
    localCleanupEmission.stdout,
    /moveLocal\(void\) \{\n  __attribute__\(\(unused\)\) Z_Resource resource = .*?;\n  return _z_function_\d+_inspect\(resource\);\n\}/s,
  );
  const localCleanupExecutable = resolve(directory, "local-cleanup");
  const localCleanupCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", localCleanupExecutable],
    { encoding: "utf8", input: localCleanupEmission.stdout },
  );
  assert.equal(localCleanupCompilation.status, 0, localCleanupCompilation.stderr);
  const localCleanupExecution = spawnSync(localCleanupExecutable, [], { encoding: "utf8" });
  assert.equal(localCleanupExecution.status, 42, localCleanupExecution.stderr);

  const cleanupFlowInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-cleanup-flow.zs",
  );
  const cleanupFlowEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", cleanupFlowInput],
    { encoding: "utf8" },
  );
  assert.equal(cleanupFlowEmission.status, 0, cleanupFlowEmission.stderr);
  assert.match(
    cleanupFlowEmission.stdout,
    /inspectBranch\(Z_Resource resource, bool chooseFirst\).*?if \(chooseFirst\).*?Z_Resource_deinit\(&resource\);.*?Z_Resource_deinit\(&resource\);/s,
  );
  assert.match(
    cleanupFlowEmission.stdout,
    /localBranch\(bool chooseFirst\).*?if \(chooseFirst\).*?Z_Resource_deinit\(&resource\);.*?Z_Resource_deinit\(&resource\);/s,
  );
  assert.match(
    cleanupFlowEmission.stdout,
    /branchLocal\(bool chooseFirst\).*?observed = branch\.id;\n    Z_Resource_deinit\(&branch\);.*?observed = alternate\.id;\n    Z_Resource_deinit\(&alternate\);/s,
  );
  assert.match(
    cleanupFlowEmission.stdout,
    /earlyBranch\(bool chooseFirst\).*?_z_stage1_return_\d+ = branch\.id;\n    Z_Resource_deinit\(&branch\);\n    return/s,
  );
  assert.match(
    cleanupFlowEmission.stdout,
    /loopLocal\(int32_t limit\).*?Z_Resource_deinit\(&resource\);\n      continue;.*?Z_Resource_deinit\(&resource\);\n      goto (_z_stage1_loop_exit_\d+);.*?Z_Resource_deinit\(&resource\);\n  \}\n  \1: __attribute__\(\(unused\)\);/s,
  );
  assert.match(
    cleanupFlowEmission.stdout,
    /replaceOwner\(int32_t next, bool replace\).*?_z_stage1_assignment_(\d+) = \(Z_Resource\)\{\.id = z_stage1_checked_add_i32\(resource\.id, next\)\};\n    Z_Resource \*_z_stage1_assignment_slot_\1 = &\(resource\);\n    Z_Resource_deinit\(_z_stage1_assignment_slot_\1\);\n    \*_z_stage1_assignment_slot_\1 = _z_stage1_assignment_\1;.*?Z_Resource_deinit\(&resource\);/s,
  );
  assert.match(
    cleanupFlowEmission.stdout,
    /static __attribute__\(\(unused\)\) void Z_Envelope_deinit\(Z_Envelope \*self\) \{\n  \(void\)self;\n  Z_Resource_deinit\(&self->resource\);\n\}/,
  );
  assert.match(
    cleanupFlowEmission.stdout,
    /static __attribute__\(\(unused\)\) void Z_AuditedEnvelope_deinit\(Z_AuditedEnvelope \*self\) \{\n  \(void\)self;\n  __attribute__\(\(unused\)\) Z_Resource audit = \(Z_Resource\)\{\.id = self->resource\.id\};\n  _z_function_\d+_record\(audit\.id\);\n  Z_Resource_deinit\(&audit\);\n  Z_Resource_deinit\(&self->resource\);\n\}/,
  );
  assert.match(
    cleanupFlowEmission.stdout,
    /nestedCleanup\(void\).*?_z_stage1_return_\d+ = envelope\.resource\.id;\n  Z_Envelope_deinit\(&envelope\);\n  return/s,
  );
  assert.match(
    cleanupFlowEmission.stdout,
    /customCleanup\(void\).*?_z_stage1_return_\d+ = envelope\.resource\.id;\n  Z_AuditedEnvelope_deinit\(&envelope\);\n  return/s,
  );
  assert.match(
    cleanupFlowEmission.stdout,
    /conditionalParameter\(Z_Resource resource, bool transfer\).*?bool _z_stage1_live_resource = true;.*?\(_z_stage1_live_resource = false, resource\).*?if \(_z_stage1_live_resource\) Z_Resource_deinit\(&resource\);.*?if \(_z_stage1_live_resource\) Z_Resource_deinit\(&resource\);/s,
  );
  assert.match(
    cleanupFlowEmission.stdout,
    /conditionalLocal\(bool transfer\).*?Z_Resource resource = .*?;\n  bool _z_stage1_live_resource = true;.*?\(_z_stage1_live_resource = false, resource\).*?if \(_z_stage1_live_resource\) Z_Resource_deinit\(&resource\);/s,
  );
  assert.match(
    cleanupFlowEmission.stdout,
    /matchCleanup\(Z_Resource resource, Z_Decision decision\).*?case Z_Decision_keep: \{.*?Z_Resource_deinit\(&resource\);.*?case Z_Decision_use: \{.*?Z_Resource_deinit\(&resource\);/s,
  );
  const cleanupFlowExecutable = resolve(directory, "cleanup-flow");
  const cleanupFlowCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", cleanupFlowExecutable],
    { encoding: "utf8", input: cleanupFlowEmission.stdout },
  );
  assert.equal(cleanupFlowCompilation.status, 0, cleanupFlowCompilation.stderr);
  const cleanupFlowExecution = spawnSync(cleanupFlowExecutable, [], { encoding: "utf8" });
  assert.equal(cleanupFlowExecution.status, 42, cleanupFlowExecution.stderr);

  const loopTransferInput = resolve(directory, "loop-transfer.zs");
  writeFileSync(
    loopTransferInput,
    [
      "struct Resource {",
      "  id: i32;",
      "  deinit {}",
      "}",
      "function consume(resource: Resource): i32 { return resource.id; }",
      "function inspect(resource: Resource, limit: i32): i32 {",
      "  let index: i32 = 0;",
      "  while (index < limit) {",
      "    if (index == 0) return consume(move resource);",
      "    index = index + 1;",
      "  }",
      "  return resource.id;",
      "}",
      "function main(): i32 { return inspect(Resource({ id: 42 }), 0); }",
      "",
    ].join("\n"),
  );
  const loopTransferEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", loopTransferInput],
    { encoding: "utf8" },
  );
  assert.equal(loopTransferEmission.status, 0, loopTransferEmission.stderr);
  assert.match(
    loopTransferEmission.stdout,
    /_z_function_\d+_inspect\(Z_Resource resource, int32_t limit\).*?bool _z_stage1_live_resource = true;.*?\(_z_stage1_live_resource = false, resource\).*?if \(_z_stage1_live_resource\) Z_Resource_deinit\(&resource\);/s,
  );
  const loopTransferExecutable = resolve(directory, "loop-transfer");
  const loopTransferCompilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", loopTransferExecutable],
    { encoding: "utf8", input: loopTransferEmission.stdout },
  );
  assert.equal(loopTransferCompilation.status, 0, loopTransferCompilation.stderr);
  const loopTransferExecution = spawnSync(
    loopTransferExecutable,
    [],
    { encoding: "utf8" },
  );
  assert.equal(loopTransferExecution.status, 42, loopTransferExecution.stderr);

  const invalidInput = resolve(directory, "invalid.zs");
  writeFileSync(invalidInput, "function main(): i32 { return missing; }\n");
  const invalidEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", invalidInput],
    { encoding: "utf8" },
  );
  assert.equal(invalidEmission.status, 1);
  assert.match(invalidEmission.stderr, /invalid\.zs:1:\d+: unknown name missing/);
}, 45_000);

test("emits consuming receivers with guarded cleanup and sole-field transfer", () => {
  const directory = mkdtempSync("/tmp/z-self-host-move-this-");
  const input = resolve(directory, "main.zs");
  writeFileSync(input, `
    struct Wrapper {
      value: String;

      function measure(move this): i32 {
        return i32(this.value.byteLength);
      }

      function take(move this): String {
        return this.value;
      }
    }

    function main(): i32 {
      const measuredSource = Wrapper({ value: "abc" });
      const measured = measuredSource.measure();
      const takenSource = Wrapper({ value: "ready" });
      const taken = takenSource.take();
      return measured + i32(taken.byteLength) - 8;
    }
  `);

  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(
    emission.stdout,
    /Z_Wrapper_measure\(Z_Wrapper self\).*?bool _z_stage1_live_this = true;.*?if \(_z_stage1_live_this\) Z_Wrapper_deinit\(&self\);/s,
  );
  assert.match(
    emission.stdout,
    /Z_Wrapper_take\(Z_Wrapper self\).*?\(_z_stage1_live_this = false, self\.value\).*?if \(_z_stage1_live_this\) Z_Wrapper_deinit\(&self\);/s,
  );
  assert.match(
    emission.stdout,
    /const int32_t measured = Z_Wrapper_measure\(measuredSource\);/,
  );
  assert.match(
    emission.stdout,
    /Z_String taken = Z_Wrapper_take\(takenSource\);/,
  );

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
}, 90_000);

test("emits cleanup-free module constants through the native frontend", () => {
  const directory = mkdtempSync("/tmp/z-self-host-constants-");
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-module-constants/main.zs",
  );
  try {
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
      /static __attribute__\(\(unused\)\) const int32_t __z_module_\d+_BASE = 40;/,
    );
    assert.match(
      emission.stdout,
      /static __attribute__\(\(unused\)\) const Z_String __z_module_\d+_LABEL = \{ \.data = "native constants"/,
    );
    assert.match(
      emission.stdout,
      /static __attribute__\(\(unused\)\) const char \* const __z_module_\d+_NATIVE_LABEL = "native-constants";/,
    );
    assert.match(
      emission.stdout,
      /static __attribute__\(\(unused\)\) const double __z_module_\d+_INTERNAL_RATIO = 1\.5;/,
    );

    const executable = resolve(directory, "module-constants");
    const compilation = spawnSync(
      "clang",
      ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
      { encoding: "utf8", input: emission.stdout },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8" });
    assert.equal(execution.status, 42, execution.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 30_000);

test("embeds static bytes through the fixed-point native frontend", () => {
  const directory = mkdtempSync("/tmp/z-self-host-embed-");
  const input = resolve(
    projectRoot,
    "examples/language/modules/embedded-assets.zs",
  );
  try {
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
    assert.match(emission.stdout, /typedef struct Z_StaticBytes/);
    assert.match(
      emission.stdout,
      /static const uint8_t z_stage1_embedded_bytes_\d+_\d+\[\d+\] = \{ 90, 32, 101, 109, 98, 101, 100, 115/,
    );
    assert.match(
      emission.stdout,
      /static __attribute__\(\(unused\)\) const Z_StaticBytes __z_module_\d+_MESSAGE = \{ \.data = z_stage1_embedded_bytes_\d+_\d+, \.length = \d+ \};/,
    );

    const executable = resolve(directory, "embedded-assets");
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
}, 60_000);

test("emits type-only static byte catalogs through the fixed-point frontend", () => {
  const directory = mkdtempSync("/tmp/z-self-host-static-bytes-type-only-");
  const input = resolve(
    projectRoot,
    "tests/fixtures/static-bytes-type-only.zs",
  );
  try {
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8" },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(emission.stdout, /typedef struct Z_StaticBytes/);
    assert.match(emission.stdout, /Z_StaticBytes bytes;/);
    assert.equal(/z_stage1_embedded_bytes_/.test(emission.stdout), false);

    const executable = resolve(directory, "static-bytes-type-only");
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
}, 30_000);

test("preserves imported StaticBytes fields through native module lowering", () => {
  const directory = mkdtempSync("/tmp/z-self-host-static-bytes-module-");
  const assetModule = resolve(directory, "asset.zs");
  const input = resolve(directory, "main.zs");
  try {
    writeFileSync(resolve(directory, "payload.txt"), "Z");
    writeFileSync(assetModule, [
      'import embed from "std/embed";',
      "export struct Asset {",
      "  bytes: embed.StaticBytes;",
      "}",
      "",
    ].join("\n"));
    writeFileSync(input, [
      'import embed from "std/embed";',
      'import { Asset } from "./asset.zs";',
      'const PAYLOAD: embed.StaticBytes = embed.bytes("./payload.txt");',
      "function main(): i32 {",
      "  const asset = Asset({ bytes: PAYLOAD });",
      "  return asset.bytes.length == 1 ? 0 : 1;",
      "}",
      "",
    ].join("\n"));

    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8" },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(emission.stdout, /Z_StaticBytes bytes;/);

    const executable = resolve(directory, "static-bytes-module");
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
}, 30_000);

test("keeps ordinary native Z functions out of the host link namespace", () => {
  const directory = mkdtempSync("/tmp/z-self-host-private-linkage-");
  const input = resolve(directory, "main.zs");
  try {
    writeFileSync(input, [
      "function advance(): i32 {",
      "  return 42;",
      "}",
      "function main(): i32 {",
      "  return advance() - 42;",
      "}",
      "",
    ].join("\n"));
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8" },
    );
    assert.equal(emission.status, 0, emission.stderr);
    assert.match(
      emission.stdout,
      /static __attribute__\(\(unused\)\) int32_t _z_function_\d+_advance\(void\)/,
    );

    const generated = resolve(directory, "generated.c");
    const host = resolve(directory, "host.c");
    const executable = resolve(directory, "private-linkage");
    writeFileSync(generated, emission.stdout);
    writeFileSync(host, "int advance(void) { return 7; }\n");
    const compilation = spawnSync(
      "clang",
      [generated, host, "-std=c11", "-Wall", "-Wextra", "-Werror", "-o", executable],
      { encoding: "utf8" },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8" });
    assert.equal(execution.status, 0, execution.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 30_000);

hostToolchainTest("borrows embedded bytes into NSData through the fixed-point frontend", () => {
  if (process.platform !== "darwin") return;
  const directory = mkdtempSync("/tmp/z-self-host-embedded-data-");
  const input = resolve(
    projectRoot,
    "examples/interop/objc/embedded-data.zs",
  );
  try {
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
      /static inline __attribute__\(\(unused\)\) NSData \*z_stage1_nsdata_borrow_static_bytes\(Z_StaticBytes bytes\)/,
    );
    assert.match(
      emission.stdout,
      /initWithBytesNoCopy:source length:\(NSUInteger\)bytes\.length freeWhenDone:NO/,
    );
    assert.match(
      emission.stdout,
      /z_stage1_nsdata_borrow_static_bytes\(__z_module_\d+_PAYLOAD\)/,
    );

    const executable = resolve(directory, "embedded-data");
    const compilation = spawnSync(
      "clang",
      [
        "-x", "objective-c",
        "-fobjc-arc",
        "-framework", "Foundation",
        "-Wall", "-Wextra", "-Werror",
        "-",
        "-o", executable,
      ],
      { encoding: "utf8", input: emission.stdout },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8" });
    assert.equal(execution.status, 0, execution.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 60_000);

hostToolchainTest("copies byte slices into NSData through the fixed-point frontend", () => {
  if (process.platform !== "darwin") return;
  const directory = mkdtempSync("/tmp/z-self-host-data-copy-");
  const input = resolve(
    projectRoot,
    "examples/interop/objc/data-copy.zs",
  );
  try {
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
      /static inline __attribute__\(\(unused\)\) NSData \*z_stage1_nsdata_copy_bytes\(Z___z_Slice_u8 bytes\)/,
    );
    assert.match(
      emission.stdout,
      /\[\[NSData alloc\] initWithBytes:source length:\(NSUInteger\)bytes\.length\]/,
    );
    assert.match(
      emission.stdout,
      /z_stage1_nsdata_copy_bytes\(bytes\)/,
    );

    const executable = resolve(directory, "data-copy");
    const compilation = spawnSync(
      "clang",
      [
        "-x", "objective-c",
        "-fobjc-arc",
        "-framework", "Foundation",
        "-Wall", "-Wextra", "-Werror",
        "-",
        "-o", executable,
      ],
      { encoding: "utf8", input: emission.stdout },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8" });
    assert.equal(execution.status, 0, execution.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 60_000);

hostToolchainTest("lowers lexical Objective-C pools without closure allocation natively", () => {
  if (process.platform !== "darwin") return;
  const directory = mkdtempSync("/tmp/z-self-host-objc-pool-");
  const input = resolve(
    projectRoot,
    "examples/interop/objc/autorelease-pool.zs",
  );
  try {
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
      /z_stage1_objc_pool__z_function_\d+_pooledValue_\d+\(const bool \*shouldFail\) \{\n  @autoreleasepool \{/,
    );
    assert.match(
      emission.stdout,
      /return z_stage1_objc_pool__z_function_\d+_pooledValue_\d+\(&\(shouldFail\)\);/,
    );
    assert.doesNotMatch(emission.stdout, /malloc\(sizeof\([^\n]*objc_pool/);
    assert.doesNotMatch(emission.stdout, /_Block_copy|Z_ObjCClosureBox/);

    const executable = resolve(directory, "objc-pool");
    const compilation = spawnSync(
      "clang",
      [
        "-x",
        "objective-c",
        "-std=c11",
        "-Wall",
        "-Wextra",
        "-Werror",
        "-",
        "-framework",
        "Foundation",
        "-o",
        executable,
      ],
      { encoding: "utf8", input: emission.stdout },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8" });
    assert.equal(execution.status, 0, execution.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 60_000);

test("emits module-owned Once class lifetimes through the native frontend", () => {
  const directory = mkdtempSync("/tmp/z-self-host-once-");
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-once/main.zs",
  );
  try {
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
    assert.match(emission.stdout, /Once/);
    assert.match(emission.stdout, /OnceLifetime/);
    assert.match(
      emission.stdout,
      /cell->state = 2;/,
      "dropping the lifetime must permanently close the Once cell",
    );
    assert.match(emission.stdout, /Z_Once_Application_state/);
    assert.match(emission.stdout, /Z_OnceState_initialized/);
    assert.match(emission.stdout, /Z_Application_release/);
    assert.match(emission.stdout, /free\(self\);/);

    const executable = resolve(directory, "once");
    const compilation = spawnSync(
      "clang",
      [
        "-x",
        "c",
        "-std=c11",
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
    assert.equal(execution.stdout, "released 42\n");
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 30_000);

test("emits, joins, and cleans up a native worker task", () => {
  const directory = mkdtempSync("/tmp/z-self-host-thread-task-");
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-thread-task.zs",
  );
  try {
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
    assert.match(emission.stdout, /typedef struct Z_Task_i32Storage/);
    assert.match(emission.stdout, /pthread_create/);
    assert.match(emission.stdout, /pthread_join/);
    assert.match(emission.stdout, /Z_Task_i32_await/);
    assert.match(emission.stdout, /Z_Task_i32_deinit\(&worker\)/);
    assert.match(emission.stdout, /thread_spawn_main_\d+_Context/);
    assert.match(emission.stdout, /worker_context->adjustment = adjustment;/);
    assert.match(emission.stdout, /free\(worker_context\);/);

    const executable = resolve(directory, "thread-task");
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

    const ownedInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-owned-capture.zs",
    );
    const ownedEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", ownedInput],
      { encoding: "utf8" },
    );
    assert.equal(ownedEmission.status, 0, ownedEmission.stderr);
    assert.match(
      ownedEmission.stdout,
      /Z_String_deinit\(&worker_context->message\);/,
    );
    assert.match(
      ownedEmission.stdout,
      /Z_String_deinit\(&worker_context->blockMessage\);/,
    );
    assert.match(
      ownedEmission.stdout,
      /Z_String_deinit\(&worker_context->input\);/,
    );
    assert.doesNotMatch(ownedEmission.stdout, /Z_String_deinit\(&input\);/);
    assert.match(
      ownedEmission.stdout,
      /_z_stage1_live_message = false/,
    );
    assert.match(
      ownedEmission.stdout,
      /if \(_z_stage1_live_message\) Z_String_deinit\(&message\);/,
    );

    const ownedExecutable = resolve(directory, "thread-owned-capture");
    const ownedCompilation = spawnSync(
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
        ownedExecutable,
      ],
      { encoding: "utf8", input: ownedEmission.stdout },
    );
    assert.equal(ownedCompilation.status, 0, ownedCompilation.stderr);
    const ownedExecution = spawnSync(ownedExecutable, [], {
      encoding: "utf8",
    });
    assert.equal(ownedExecution.status, 0, ownedExecution.stderr);

    const consumingInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-owned-capture-consume.zs",
    );
    const consumingEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", consumingInput],
      { encoding: "utf8" },
    );
    assert.equal(consumingEmission.status, 0, consumingEmission.stderr);
    assert.match(
      consumingEmission.stdout,
      /\(\*_z_stage1_capture_live_0\) = false/,
    );
    const consumingExecutable = resolve(directory, "thread-capture-consume");
    const consumingCompilation = spawnSync(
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
        consumingExecutable,
      ],
      { encoding: "utf8", input: consumingEmission.stdout },
    );
    assert.equal(
      consumingCompilation.status,
      0,
      consumingCompilation.stderr,
    );
    const consumingExecution = spawnSync(consumingExecutable, [], {
      encoding: "utf8",
    });
    assert.equal(consumingExecution.status, 0, consumingExecution.stderr);

    const sharedInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-shared-capture.zs",
    );
    const sharedParity = spawnSync(
      process.execPath,
      [cli, "check", sharedInput],
      { encoding: "utf8" },
    );
    assert.equal(sharedParity.status, 0, sharedParity.stderr);
    const sharedEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", sharedInput],
      { encoding: "utf8" },
    );
    assert.equal(sharedEmission.status, 0, sharedEmission.stderr);
    assert.match(
      sharedEmission.stdout,
      /Z_Snapshot_retain\(worker_context->snapshot\);/,
    );
    assert.match(
      sharedEmission.stdout,
      /Z_Snapshot_release\(worker_context->snapshot\);/,
    );
    assert.match(
      sharedEmission.stdout,
      /Z_Snapshot_release\(snapshot\);/,
    );

    const sharedExecutable = resolve(directory, "thread-shared-capture");
    const sharedCompilation = spawnSync(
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
        sharedExecutable,
      ],
      { encoding: "utf8", input: sharedEmission.stdout },
    );
    assert.equal(sharedCompilation.status, 0, sharedCompilation.stderr);
    const sharedExecution = spawnSync(sharedExecutable, [], {
      encoding: "utf8",
    });
    assert.equal(sharedExecution.status, 0, sharedExecution.stderr);

    const sharedModuleInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-thread-shared-module/main.zs",
    );
    const sharedModuleEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", sharedModuleInput],
      { encoding: "utf8" },
    );
    assert.equal(
      sharedModuleEmission.status,
      0,
      sharedModuleEmission.stderr,
    );
    assert.match(
      sharedModuleEmission.stdout,
      /Z_Snapshot_retain\(worker_context->snapshot\);/,
    );
    assert.match(
      sharedModuleEmission.stdout,
      /Z_SharedCounter_retain\(worker_context->shared\);/,
    );
    const sharedModuleExecutable = resolve(
      directory,
      "thread-shared-module",
    );
    const sharedModuleCompilation = spawnSync(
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
        sharedModuleExecutable,
      ],
      { encoding: "utf8", input: sharedModuleEmission.stdout },
    );
    assert.equal(
      sharedModuleCompilation.status,
      0,
      sharedModuleCompilation.stderr,
    );
    const sharedModuleExecution = spawnSync(sharedModuleExecutable, [], {
      encoding: "utf8",
    });
    assert.equal(
      sharedModuleExecution.status,
      0,
      sharedModuleExecution.stderr,
    );

    const unshareableInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-unshareable-capture-invalid.zs",
    );
    const unshareable = spawnSync(
      process.execPath,
      [cli, "self-host-emit", unshareableInput],
      { encoding: "utf8" },
    );
    assert.equal(unshareable.status, 1);
    // The native resolver now reports Stage 0's Z0704 reason before lowering.
    assert.match(
      unshareable.stderr,
      /error\[Z0704\]: capture "snapshot" of type MutableSnapshot cannot cross a native thread boundary: MutableSnapshot exposes mutable method "increment"/,
    );

    for (const [fixture, binding, type] of [[
      "self-host-emit-thread-custom-deinit-capture-invalid.zs",
      "snapshot",
      "ManagedSnapshot",
    ]] as const) {
      const input = resolve(projectRoot, "tests/fixtures", fixture);
      const result = spawnSync(
        process.execPath,
        [cli, "self-host-emit", input],
        { encoding: "utf8" },
      );
      assert.equal(result.status, 1);
      assert.match(
        result.stderr,
        new RegExp(
          `capture "${binding}" of type ${type} cannot cross a native thread boundary: ${type} has a custom deinit whose thread affinity is unknown`,
        ),
      );
    }

    const affineInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-affine-capture-invalid.zs",
    );
    const affine = spawnSync(
      process.execPath,
      [cli, "self-host-emit", affineInput],
      { encoding: "utf8" },
    );
    assert.equal(affine.status, 1);
    assert.match(
      affine.stderr,
      /field "Presenter\.value" requires thread\.main executor context/,
    );

    const sharedRemovalInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-shared-removal-invalid.zs",
    );
    const sharedRemoval = spawnSync(
      process.execPath,
      [cli, "self-host-emit", sharedRemovalInput],
      { encoding: "utf8" },
    );
    assert.equal(sharedRemoval.status, 1);
    assert.match(
      sharedRemoval.stderr,
      /thread\.spawn cannot consume shared ARC capture snapshot/,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 45_000);

test("runs the Zapp worker and main-thread publication natively", () => {
  const directory = mkdtempSync("/tmp/z-self-host-zapp-");
  const input = resolve(
    projectRoot,
    "examples/applications/zapp-skeleton/main.zs",
  );
  try {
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
    // The worker frame hops its placed call to the main executor, which
    // `main` starts and drives while it waits.
    assert.match(emission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
    assert.match(emission.stdout, /z_stage1_async_main_executor_start\(\);/);
    assert.match(emission.stdout, /z_stage1_sleep\(10\)/);

    const executable = resolve(directory, "zapp");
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
    assert.equal(execution.stdout, "Zapp: Ready after background job 1\n");
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 45_000);

test("transfers and discards owned native worker results exactly once", () => {
  const directory = mkdtempSync("/tmp/z-self-host-thread-owned-result-");
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-thread-owned-result.zs",
  );
  try {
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
    assert.match(emission.stdout, /struct Z_Task_StringStorage/);
    assert.match(emission.stdout, /bool result_live;/);
    assert.match(emission.stdout, /storage->result_live = true;/);
    assert.match(
      emission.stdout,
      /Z_String result = storage->result;\n  storage->result_live = false;/,
    );
    assert.match(
      emission.stdout,
      /if \(task->storage->result_live\) \{ Z_String_deinit\(&task->storage->result\);/,
    );

    const executable = resolve(directory, "thread-owned-result");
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

    const invalidInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-affine-result-invalid.zs",
    );
    const invalid = spawnSync(
      process.execPath,
      [cli, "self-host-emit", invalidInput],
      { encoding: "utf8" },
    );
    assert.equal(invalid.status, 1);
    assert.match(
      invalid.stderr,
      /error\[Z0704\]: thread\.spawn result type "AffineResource" cannot cross a native thread boundary yet/,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 45_000);

test("transfers a typed worker failure through attempt await", () => {
  const directory = mkdtempSync("/tmp/z-self-host-thread-error-");
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-thread-error.zs",
  );
  try {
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
    assert.match(emission.stdout, /Z_Task___z_Result_i32_WorkErrorStorage/);
    assert.match(
      emission.stdout,
      /Z___z_Result_i32_WorkErrorTag_failure/,
    );
    assert.match(
      emission.stdout,
      /Z___z_Result_i32_WorkErrorTag_success/,
    );

    const executable = resolve(directory, "thread-error");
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

    const ownedInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-owned-error.zs",
    );
    const ownedEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", ownedInput],
      { encoding: "utf8" },
    );
    assert.equal(ownedEmission.status, 0, ownedEmission.stderr);
    assert.match(
      ownedEmission.stdout,
      /if \(task->storage->result_live\) \{ Z___z_Result_String_OwnedError_deinit\(&task->storage->result\);/,
    );
    assert.match(
      ownedEmission.stdout,
      /case Z___z_Result_String_OwnedErrorTag_failure:[\s\S]*Z_OwnedError_deinit\(&self->payload\.failure\);/,
    );
    assert.match(
      ownedEmission.stdout,
      /case Z___z_Result_String_OwnedErrorTag_success:[\s\S]*Z_String_deinit\(&self->payload\.success\);/,
    );
    const ownedExecutable = resolve(directory, "thread-owned-error");
    const ownedCompilation = spawnSync(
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
        ownedExecutable,
      ],
      { encoding: "utf8", input: ownedEmission.stdout },
    );
    assert.equal(ownedCompilation.status, 0, ownedCompilation.stderr);
    const ownedExecution = spawnSync(ownedExecutable, [], { encoding: "utf8" });
    assert.equal(ownedExecution.status, 0, ownedExecution.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 45_000);

test("cleans owned native worker locals across return and throw", () => {
  const directory = mkdtempSync("/tmp/z-self-host-thread-owned-local-");
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-thread-owned-local.zs",
  );
  try {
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
    assert.match(emission.stdout, /bool _z_stage1_live_local = true;/);
    assert.match(emission.stdout, /bool _z_stage1_live_scratch = true;/);
    assert.match(emission.stdout, /bool _z_stage1_live_error = true;/);
    assert.match(
      emission.stdout,
      /\(_z_stage1_live_local = false, local\)/,
    );
    assert.match(
      emission.stdout,
      /\(_z_stage1_live_scratch = false, scratch\)/,
    );
    assert.match(
      emission.stdout,
      /\(_z_stage1_live_error = false, error\)/,
    );
    assert.match(
      emission.stdout,
      /if \(_z_stage1_live_scratch\) Z_String_deinit\(&scratch\);/,
    );
    assert.match(
      emission.stdout,
      /if \(_z_stage1_live_error\) Z_WorkError_deinit\(&error\);/,
    );

    const executable = resolve(directory, "thread-owned-local");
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
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 45_000);

test("transfers consumed worker captures into results and failures", () => {
  const directory = mkdtempSync("/tmp/z-self-host-thread-capture-result-");
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-thread-capture-result.zs",
  );
  try {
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
    assert.match(emission.stdout, /bool _z_stage1_capture_live_0;/);
    assert.match(emission.stdout, /bool _z_stage1_capture_live_1;/);
    assert.match(
      emission.stdout,
      /worker_context->_z_stage1_capture_live_0 = true;/,
    );
    assert.match(
      emission.stdout,
      /if \(worker_context->_z_stage1_capture_live_0\) Z_String_deinit/,
    );
    assert.match(
      emission.stdout,
      /\(\*_z_stage1_capture_live_0\) = false/,
    );
    assert.match(
      emission.stdout,
      /\(\*_z_stage1_capture_live_1\) = false/,
    );
    assert.match(
      emission.stdout,
      /Z___z_Result_i32_WorkErrorTag_failure/,
    );
    assert.match(emission.stdout, /_z_stage1_live_directSource = false/);
    assert.match(emission.stdout, /_z_stage1_live_blockSource = false/);
    assert.match(emission.stdout, /_z_stage1_live_errorSource = false/);
    assert.match(
      emission.stdout,
      /if \(_z_stage1_live_directSource\) Z_String_deinit\(&directSource\);/,
    );
    assert.match(
      emission.stdout,
      /if \(_z_stage1_live_blockSource\) Z_String_deinit\(&blockSource\);/,
    );
    assert.match(
      emission.stdout,
      /if \(_z_stage1_live_errorSource\) Z_String_deinit\(&errorSource\);/,
    );
    assert.match(emission.stdout, /Z_Task_String_deinit\(&discarded\)/);

    const executable = resolve(directory, "thread-capture-result");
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
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 45_000);

test("propagates an owned worker failure through native try await", () => {
  const directory = mkdtempSync("/tmp/z-self-host-thread-try-await-");
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-thread-try-await.zs",
  );
  try {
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
      /Z___z_Result_String_OwnedError _z_stage1_try_\d+ = Z_Task___z_Result_String_OwnedError_await/,
    );
    assert.match(
      emission.stdout,
      /Z___z_Result_i32_OwnedErrorTag_failure, \.payload = \{ \.failure = _z_stage1_try_\d+\.payload\.failure/,
    );
    assert.match(
      emission.stdout,
      /Z_String_deinit\(&value\);[\s\S]*Z_Task___z_Result_String_OwnedError_deinit\(&worker\);/,
    );

    const wrapped = `${emission.stdout}
#undef main
int main(void) {
  Z___z_Result_i32_OwnedError result = z_stage1_main_result();
  if (result.tag != Z___z_Result_i32_OwnedErrorTag_failure) {
    Z___z_Result_i32_OwnedError_deinit(&result);
    return 1;
  }
  const int status = result.payload.failure.message.length == 13 ? 0 : 2;
  Z___z_Result_i32_OwnedError_deinit(&result);
  return status;
}
`;
    const executable = resolve(directory, "thread-try-await");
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
        "-Dmain=z_entry",
        "-",
        "-o",
        executable,
      ],
      { encoding: "utf8", input: wrapped },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8" });
    assert.equal(execution.status, 0, execution.stderr);

    const positionsInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-try-await-positions.zs",
    );
    const positionsParity = spawnSync(
      process.execPath,
      [cli, "check", positionsInput, "--native-frontend"],
      { encoding: "utf8" },
    );
    assert.equal(positionsParity.status, 0, positionsParity.stderr);
    const positionsEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", positionsInput],
      { encoding: "utf8" },
    );
    assert.equal(positionsEmission.status, 0, positionsEmission.stderr);
    assert.match(positionsEmission.stdout, /Z_String inferred;/);
    assert.match(
      positionsEmission.stdout,
      /Z___z_Result_String_WorkError _z_stage1_try_\d+ =/,
    );
    assert.match(
      positionsEmission.stdout,
      /Z___z_Result_i32_WorkError _z_stage1_return_\d+ = Z_Task___z_Result_i32_WorkError_await/,
    );
    const positionsWrapped = `${positionsEmission.stdout}
#undef main
int main(void) {
  Z___z_Result_i32_WorkError result = z_stage1_main_result();
  if (result.tag != Z___z_Result_i32_WorkErrorTag_success) {
    Z___z_Result_i32_WorkError_deinit(&result);
    return 1;
  }
  const int status = result.payload.success;
  Z___z_Result_i32_WorkError_deinit(&result);
  return status;
}
`;
    const positionsExecutable = resolve(directory, "thread-try-positions");
    const positionsCompilation = spawnSync(
      "clang",
      [
        "-x",
        "c",
        "-std=c11",
        "-Wall",
        "-Wextra",
        "-Werror",
        "-pthread",
        "-Dmain=z_entry",
        "-",
        "-o",
        positionsExecutable,
      ],
      { encoding: "utf8", input: positionsWrapped },
    );
    assert.equal(
      positionsCompilation.status,
      0,
      positionsCompilation.stderr,
    );
    const positionsExecution = spawnSync(positionsExecutable, [], {
      encoding: "utf8",
    });
    assert.equal(positionsExecution.status, 0, positionsExecution.stderr);

    const nestedInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-nested-try-await.zs",
    );
    const nestedParity = spawnSync(
      process.execPath,
      [cli, "check", nestedInput, "--native-frontend"],
      { encoding: "utf8" },
    );
    assert.equal(nestedParity.status, 0, nestedParity.stderr);
    const nestedEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", nestedInput],
      { encoding: "utf8" },
    );
    assert.equal(nestedEmission.status, 0, nestedEmission.stderr);
    const firstAwait = nestedEmission.stdout.indexOf(
      "Z_Task___z_Result_i32_WorkError_await(&(firstWorker))",
    );
    const secondAwait = nestedEmission.stdout.indexOf(
      "Z_Task___z_Result_i32_WorkError_await(&(secondWorker))",
    );
    assert.ok(firstAwait >= 0 && secondAwait > firstAwait);
    assert.match(
      nestedEmission.stdout,
      /measure\(&\(_z_stage1_nested_try_\d+\)\);\n  Z_String_deinit\(&_z_stage1_nested_try_\d+\);/,
    );
    const consumedCall = /consume\((_z_stage1_nested_try_\d+)\)/.exec(
      nestedEmission.stdout,
    );
    assert.ok(consumedCall);
    assert.doesNotMatch(
      nestedEmission.stdout,
      new RegExp(`Z_String_deinit\\(&${consumedCall[1]}\\)`),
    );
    const nestedWrapped = `${nestedEmission.stdout}
#undef main
int main(void) {
  Z___z_Result_i32_WorkError result = z_stage1_main_result();
  if (result.tag != Z___z_Result_i32_WorkErrorTag_success) {
    Z___z_Result_i32_WorkError_deinit(&result);
    return 1;
  }
  const int status = result.payload.success;
  Z___z_Result_i32_WorkError_deinit(&result);
  return status;
}
`;
    const nestedExecutable = resolve(directory, "thread-nested-try-await");
    const nestedCompilation = spawnSync(
      "clang",
      [
        "-x",
        "c",
        "-std=c11",
        "-Wall",
        "-Wextra",
        "-Werror",
        "-pthread",
        "-Dmain=z_entry",
        "-",
        "-o",
        nestedExecutable,
      ],
      { encoding: "utf8", input: nestedWrapped },
    );
    assert.equal(nestedCompilation.status, 0, nestedCompilation.stderr);
    const nestedExecution = spawnSync(nestedExecutable, [], {
      encoding: "utf8",
    });
    assert.equal(nestedExecution.status, 0, nestedExecution.stderr);

    const nestedFailureInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-nested-try-await-failure.zs",
    );
    const nestedFailureEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", nestedFailureInput],
      { encoding: "utf8" },
    );
    assert.equal(
      nestedFailureEmission.status,
      0,
      nestedFailureEmission.stderr,
    );
    const nestedFailureWrapped = `${nestedFailureEmission.stdout}
#undef main
int main(void) {
  Z___z_Result_i32_WorkError result = z_stage1_main_result();
  if (result.tag != Z___z_Result_i32_WorkErrorTag_failure) {
    Z___z_Result_i32_WorkError_deinit(&result);
    return 1;
  }
  const int valid = z_string_equal(
    result.payload.failure.message,
    Z_STRING_LITERAL("selected failure")
  ) ? 0 : 2;
  Z___z_Result_i32_WorkError_deinit(&result);
  return valid;
}
`;
    const nestedFailureExecutable = resolve(
      directory,
      "thread-nested-try-await-failure",
    );
    const nestedFailureCompilation = spawnSync(
      "clang",
      [
        "-x",
        "c",
        "-std=c11",
        "-Wall",
        "-Wextra",
        "-Werror",
        "-pthread",
        "-Dmain=z_entry",
        "-",
        "-o",
        nestedFailureExecutable,
      ],
      { encoding: "utf8", input: nestedFailureWrapped },
    );
    assert.equal(
      nestedFailureCompilation.status,
      0,
      nestedFailureCompilation.stderr,
    );
    const nestedFailureExecution = spawnSync(
      nestedFailureExecutable,
      [],
      { encoding: "utf8" },
    );
    assert.equal(
      nestedFailureExecution.status,
      0,
      nestedFailureExecution.stderr,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 60_000);

test("returns scalar, owned, and typed-error values through native thread.main placement", () => {
  const directory = mkdtempSync("/tmp/z-self-host-thread-main-result-");
  const fixtures = [
    "self-host-emit-thread-main-result.zs",
    "self-host-emit-thread-main-owned.zs",
    "self-host-emit-thread-main-error.zs",
  ];
  try {
    for (const fixture of fixtures) {
      const input = resolve(projectRoot, "tests/fixtures", fixture);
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
      // The worker frame hops its placed call to main, where the callee runs
      // on its own async tier.
      assert.match(emission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);

      const executable = resolve(directory, fixture.replace(/\.zs$/, ""));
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
    }

    const synchronousInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-main-synchronous.zs",
    );
    const synchronousEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", synchronousInput],
      { encoding: "utf8" },
    );
    assert.equal(synchronousEmission.status, 0, synchronousEmission.stderr);
    // A synchronous placed callee runs in a lifted frame hopped to main.
    assert.match(synchronousEmission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
    const synchronousExecutable = resolve(directory, "thread-main-sync");
    const synchronousCompilation = spawnSync(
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
        synchronousExecutable,
      ],
      { encoding: "utf8", input: synchronousEmission.stdout },
    );
    assert.equal(
      synchronousCompilation.status,
      0,
      synchronousCompilation.stderr,
    );
    const synchronousExecution = spawnSync(
      synchronousExecutable,
      [],
      { encoding: "utf8" },
    );
    assert.equal(
      synchronousExecution.status,
      0,
      synchronousExecution.stderr,
    );

    const unplacedInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-main-inherited-async.zs",
    );
    const unplacedEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", unplacedInput],
      { encoding: "utf8" },
    );
    assert.equal(
      unplacedEmission.status,
      0,
      unplacedEmission.stderr,
    );
    const unplacedExecutable = resolve(directory, "thread-main-inherited");
    const unplacedCompilation = spawnSync(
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
        unplacedExecutable,
      ],
      { encoding: "utf8", input: unplacedEmission.stdout },
    );
    assert.equal(
      unplacedCompilation.status,
      0,
      unplacedCompilation.stderr,
    );
    const unplacedExecution = spawnSync(
      unplacedExecutable,
      [],
      { encoding: "utf8" },
    );
    assert.equal(
      unplacedExecution.status,
      0,
      unplacedExecution.stderr,
    );

    const segmentsInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-main-segments.zs",
    );
    const segmentsParity = spawnSync(
      process.execPath,
      [cli, "check", segmentsInput, "--native-frontend"],
      { encoding: "utf8" },
    );
    assert.equal(segmentsParity.status, 0, segmentsParity.stderr);
    const segmentsEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", segmentsInput],
      { encoding: "utf8" },
    );
    assert.equal(segmentsEmission.status, 0, segmentsEmission.stderr);
    // The callee's delays run on the main executor's timers, inside the hop.
    assert.match(segmentsEmission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
    assert.match(segmentsEmission.stdout, /z_stage1_async_schedule_delay\(task, 1\)/);
    const segmentsExecutable = resolve(directory, "thread-main-segments");
    const segmentsCompilation = spawnSync(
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
        segmentsExecutable,
      ],
      { encoding: "utf8", input: segmentsEmission.stdout },
    );
    assert.equal(
      segmentsCompilation.status,
      0,
      segmentsCompilation.stderr,
    );
    const segmentsExecution = spawnSync(
      segmentsExecutable,
      [],
      { encoding: "utf8" },
    );
    assert.equal(segmentsExecution.status, 0, segmentsExecution.stderr);
    assert.equal(
      segmentsExecution.stdout,
      "main segment 1: 0\nmain segment 2: 0\n",
    );

    for (const fixture of [
      "self-host-emit-thread-main-locals.zs",
      "self-host-emit-thread-main-owned-local.zs",
    ]) {
      const input = resolve(projectRoot, "tests/fixtures", fixture);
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
      // The callee's locals live in its async frame on main, inside the hop.
      assert.match(emission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
      const executable = resolve(directory, fixture.replace(/\.zs$/, ""));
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
    }

    const structuredIfInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-main-if.zs",
    );
    const structuredIfParity = spawnSync(
      process.execPath,
      [cli, "check", structuredIfInput, "--native-frontend"],
      { encoding: "utf8" },
    );
    assert.equal(structuredIfParity.status, 0, structuredIfParity.stderr);
    const structuredIfEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", structuredIfInput],
      { encoding: "utf8" },
    );
    assert.equal(structuredIfEmission.status, 0, structuredIfEmission.stderr);
    // The callee's suspending `if` runs in its general frame, hopped to main.
    assert.match(structuredIfEmission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
    assert.doesNotMatch(structuredIfEmission.stdout, /bool branch_0;/);
    const structuredIfExecutable = resolve(directory, "thread-main-if");
    const structuredIfCompilation = spawnSync(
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
        structuredIfExecutable,
      ],
      { encoding: "utf8", input: structuredIfEmission.stdout },
    );
    assert.equal(
      structuredIfCompilation.status,
      0,
      structuredIfCompilation.stderr,
    );
    const structuredIfExecution = spawnSync(
      structuredIfExecutable,
      [],
      { encoding: "utf8" },
    );
    assert.equal(
      structuredIfExecution.status,
      0,
      structuredIfExecution.stderr,
    );

    const structuredIfOwnedInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-main-if-owned.zs",
    );
    const structuredIfOwnedEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", structuredIfOwnedInput],
      { encoding: "utf8" },
    );
    assert.equal(
      structuredIfOwnedEmission.status,
      0,
      structuredIfOwnedEmission.stderr,
    );
    // The callee's owned branch local lives in its general frame, hopped to main.
    assert.match(structuredIfOwnedEmission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
    const structuredIfOwnedExecutable = resolve(
      directory,
      "thread-main-if-owned",
    );
    const structuredIfOwnedCompilation = spawnSync(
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
        structuredIfOwnedExecutable,
      ],
      { encoding: "utf8", input: structuredIfOwnedEmission.stdout },
    );
    assert.equal(
      structuredIfOwnedCompilation.status,
      0,
      structuredIfOwnedCompilation.stderr,
    );
    const structuredIfOwnedExecution = spawnSync(
      structuredIfOwnedExecutable,
      [],
      { encoding: "utf8" },
    );
    assert.equal(
      structuredIfOwnedExecution.status,
      0,
      structuredIfOwnedExecution.stderr,
    );
    assert.equal(structuredIfOwnedExecution.stdout, "released branch 42\n");

    const structuredMatchInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-main-match.zs",
    );
    const structuredMatchParity = spawnSync(
      process.execPath,
      [cli, "check", structuredMatchInput, "--native-frontend"],
      { encoding: "utf8" },
    );
    assert.equal(structuredMatchParity.status, 0, structuredMatchParity.stderr);
    const structuredMatchEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", structuredMatchInput],
      { encoding: "utf8" },
    );
    assert.equal(
      structuredMatchEmission.status,
      0,
      structuredMatchEmission.stderr,
    );
    // The callee's suspending `match` runs in its general frame, hopped to main.
    assert.match(structuredMatchEmission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
    assert.doesNotMatch(structuredMatchEmission.stdout, /size_t arm_0;/);
    const structuredMatchExecutable = resolve(directory, "thread-main-match");
    const structuredMatchCompilation = spawnSync(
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
        structuredMatchExecutable,
      ],
      { encoding: "utf8", input: structuredMatchEmission.stdout },
    );
    assert.equal(
      structuredMatchCompilation.status,
      0,
      structuredMatchCompilation.stderr,
    );
    const structuredMatchExecution = spawnSync(
      structuredMatchExecutable,
      [],
      { encoding: "utf8" },
    );
    assert.equal(
      structuredMatchExecution.status,
      0,
      structuredMatchExecution.stderr,
    );

    const structuredMatchPayloadInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-main-match-payload.zs",
    );
    const structuredMatchPayloadParity = spawnSync(
      process.execPath,
      [cli, "check", structuredMatchPayloadInput, "--native-frontend"],
      { encoding: "utf8" },
    );
    assert.equal(
      structuredMatchPayloadParity.status,
      0,
      structuredMatchPayloadParity.stderr,
    );
    const structuredMatchPayloadEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", structuredMatchPayloadInput],
      { encoding: "utf8" },
    );
    assert.equal(
      structuredMatchPayloadEmission.status,
      0,
      structuredMatchPayloadEmission.stderr,
    );
    // The callee's payload match runs in its general frame, hopped to main.
    assert.match(structuredMatchPayloadEmission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
    const structuredMatchPayloadExecutable = resolve(
      directory,
      "thread-main-match-payload",
    );
    const structuredMatchPayloadCompilation = spawnSync(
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
        structuredMatchPayloadExecutable,
      ],
      { encoding: "utf8", input: structuredMatchPayloadEmission.stdout },
    );
    assert.equal(
      structuredMatchPayloadCompilation.status,
      0,
      structuredMatchPayloadCompilation.stderr,
    );
    const structuredMatchPayloadExecution = spawnSync(
      structuredMatchPayloadExecutable,
      [],
      { encoding: "utf8" },
    );
    assert.equal(
      structuredMatchPayloadExecution.status,
      0,
      structuredMatchPayloadExecution.stderr,
    );

    const structuredMatchOwnedInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-emit-thread-main-match-owned.zs",
    );
    const structuredMatchOwnedEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", structuredMatchOwnedInput],
      { encoding: "utf8" },
    );
    assert.equal(
      structuredMatchOwnedEmission.status,
      0,
      structuredMatchOwnedEmission.stderr,
    );
    // The callee's owned match subject lives in its general frame, hopped to main.
    assert.match(structuredMatchOwnedEmission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
    const structuredMatchOwnedExecutable = resolve(
      directory,
      "thread-main-match-owned",
    );
    const structuredMatchOwnedCompilation = spawnSync(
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
        structuredMatchOwnedExecutable,
      ],
      { encoding: "utf8", input: structuredMatchOwnedEmission.stdout },
    );
    assert.equal(
      structuredMatchOwnedCompilation.status,
      0,
      structuredMatchOwnedCompilation.stderr,
    );
    const structuredMatchOwnedExecution = spawnSync(
      structuredMatchOwnedExecutable,
      [],
      { encoding: "utf8" },
    );
    assert.equal(
      structuredMatchOwnedExecution.status,
      0,
      structuredMatchOwnedExecution.stderr,
    );
    assert.equal(
      structuredMatchOwnedExecution.stdout,
      "released match branch 42\n",
    );

    for (const [fixture, executableName, expectedOutput] of [
      [
        "self-host-emit-thread-main-match-owned-payload.zs",
        "thread-main-match-owned-payload",
        "",
      ],
      [
        "self-host-emit-thread-main-match-owned-error.zs",
        "thread-main-match-owned-error",
        "released failed match payload 42\n",
      ],
      [
        "self-host-emit-thread-main-match-computed-payload.zs",
        "thread-main-match-computed-payload",
        "released computed match payload 42\n",
      ],
      [
        "self-host-emit-thread-main-match-computed-constructor.zs",
        "thread-main-match-computed-constructor",
        "",
      ],
    ] as const) {
      const input = resolve(projectRoot, "tests/fixtures", fixture);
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
      // Owned match payloads live in the callee's general frame, hopped to main.
      assert.match(emission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
      const executable = resolve(directory, executableName);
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
      assert.equal(execution.stdout, expectedOutput);
    }

    for (const [fixture, diagnostic] of [
      [
        "self-host-emit-thread-main-uninitialized-local-invalid.zs",
        /requires local staged to be initialized before it crosses a suspension/,
      ],
    ] as const) {
      const input = resolve(projectRoot, "tests/fixtures", fixture);
      const emission = spawnSync(
        process.execPath,
        [cli, "self-host-emit", input],
        { encoding: "utf8" },
      );
      assert.equal(emission.status, 1);
      assert.match(emission.stderr, diagnostic);
    }

    for (const [fixture, line] of [
      ["self-host-emit-thread-main-match-payload-invalid.zs", 17],
      ["self-host-borrowed-match-scalar-suspension-invalid.zs", 11],
      ["self-host-borrowed-match-expression-suspension-invalid.zs", 11],
    ] as const) {
      const input = resolve(projectRoot, "tests/fixtures", fixture);
      const stage0Diagnostic = diagnostics(
        readFileSync(input, "utf8"),
        input,
      )[0];
      assert.equal(stage0Diagnostic?.code, "Z0704");
      assert.match(
        stage0Diagnostic?.message ?? "",
        /cannot await while borrowed storage "(?:route|mode)" is live/,
      );
      const resolution = spawnSync(
        process.execPath,
        [cli, "self-host-resolve", input],
        { encoding: "utf8" },
      );
      assert.equal(resolution.status, 1);
      assert.match(
        resolution.stderr,
        new RegExp(`:${line}:7: error\\[Z0704\\]: cannot await while borrowed storage \\"(?:route|mode)\\" is live`),
      );
    }

    const generatorBorrowInput = resolve(
      projectRoot,
      "tests/fixtures/self-host-async-generator-borrowed-match.zs",
    );
    assert.doesNotThrow(() => check(
      readFileSync(generatorBorrowInput, "utf8"),
      generatorBorrowInput,
    ));
    const generatorBorrowResolution = spawnSync(
      process.execPath,
      [cli, "self-host-resolve", generatorBorrowInput],
      { encoding: "utf8" },
    );
    assert.equal(
      generatorBorrowResolution.status,
      0,
      generatorBorrowResolution.stderr,
    );

    // A worker frame with a suspension inside an `if`, or a non-tail placed
    // call, hops to main, as does a worker awaiting a main-affine callee that
    // returns early ahead of its delay; all run as in Stage 0.
    for (const [fixture, status] of [
      ["self-host-emit-thread-main-control-flow-suspension.zs", 42],
      ["self-host-emit-thread-main-nested-if-suspension.zs", 42],
      ["self-host-emit-thread-main-nontail-suspension.zs", 0],
    ] as const) {
      const hopInput = resolve(projectRoot, "tests/fixtures", fixture);
      const hopEmission = spawnSync(
        process.execPath,
        [cli, "self-host-emit", hopInput],
        { encoding: "utf8" },
      );
      assert.equal(hopEmission.status, 0, hopEmission.stderr);
      assert.match(hopEmission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
      const hopExecutable = resolve(directory, fixture.replace(/\.zs$/, ""));
      const hopCompilation = spawnSync(
        "clang",
        ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread", "-", "-o", hopExecutable],
        { encoding: "utf8", input: hopEmission.stdout },
      );
      assert.equal(hopCompilation.status, 0, hopCompilation.stderr);
      const hopExecution = spawnSync(hopExecutable, [], { encoding: "utf8" });
      assert.equal(hopExecution.status, status, hopExecution.stderr);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 60_000);

test("preserves while iteration, loop control, and owned locals across main suspension", () => {
  const directory = mkdtempSync("/tmp/z-self-host-thread-main-while-");
  // Each callee's suspending loop runs in its general frame, hopped to main:
  // loop control, owned iteration locals, and `try` inside the loop.
  const fixtures = [
    ["self-host-emit-thread-main-while.zs", ""],
    ["self-host-emit-thread-main-while-control.zs", ""],
    [
      "self-host-emit-thread-main-while-owned.zs",
      "released iteration 1\nreleased iteration 2\nreleased iteration 3\nreleased iteration 4\n",
    ],
    [
      "self-host-emit-thread-main-while-return.zs",
      "released return iteration 1\nreleased return iteration 1\nreleased return iteration 2\n",
    ],
    [
      "self-host-emit-thread-main-while-throw.zs",
      "released throw iteration 1\nreleased throw iteration 2\n",
    ],
    [
      "self-host-emit-thread-main-while-try.zs",
      "released try iteration 1\nreleased try iteration 2\nreleased try iteration 1\nreleased try iteration 1\nreleased try iteration 2\n",
    ],
  ] as const;
  try {
    for (const [fixture, expectedOutput] of fixtures) {
      const input = resolve(projectRoot, "tests/fixtures", fixture);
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
      assert.match(emission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
      if (fixture.endsWith("-try.zs")) {
        // A `try` assigned over an owned frame local destroys the old value
        // while it is live.
        assert.match(
          emission.stdout,
          /if \(_z_stage1_live_replacement\) Z_String_deinit\(&_z_stage1_frame_binding_replacement\);/,
        );
      }

      const executable = resolve(directory, fixture.replace(/\.zs$/, ""));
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
      assert.equal(execution.stdout, expectedOutput);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 90_000);

test("requests native worker cancellation and joins owned cleanup", () => {
  const directory = mkdtempSync("/tmp/z-self-host-thread-cancel-");
  const fixtures = [
    "self-host-emit-thread-cancel.zs",
    "self-host-emit-thread-cancel-main.zs",
    "self-host-emit-thread-cancel-main-match.zs",
    "self-host-emit-thread-cancel-main-while.zs",
  ];
  try {
    for (const fixture of fixtures) {
      const input = resolve(projectRoot, "tests/fixtures", fixture);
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
      assert.match(emission.stdout, /bool cancellation_requested;/);
      assert.match(emission.stdout, /_is_cancellation_requested\(/);
      assert.match(emission.stdout, /storage->cancellation_requested = true;/);
      assert.match(emission.stdout, /_cancel\(&\(worker\)\);/);
      if (
        !fixture.endsWith("-match.zs")
        && !fixture.endsWith("-while.zs")
      ) {
        assert.match(
          emission.stdout,
          /if \(task->storage->result_live\) \{ Z_.*_deinit\(&task->storage->result\); task->storage->result_live = false; \}/,
        );
      }

      if (fixture.includes("thread-cancel-main")) {
        // The callee takes the general frame: the worker frame hops to it,
        // and cancelling the worker cancels the hopped frame on main.
        assert.match(emission.stdout, /frame->child = z_stage1_async_hop_start\(task->executor, /);
        assert.match(emission.stdout, /z_stage1_async_cancel_from_thread\(hop->target, hop->child\.task\)/);
        assert.match(emission.stdout, /z_stage1_sleep\(10\);/);
      }

      const executable = resolve(directory, fixture.replace(/\.zs$/, ""));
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
      // The worker's request to run on the main thread is still queued when
      // the main thread cancels the worker. The placed call then either
      // starts and is cancelled at its first suspension, or is withdrawn
      // before it starts: which one is a race between the two threads, and
      // both are correct. The first exercises the frame's cleanup and is the
      // usual one (about 19 runs in 20), so it has to show up.
      const outcomes: Record<string, [string, string]> = {
        "self-host-emit-thread-cancel-main.zs": ["entered main segment\nreleased pending main request\n", ""],
        "self-host-emit-thread-cancel-main-match.zs": [
          "entered match main segment\nreleased match payload frame\n", "released match payload frame\n",
        ],
        "self-host-emit-thread-cancel-main-while.zs": ["entered loop main segment\nreleased loop frame 1\n", ""],
      };
      // The first fixture cancels a worker that places nothing: one run.
      const expected = outcomes[fixture];
      let sawStarted = expected === undefined;
      for (let run = 0; run < 6 && (run == 0 || !sawStarted); run += 1) {
        const execution = spawnSync(executable, [], { encoding: "utf8" });
        assert.equal(execution.status, 0, execution.stderr);
        if (expected === undefined) continue;
        if (execution.stdout === expected[0]) sawStarted = true;
        else assert.equal(execution.stdout, expected[1], fixture);
      }
      assert.ok(sawStarted, `${fixture}: the placed call never started before its cancellation`);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 30_000);

test("lowers filesystem lock ownership through the native frontend", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-fs-lock.zs",
  );
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /typedef struct Z_FsLock/);
  assert.match(emission.stdout, /z_stage1_fs_lock/);
  assert.match(
    emission.stdout,
    /Z_FsLock_deinit\(&\(lock\)\);\n  return/,
  );
  assert.doesNotMatch(
    emission.stdout,
    /Z_FsLock_deinit\(&\(lock\)\);[\s\S]*Z_FsLock_deinit\(&lock\)/,
  );

  const directory = mkdtempSync("/tmp/z-self-host-fs-lock-");
  const executable = resolve(directory, "fs-lock");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);
});

test("allocates and reversely cleans Arena values through the native frontend", () => {
  const input = resolve(
    projectRoot,
    "examples/language/ownership/arena.zs",
  );
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /typedef struct Z_Arena/);
  assert.match(emission.stdout, /z_stage1_arena_create_\d+_ParsedRecord/);
  assert.match(emission.stdout, /z_stage1_arena_register_cleanup/);
  assert.match(emission.stdout, /z_stage1_arena_reset\(&\(scratch\)\)/);

  const directory = mkdtempSync("/tmp/z-self-host-arena-");
  const executable = resolve(directory, "arena");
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
      "record 20 came from line 1",
      "record 22 came from line 8",
      "released record 22",
      "released record 20",
      "record 42 came from line 12",
      "released record 42",
      "",
    ].join("\n"),
  );

  const managedInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-arena.zs",
  );
  const managedParity = spawnSync(
    process.execPath,
    [cli, "check", managedInput, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(managedParity.status, 0, managedParity.stderr);
  const managedEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", managedInput],
    { encoding: "utf8" },
  );
  assert.equal(managedEmission.status, 0, managedEmission.stderr);
  assert.match(managedEmission.stdout, /Z_Arena scratch = z_stage1_arena_new/);
  assert.match(
    managedEmission.stdout,
    /z_stage1_arena_create_\d+_ScratchBatch/,
  );
  assert.match(managedEmission.stdout, /Z_ScratchBatch_deinit/);
  assert.doesNotMatch(managedEmission.stdout, /Z___z_Array_i32_deinit\(&values\)/);
  assert.match(
    managedEmission.stdout,
    /void _z_function_\d+_finish\(Z_Arena region\) \{\n  \(void\)region;\n  Z_Arena_deinit\(&region\);/,
  );
  assert.match(managedEmission.stdout, /finish\(scratch\);/);
  assert.doesNotMatch(managedEmission.stdout, /Z_Arena_deinit\(&scratch\)/);

  const managedExecutable = resolve(directory, "managed-arena");
  const managedCompilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-",
      "-o",
      managedExecutable,
    ],
    { encoding: "utf8", input: managedEmission.stdout },
  );
  assert.equal(managedCompilation.status, 0, managedCompilation.stderr);
  const managedExecution = spawnSync(
    managedExecutable,
    [],
    { encoding: "utf8" },
  );
  assert.equal(managedExecution.status, 0, managedExecution.stderr);
  assert.equal(
    managedExecution.stdout,
    "compiler scratch: 42\n"
      + "released compiler scratch\n"
      + "released identity 7\n",
  );

  const pressureInput = resolve(
    projectRoot,
    "examples/applications/source-inspector/arena-smoke.zs",
  );
  const pressureEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", pressureInput],
    { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
  );
  assert.equal(pressureEmission.status, 0, pressureEmission.stderr);
  assert.match(
    pressureEmission.stdout,
    /z_stage1_arena_create_\d+_TokenCoordinate/,
  );
  const coordinateHelper = pressureEmission.stdout.match(
    /static inline[^\n]*const Z_TokenCoordinate \*z_stage1_arena_create_\d+_TokenCoordinate\([^]*?\n}\n/,
  )?.[0] ?? "";
  assert.notEqual(coordinateHelper, "");
  assert.doesNotMatch(coordinateHelper, /z_stage1_arena_register_cleanup/);

  const pressureExecutable = resolve(directory, "arena-source-inspector");
  const pressureCompilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-",
      "-o",
      pressureExecutable,
    ],
    { encoding: "utf8", input: pressureEmission.stdout },
  );
  assert.equal(pressureCompilation.status, 0, pressureCompilation.stderr);
  const pressureExecution = spawnSync(
    pressureExecutable,
    [],
    { encoding: "utf8", cwd: projectRoot },
  );
  assert.equal(pressureExecution.status, 0, pressureExecution.stderr);
  assert.match(
    pressureExecution.stdout,
    /^inspected \d+ compiler tokens with checksum \d+\n$/,
  );

  const graphInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-arena-graph.zs",
  );
  const graphParity = spawnSync(
    process.execPath,
    [cli, "check", graphInput, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(graphParity.status, 0, graphParity.stderr);
  const ownerlessJoinInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-check-arena-ownerless-joins.zs",
  );
  const ownerlessJoinParity = spawnSync(
    process.execPath,
    [cli, "check", ownerlessJoinInput, "--native-frontend"],
    { encoding: "utf8" },
  );
  assert.equal(ownerlessJoinParity.status, 0, ownerlessJoinParity.stderr);
  const graphEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", graphInput],
    { encoding: "utf8" },
  );
  assert.equal(graphEmission.status, 0, graphEmission.stderr);
  assert.match(
    graphEmission.stdout,
    /typedef struct Z_TokenSpan \{\n  Z_TokenCoordinate const \* first;\n  Z_TokenCoordinate const \* last;/,
  );
  assert.match(
    graphEmission.stdout,
    /const Z_TokenCoordinate \* const first = \(\*span\)\.first;/,
  );
  assert.match(
    graphEmission.stdout,
    /Z___z_Array_TokenSpan_from\(/,
  );
  assert.match(
    graphEmission.stdout,
    /Z___z_Array_TokenSpan_push\(&\(pendingSpans\), pending\)/,
  );
  assert.match(
    graphEmission.stdout,
    /typedef Z_LinkedNode const \* Z___z_NicheViewOption_LinkedNode;/,
  );
  assert.match(
    graphEmission.stdout,
    /Z_LinkedNode linkedTailPending = \(Z_LinkedNode\)\{\.value = 22, \.next = NULL\};/,
  );
  assert.match(
    graphEmission.stdout,
    /Z_LinkedNode linkedHeadPending = \(Z_LinkedNode\)\{\.value = 20, \.next = linkedTail\};/,
  );
  assert.doesNotMatch(
    graphEmission.stdout,
    /Z___z_NicheViewOption_LinkedNodeTag/,
  );
  assert.match(
    graphEmission.stdout,
    /struct Z___z_Map_6_StringLinkedNode_Entry \{\n  Z_String key;\n  Z_LinkedNode value;/,
  );
  assert.match(
    graphEmission.stdout,
    /Z___z_Map_6_StringLinkedNode_get\(storedLinks, Z_STRING_LITERAL\("stored"\)\)/,
  );
  assert.match(
    graphEmission.stdout,
    /Z___z_Option_LinkedNode Z___z_Map_6_StringLinkedNode_remove/,
  );
  assert.match(
    graphEmission.stdout,
    /Z___z_Map_6_StringLinkedNode_remove\(&\(linkedByName\), Z_STRING_LITERAL\("compiler"\)\)/,
  );
  assert.match(
    graphEmission.stdout,
    /z_stage1_arena_create_\d+___z_Option_LinkedNode/,
  );
  assert.match(
    graphEmission.stdout,
    /Z___z_Map_6_StringLinkedNode_delete\(&\(linkedByName\), Z_STRING_LITERAL\("retained"\)\)/,
  );
  assert.match(
    graphEmission.stdout,
    /Z___z_Map_6_StringLinkedNode_clear\(&\(linkedByName\)\)/,
  );
  const namedMapDelete = graphEmission.stdout.match(
    /static __attribute__\(\(unused\)\) bool Z___z_Map_6_StringNamedTokenSpan_delete[^]*?\n\}/,
  )?.[0] ?? "";
  assert.match(namedMapDelete, /Z_NamedTokenSpan_deinit\(&self->entries\[entry\]\.value\)/);
  const namedMapClear = graphEmission.stdout.match(
    /static __attribute__\(\(unused\)\) void Z___z_Map_6_StringNamedTokenSpan_clear[^]*?\n\}/,
  )?.[0] ?? "";
  assert.match(namedMapClear, /Z_NamedTokenSpan_deinit\(&self->entries\[self->length\]\.value\)/);
  assert.match(namedMapClear, /memset\(self->buckets, 0, self->bucketCount \* sizeof\(size_t\)\)/);
  assert.match(
    graphEmission.stdout,
    /z_stage1_arena_create_\d+___z_Map_6_StringLinkedNode/,
  );
  const namedDestructor = graphEmission.stdout.match(
    /static __attribute__\(\(unused\)\) void Z_NamedTokenSpan_deinit\(Z_NamedTokenSpan \*self\) \{[^]*?\n\}/,
  )?.[0] ?? "";
  assert.notEqual(namedDestructor, "");
  assert.match(namedDestructor, /Z_String_deinit\(&self->name\)/);
  assert.doesNotMatch(namedDestructor, /self->span/);
  assert.match(
    graphEmission.stdout,
    /_z_stage1_live_namedPending = false, namedPending/,
  );
  assert.match(
    graphEmission.stdout,
    /if \(_z_stage1_live_namedPending\) Z_NamedTokenSpan_deinit\(&namedPending\)/,
  );
  const graphExecutable = resolve(directory, "arena-graph");
  const graphCompilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-",
      "-o",
      graphExecutable,
    ],
    { encoding: "utf8", input: graphEmission.stdout },
  );
  assert.equal(graphCompilation.status, 0, graphCompilation.stderr);
  const graphExecution = spawnSync(
    graphExecutable,
    [],
    { encoding: "utf8" },
  );
  assert.equal(graphExecution.status, 0, graphExecution.stderr);
  assert.equal(graphExecution.stdout, "stored arena span 42\n");

  const bundleInput = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-arena-owner-bundle.zs",
  );
  const bundleEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", bundleInput],
    { encoding: "utf8" },
  );
  assert.equal(bundleEmission.status, 0, bundleEmission.stderr);
  assert.match(bundleEmission.stdout, /return \(Z_ParsedFile\)\{\.arena = arena, \.roots = roots\};/);
  assert.doesNotMatch(bundleEmission.stdout, /malloc\(sizeof\(Z_ParsedFile\)\)/);
  const bundleDestructor = bundleEmission.stdout.match(
    /static __attribute__\(\(unused\)\) void Z_ParsedFile_deinit\(Z_ParsedFile \*self\) \{[^]*?\n\}/,
  )?.[0] ?? "";
  assert.notEqual(bundleDestructor, "");
  assert.ok(
    bundleDestructor.indexOf("Z___z_Array_NodeRef_deinit(&self->roots)")
      < bundleDestructor.indexOf("Z_Arena_deinit(&self->arena)"),
  );

  const invalidCases = [
    {
      name: "arena-owner-bundle-mutable",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct ItemRef { item: view Item; }",
        "struct Bundle { arena: Arena; roots: Array<ItemRef>; }",
        "function main(): i32 { return 0; }",
        "",
      ].join("\n"),
      expected: /must be a readonly struct/,
    },
    {
      name: "arena-owner-bundle-wrong-owner",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct ItemRef { item: view Item; }",
        "readonly struct Bundle { arena: Arena; roots: Array<ItemRef>; }",
        "function build(): Bundle {",
        "  let arena = Arena();",
        "  let other = Arena();",
        "  const item = arena.create(Item({ value: 42 }));",
        "  const roots = Array<ItemRef>(ItemRef({ item }));",
        "  return Bundle({ arena: move other, roots: move roots });",
        "}",
        "function main(): i32 { return 0; }",
        "",
      ].join("\n"),
      expected: /must borrow from the moved Arena "other"/,
    },
    {
      name: "arena-owner-bundle-stale-view",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct ItemRef { item: view Item; }",
        "readonly struct Bundle { arena: Arena; roots: Array<ItemRef>; }",
        "function build(): Bundle {",
        "  let arena = Arena();",
        "  const item = arena.create(Item({ value: 42 }));",
        "  const roots = Array<ItemRef>(ItemRef({ item }));",
        "  const bundle = Bundle({ arena: move arena, roots: move roots });",
        "  const invalid = item.value;",
        "  return bundle;",
        "}",
        "function main(): i32 { return 0; }",
        "",
      ].join("\n"),
      expected: /use of moved value "item"/,
    },
    {
      name: "arena-live-reset",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "function main(): i32 {",
        "  let arena = Arena();",
        "  const item = arena.create(Item({ value: 42 }));",
        "  arena.reset();",
        "  return item.value;",
        "}",
        "",
      ].join("\n"),
      expected: /cannot reset Arena "arena" while view "item" is live/,
    },
    {
      name: "arena-immutable",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "function main(): i32 {",
        "  const arena = Arena();",
        "  const item = arena.create(Item({ value: 42 }));",
        "  return item.value;",
        "}",
        "",
      ].join("\n"),
      expected: /Arena\.create requires addressable let storage/,
    },
    {
      name: "arena-async",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "async function main(): i32 {",
        "  let arena = Arena();",
        "  const item = arena.create(Item({ value: 42 }));",
        "  return item.value;",
        "}",
        "",
      ].join("\n"),
      expected: /Arena access cannot cross suspension/,
    },
    {
      name: "arena-class-root",
      source: [
        'import { Arena } from "std/memory";',
        "class Session { id: i32; }",
        "function main(): i32 {",
        "  let arena = Arena();",
        "  const session = arena.create(new Session({ id: 42 }));",
        "  return session.id;",
        "}",
        "",
      ].join("\n"),
      expected: /Arena\.create does not directly root reference-identity objects/,
    },
    {
      name: "arena-local-view-return",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "function leak(): view Item {",
        "  let arena = Arena();",
        "  const item = arena.create(Item({ value: 42 }));",
        "  return item;",
        "}",
        "function main(): i32 { return 0; }",
        "",
      ].join("\n"),
      expected: /parameter-provenanced view must return an immutable input/,
    },
    {
      name: "arena-nested-region",
      source: [
        'import { Arena as Region } from "std/memory";',
        "function main(): i32 {",
        "  let outer = Region();",
        "  let inner = Region();",
        "  const nested = outer.create(inner);",
        "  return 0;",
        "}",
        "",
      ].join("\n"),
      expected: /Arena\.create cannot store Region/,
    },
    {
      name: "arena-stored-view-wrong-region",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct Pair { first: view Item; last: view Item; }",
        "function main(): i32 {",
        "  let source = Arena();",
        "  let destination = Arena();",
        "  const first = source.create(Item({ value: 20 }));",
        "  const last = source.create(Item({ value: 22 }));",
        "  const pending = Pair({ first, last });",
        "  const stored = destination.create(pending);",
        "  return stored.first.value;",
        "}",
        "",
      ].join("\n"),
      expected: /only in the Arena that owns every embedded view/,
    },
    {
      name: "arena-stored-view-copy",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct Pair { first: view Item; last: view Item; }",
        "function main(): i32 {",
        "  let arena = Arena();",
        "  const first = arena.create(Item({ value: 20 }));",
        "  const last = arena.create(Item({ value: 22 }));",
        "  const pending = Pair({ first, last });",
        "  const copied = pending;",
        "  const stored = arena.create(pending);",
        "  return stored.first.value + copied.last.value;",
        "}",
        "",
      ].join("\n"),
      expected: /view-bearing value "pending" cannot be copied/,
    },
    {
      name: "arena-stored-array-empty",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct Pair { first: view Item; last: view Item; }",
        "function main(): i32 {",
        "  let arena = Arena();",
        "  const pending = Array<Pair>();",
        "  const stored = arena.create(pending);",
        "  return i32(stored.length);",
        "}",
        "",
      ].join("\n"),
      expected: /empty view-bearing Array must use let/,
    },
    {
      name: "arena-stored-array-mixed",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct Pair { first: view Item; last: view Item; }",
        "function main(): i32 {",
        "  let firstArena = Arena();",
        "  let secondArena = Arena();",
        "  const first = firstArena.create(Item({ value: 20 }));",
        "  const last = secondArena.create(Item({ value: 22 }));",
        "  const pending = Array<Pair>(Pair({ first, last }));",
        "  return i32(pending.length);",
        "}",
        "",
      ].join("\n"),
      expected: /must borrow from exactly one owner/,
    },
    {
      name: "arena-stored-map-empty",
      source: [
        'import { Map } from "std/collections";',
        "struct Item { value: i32; }",
        "struct Link { item: view Item; }",
        "function main(): i32 {",
        "  const links = Map<String, Link>();",
        "  return 0;",
        "}",
        "",
      ].join("\n"),
      expected: /empty view-bearing Map must use let/,
    },
    {
      name: "arena-stored-map-mixed",
      source: [
        'import { Map } from "std/collections";',
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct Link { item: view Item; }",
        "function main(): i32 {",
        "  let firstArena = Arena();",
        "  let secondArena = Arena();",
        "  const first = firstArena.create(Item({ value: 20 }));",
        "  const second = secondArena.create(Item({ value: 22 }));",
        "  let links = Map<String, Link>();",
        '  links.set("first", Link({ item: first }));',
        '  links.set("second", Link({ item: second }));',
        "  return 0;",
        "}",
        "",
      ].join("\n"),
      expected: /already carries provenance from another Arena/,
    },
    {
      name: "arena-stored-map-wrong-region",
      source: [
        'import { Map } from "std/collections";',
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct Link { item: view Item; }",
        "function main(): i32 {",
        "  let source = Arena();",
        "  let destination = Arena();",
        "  const item = source.create(Item({ value: 42 }));",
        "  let links = Map<String, Link>();",
        '  links.set("item", Link({ item }));',
        "  const stored = destination.create(links);",
        "  return 0;",
        "}",
        "",
      ].join("\n"),
      expected: /only in the Arena that owns every embedded view/,
    },
    {
      name: "arena-stored-array-wrong-region",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct Pair { first: view Item; last: view Item; }",
        "function main(): i32 {",
        "  let source = Arena();",
        "  let destination = Arena();",
        "  const first = source.create(Item({ value: 20 }));",
        "  const last = source.create(Item({ value: 22 }));",
        "  const pending = Pair({ first, last });",
        "  const pendingPairs = Array<Pair>(pending);",
        "  const stored = destination.create(pendingPairs);",
        "  return i32(stored.length);",
        "}",
        "",
      ].join("\n"),
      expected: /only in the Arena that owns every embedded view/,
    },
    {
      name: "arena-stored-array-element-reuse",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct Pair { first: view Item; last: view Item; }",
        "function main(): i32 {",
        "  let arena = Arena();",
        "  const first = arena.create(Item({ value: 20 }));",
        "  const last = arena.create(Item({ value: 22 }));",
        "  const pending = Pair({ first, last });",
        "  const pendingPairs = Array<Pair>(pending);",
        "  return pending.first.value + i32(pendingPairs.length);",
        "}",
        "",
      ].join("\n"),
      expected: /(?:moved value "pending"|value "pending" was moved)/,
    },
    {
      name: "arena-stored-array-push-wrong-owner",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct Pair { first: view Item; last: view Item; }",
        "function main(): i32 {",
        "  let firstArena = Arena();",
        "  let secondArena = Arena();",
        "  const first = firstArena.create(Item({ value: 20 }));",
        "  const last = firstArena.create(Item({ value: 22 }));",
        "  let pendingPairs = Array<Pair>();",
        "  pendingPairs.push(Pair({ first, last }));",
        "  const otherFirst = secondArena.create(Item({ value: 1 }));",
        "  const otherLast = secondArena.create(Item({ value: 2 }));",
        "  pendingPairs.push(Pair({ first: otherFirst, last: otherLast }));",
        "  return i32(pendingPairs.length);",
        "}",
        "",
      ].join("\n"),
      expected: /already carries provenance from another Arena/,
    },
    {
      name: "arena-stored-array-conditional-first-push",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct Pair { first: view Item; last: view Item; }",
        "function main(): i32 {",
        "  let arena = Arena();",
        "  const first = arena.create(Item({ value: 20 }));",
        "  const last = arena.create(Item({ value: 22 }));",
        "  let pendingPairs = Array<Pair>();",
        "  if (true) pendingPairs.push(Pair({ first, last }));",
        "  return i32(pendingPairs.length);",
        "}",
        "",
      ].join("\n"),
      expected: /same Arena provenance on every continuing path/,
    },
    {
      name: "arena-stored-array-loop-first-push",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct Pair { first: view Item; last: view Item; }",
        "function main(): i32 {",
        "  let arena = Arena();",
        "  const first = arena.create(Item({ value: 20 }));",
        "  const last = arena.create(Item({ value: 22 }));",
        "  let pendingPairs = Array<Pair>();",
        "  while (pendingPairs.length == 0) {",
        "    pendingPairs.push(Pair({ first, last }));",
        "  }",
        "  return i32(pendingPairs.length);",
        "}",
        "",
      ].join("\n"),
      expected: /first push.*cannot occur in a loop/,
    },
    {
      name: "arena-stored-array-mixed-branch-owners",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct Pair { first: view Item; last: view Item; }",
        "function main(): i32 {",
        "  let firstArena = Arena();",
        "  let secondArena = Arena();",
        "  const first = firstArena.create(Item({ value: 20 }));",
        "  const second = secondArena.create(Item({ value: 22 }));",
        "  let pendingPairs = Array<Pair>();",
        "  if (true) {",
        "    pendingPairs.push(Pair({ first, last: first }));",
        "  } else {",
        "    pendingPairs.push(Pair({ first: second, last: second }));",
        "  }",
        "  return i32(pendingPairs.length);",
        "}",
        "",
      ].join("\n"),
      expected: /same Arena provenance on every continuing path/,
    },
    {
      name: "arena-stored-view-class",
      source: [
        "struct Item { value: i32; }",
        "class Holder { item: view Item; }",
        "function main(): i32 { return 0; }",
        "",
      ].join("\n"),
      expected: /ARC class fields cannot store owner-tied views/,
    },
    {
      name: "arena-stored-view-async",
      source: [
        "struct Item { value: i32; }",
        "struct Holder { item: view Item; }",
        "async function inspect(in holder: Holder): i32 { return holder.item.value; }",
        "function main(): i32 { return 0; }",
        "",
      ].join("\n"),
      expected: /view-bearing value can only enter a synchronous immutable in parameter/,
    },
    {
      name: "arena-stored-direct-view-enum",
      source: [
        "struct Item { value: i32; }",
        "enum MaybeItem { first view Item, second view Item, }",
        "function main(): i32 { return 0; }",
        "",
      ].join("\n"),
      expected: /view-bearing enum payload must be a named value struct/,
    },
    {
      name: "arena-stored-view-enum-mixed-join",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct Holder { item: view Item; }",
        "enum MaybeHolder { some Holder, none, }",
        "function main(): i32 {",
        "  let firstArena = Arena();",
        "  let secondArena = Arena();",
        "  const first = firstArena.create(Item({ value: 20 }));",
        "  const second = secondArena.create(Item({ value: 22 }));",
        "  const mixed = if (true) {",
        "    select MaybeHolder.some(Holder({ item: first }));",
        "  } else {",
        "    select MaybeHolder.some(Holder({ item: second }));",
        "  };",
        "  const stored = firstArena.create(mixed);",
        "  return 0;",
        "}",
        "",
      ].join("\n"),
      expected: /cannot join values from different Arena owners/,
    },
    {
      name: "arena-stored-view-enum-consuming-match",
      source: [
        "struct Item { value: i32; }",
        "struct Holder { item: view Item; }",
        "enum StoredHolder { first Holder, second Holder, }",
        "function inspect(in value: StoredHolder): i32 {",
        "  return match (value) {",
        "    first(holder) => holder.item.value;",
        "    second(holder) => holder.item.value;",
        "  };",
        "}",
        "function main(): i32 { return 0; }",
        "",
      ].join("\n"),
      expected: /view-bearing enum must be matched from proven storage with match \(in value\)/,
    },
    {
      name: "arena-stored-view-enum-wrong-region",
      source: [
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "struct Holder { item: view Item; }",
        "enum StoredHolder { first Holder, second Holder, }",
        "struct Node { holder: StoredHolder; }",
        "function main(): i32 {",
        "  let arena = Arena();",
        "  let other = Arena();",
        "  const item = arena.create(Item({ value: 42 }));",
        "  const holder = StoredHolder.first(Holder({ item }));",
        "  const pending = Node({ holder });",
        "  const stored = other.create(pending);",
        "  return stored.holder == stored.holder;",
        "}",
        "",
      ].join("\n"),
      expected: /only in the Arena that owns every embedded view/,
    },
    {
      name: "arena-stored-option-view-wrong-region",
      source: [
        'import { Arena } from "std/memory";',
        "struct Node { value: i32; next: Option<view Node>; }",
        "function main(): i32 {",
        "  let source = Arena();",
        "  let destination = Arena();",
        "  const tail = source.create(Node({",
        "    value: 22,",
        "    next: Option<view Node>.none,",
        "  }));",
        "  const pending = Node({",
        "    value: 20,",
        "    next: Option<view Node>.some(tail),",
        "  });",
        "  const head = destination.create(pending);",
        "  return head.value;",
        "}",
        "",
      ].join("\n"),
      expected: /only in the Arena that owns every embedded view/,
    },
    {
      name: "arena-stored-option-view-unproven",
      source: [
        "struct Node { value: i32; next: Option<view Node>; }",
        "function main(): i32 {",
        "  const local = Node({",
        "    value: 22,",
        "    next: Option<view Node>.none,",
        "  });",
        "  const pending = Node({",
        "    value: 20,",
        "    next: Option<view Node>.some(local),",
        "  });",
        "  return pending.value;",
        "}",
        "",
      ].join("\n"),
      expected: /proven borrowed storage/,
    },
    {
      name: "arena-stored-set-empty",
      source: [
        'import { Set } from "std/collections";',
        'import { Hashable, Hasher } from "std/hash";',
        "struct Item { value: i32; }",
        "readonly struct ItemKey implements Hashable {",
        "  item: view Item;",
        "  function equals(in other: ItemKey): boolean {",
        "    const left = this.item;",
        "    const right = other.item;",
        "    return left.value == right.value;",
        "  }",
        "  function hash(inout hasher: Hasher): void {",
        "    const item = this.item;",
        "    hasher.add(item.value);",
        "  }",
        "}",
        "function main(): i32 {",
        "  const keys = Set<ItemKey>();",
        "  return 0;",
        "}",
        "",
      ].join("\n"),
      expected: /empty view-bearing Set must use let/,
    },
    {
      name: "arena-stored-set-mixed",
      source: [
        'import { Set } from "std/collections";',
        'import { Hashable, Hasher } from "std/hash";',
        'import { Arena } from "std/memory";',
        "struct Item { value: i32; }",
        "readonly struct ItemKey implements Hashable {",
        "  item: view Item;",
        "  function equals(in other: ItemKey): boolean {",
        "    const left = this.item;",
        "    const right = other.item;",
        "    return left.value == right.value;",
        "  }",
        "  function hash(inout hasher: Hasher): void {",
        "    const item = this.item;",
        "    hasher.add(item.value);",
        "  }",
        "}",
        "function main(): i32 {",
        "  let firstArena = Arena();",
        "  let secondArena = Arena();",
        "  const first = firstArena.create(Item({ value: 20 }));",
        "  const second = secondArena.create(Item({ value: 22 }));",
        "  let keys = Set<ItemKey>();",
        "  keys.add(ItemKey({ item: first }));",
        "  keys.add(ItemKey({ item: second }));",
        "  return 0;",
        "}",
        "",
      ].join("\n"),
      expected: /already carries provenance from another Arena/,
    },
    {
      name: "arena-stored-set-conditional-first-add",
      source: readFileSync(
        resolve(projectRoot, "tests/fixtures/self-host-emit-arena-set.zs"),
        "utf8",
      ).replace(
        "keys.add(CoordinateKey({ coordinate: first }));",
        "if (true) keys.add(CoordinateKey({ coordinate: first }));",
      ),
      expected: /same Arena provenance on every continuing path/,
    },
    {
      name: "arena-stored-set-loop-first-add",
      source: readFileSync(
        resolve(projectRoot, "tests/fixtures/self-host-emit-arena-set.zs"),
        "utf8",
      ).replace(
        "keys.add(CoordinateKey({ coordinate: first }));",
        "while (false) { keys.add(CoordinateKey({ coordinate: first })); }",
      ),
      expected: /first add.*cannot occur in a loop/,
    },
  ] as const;
  for (const invalidCase of invalidCases) {
    const invalidInput = resolve(directory, `${invalidCase.name}.zs`);
    writeFileSync(invalidInput, invalidCase.source);
    const invalidEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", invalidInput],
      { encoding: "utf8" },
    );
    assert.equal(
      invalidEmission.status,
      1,
      `${invalidCase.name}\n${invalidEmission.stderr}`,
    );
    assert.match(invalidEmission.stderr, invalidCase.expected);
  }

  const importedClassModule = resolve(directory, "arena-session.zs");
  writeFileSync(
    importedClassModule,
    "export class Session { id: i32; }\n",
  );
  const importedClassRoot = resolve(directory, "arena-imported-class.zs");
  writeFileSync(
    importedClassRoot,
    [
      'import { Arena } from "std/memory";',
      'import { Session } from "./arena-session.zs";',
      "function main(): i32 {",
      "  let arena = Arena();",
      "  const session = arena.create(new Session({ id: 42 }));",
      "  return session.id;",
      "}",
      "",
    ].join("\n"),
  );
  const importedClassEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", importedClassRoot],
    { encoding: "utf8" },
  );
  assert.equal(importedClassEmission.status, 1);
  assert.match(
    importedClassEmission.stderr,
    /Arena\.create does not directly root reference-identity objects/,
  );

  rmSync(directory, { recursive: true, force: true });
});

test("emits and runs a standalone native Z driver with arguments and checked file I/O", () => {
  const input = resolve(
    projectRoot,
    "tests/fixtures/self-host-native-driver.zs",
  );
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /int32_t main\(int argc, char \*\*argv\);/);
  assert.match(emission.stdout, /z_stage1_process_args\(\)/);
  assert.match(emission.stdout, /z_stage1_fs_exists\(/);
  assert.match(emission.stdout, /z_stage1_fs_read_text\(/);

  const directory = mkdtempSync("/tmp/z-self-host-native-driver-");
  const executable = resolve(directory, "driver");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);

  const noArguments = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(noArguments.status, 2, noArguments.stderr);
  const existing = spawnSync(executable, [input], { encoding: "utf8" });
  assert.equal(existing.status, 0, existing.stderr);
  const missing = spawnSync(
    executable,
    [resolve(directory, "missing.zs")],
    { encoding: "utf8" },
  );
  assert.equal(missing.status, 1, missing.stderr);
  const invalidUtf8 = resolve(directory, "invalid-utf8.zs");
  writeFileSync(invalidUtf8, Buffer.from([0xc3, 0x28]));
  const invalid = spawnSync(executable, [invalidUtf8], { encoding: "utf8" });
  assert.equal(invalid.status, 1, invalid.stderr);
}, 15_000);

test("runs the source stager through native file, process, and console runtimes", () => {
  const input = resolve(
    projectRoot,
    "examples/applications/source-stager/main.zs",
  );
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", input],
    { encoding: "utf8" },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /z_stage1_fs_write_text\(/);
  assert.match(emission.stdout, /z_stage1_process_run\(/);
  assert.match(emission.stdout, /z_stage1_console_log\(/);

  const directory = mkdtempSync("/tmp/z-self-host-source-stager-");
  const executable = resolve(directory, "source-stager");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  mkdirSync(resolve(directory, ".z-cache"));
  const source = resolve(
    projectRoot,
    "tests/fixtures/self-host-parser-input.zs",
  );
  const execution = spawnSync(
    executable,
    [source],
    { cwd: directory, encoding: "utf8" },
  );
  assert.equal(execution.status, 0, execution.stderr);
  assert.match(execution.stdout, /Apple clang version|clang version/);
  assert.match(execution.stdout, /staged .*self-host-parser-input\.zs.*clang exited 0/);
  assert.equal(
    readFileSync(resolve(directory, ".z-cache/self-host-input.zs"), "utf8"),
    readFileSync(source, "utf8"),
  );
}, 15_000);

test("runs Stage 0 and the native compiler against the same executable corpus", () => {
  const directory = mkdtempSync("/tmp/z-stage0-native-differential-");

  for (let index = 0; index < selfHostExecutableDifferentialCorpus.length; index += 1) {
    const testCase = selfHostExecutableDifferentialCorpus[index]!;
    const input = resolve(projectRoot, testCase.entry);
    const source = readFileSync(input, "utf8");
    const stage0 = compileToNative(source, input);
    assert.equal(
      stage0.language,
      "c",
      `${testCase.entry} left the portable native differential tier`,
    );

    const nativeEmission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", input],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(
      nativeEmission.status,
      0,
      `${testCase.entry}\n${nativeEmission.stderr}`,
    );

    const stage0Executable = resolve(directory, `stage0-${index}`);
    const nativeExecutable = resolve(directory, `native-${index}`);
    const stage0Compilation = spawnSync(
      "clang",
      [
        "-x", "c", "-std=c11", "-O2", "-DNDEBUG",
        "-Wall", "-Wextra", "-Werror", "-pthread", "-", "-o", stage0Executable,
      ],
      { encoding: "utf8", input: stage0.source },
    );
    assert.equal(
      stage0Compilation.status,
      0,
      `${testCase.entry} Stage-0 C\n${stage0Compilation.stderr}`,
    );
    const nativeCompilation = spawnSync(
      "clang",
      [
        "-x", "c", "-std=c11", "-O2", "-DNDEBUG",
        "-Wall", "-Wextra", "-Werror", "-pthread", "-", "-o", nativeExecutable,
      ],
      { encoding: "utf8", input: nativeEmission.stdout },
    );
    assert.equal(
      nativeCompilation.status,
      0,
      `${testCase.entry} native C\n${nativeCompilation.stderr}`,
    );

    const programArguments = [...(testCase.arguments ?? [])];
    const stage0Run = spawnSync(
      stage0Executable,
      programArguments,
      { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" },
    );
    const nativeRun = spawnSync(
      nativeExecutable,
      programArguments,
      { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" },
    );
    assert.notEqual(stage0Run.status, null, `${testCase.entry} Stage-0 runtime did not exit: ${stage0Run.error ?? stage0Run.signal}`);
    assert.notEqual(nativeRun.status, null, `${testCase.entry} native runtime did not exit: ${nativeRun.error ?? nativeRun.signal}`);
    assert.equal(
      nativeRun.status,
      stage0Run.status,
      `${testCase.entry} returned different exit statuses`,
    );
    assert.equal(
      nativeRun.stdout,
      stage0Run.stdout,
      `${testCase.entry} produced different stdout`,
    );
    assert.equal(
      nativeRun.stderr,
      stage0Run.stderr,
      `${testCase.entry} produced different stderr`,
    );
    if (testCase.expectedStatus !== undefined) {
      assert.equal(
        stage0Run.status,
        testCase.expectedStatus,
        `${testCase.entry} returned an unexpected exit status`,
      );
    }
    if (testCase.expectedStdout !== undefined) {
      assert.equal(
        stage0Run.stdout,
        testCase.expectedStdout,
        `${testCase.entry} produced unexpected stdout`,
      );
    }
  }
}, 150_000);

test("bootstraps a fixed-point native z executable for local use", () => {
  const directory = mkdtempSync("/tmp/z-native-bootstrap-");
  const executable = resolve(
    directory,
    process.platform === "win32" ? "z.exe" : "z",
  );
  const bootstrap = spawnSync(
    process.execPath,
    [resolve(projectRoot, "scripts/bootstrap-native.ts"), executable],
    {
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
    },
  );
  assert.equal(bootstrap.status, 0, bootstrap.stderr);
  assert.match(
    bootstrap.stdout,
    /bootstrapped fixed-point native z \(\d+ C bytes\)/,
  );
  assert.equal(bootstrap.stdout.trimEnd().split("\n").at(-1), executable);
  assert.equal(existsSync(executable), true);
  assert.equal(existsSync(`${executable}.c`), true);
  assert.equal(existsSync(`${executable}.pending`), false);
  assert.equal(existsSync(`${executable}.c.pending`), false);
  assert.equal(existsSync(resolve(directory, "stdlib/json.zs")), true);
  const foreignAdapter = resolve(
    directory,
    process.platform === "win32"
      ? "z-foreign-adapter.exe"
      : "z-foreign-adapter",
  );
  assert.equal(existsSync(foreignAdapter), true);
  exerciseModuleHeaderBuilds([executable], true);

  const typedScalarConstant = spawnSync(
    executable,
    ["run", resolve(projectRoot, "tests/fixtures/typed-scalar-constant.zs")],
    { encoding: "utf8" },
  );
  assert.equal(typedScalarConstant.status, 0, typedScalarConstant.stderr);

  if (process.platform === "darwin") {
    const subclassAvailabilitySource = resolve(directory, "subclass-availability.zs");
    const subclassAvailabilityManifest = resolve(directory, "z.json");
    writeFileSync(subclassAvailabilitySource, `
      import native from "objc-subclass-availability.h";
      import { thread } from "std/thread";

      @thread(main)
      class Future extends native.ZWireFuture {
        constructor(value: i32) { super.initWithValue(value); }
      }
      function main(): i32 { return 0; }
    `);
    for (const minimumVersion of ["13.0", "14.0"]) {
      writeFileSync(subclassAvailabilityManifest, JSON.stringify({ target: {
        name: "subclass-availability", kind: "executable", entry: "subclass-availability.zs", platform: "macos", minimumVersion,
        includeDirectories: [resolve(projectRoot, "tests/fixtures")],
      } }));
      const checked = spawnSync(executable, ["check", subclassAvailabilitySource], { encoding: "utf8", timeout: 30_000 });
      assert.equal(checked.status, minimumVersion === "13.0" ? 1 : 0, checked.stdout + checked.stderr);
      if (minimumVersion === "13.0") {
        assert.match(checked.stderr, /Z0802/);
        assert.match(checked.stderr, /ZWireFuture.*requires macos 14.0/);
      }
    }
    rmSync(subclassAvailabilityManifest);
    const borrowedObjCString = spawnSync(
      executable,
      ["run", resolve(projectRoot, "tests/fixtures/objc-borrow-method.zs")],
      { encoding: "utf8" },
    );
    assert.equal(
      borrowedObjCString.status,
      0,
      borrowedObjCString.stderr,
    );
  }

  const version = spawnSync(executable, ["version"], { encoding: "utf8" });
  assert.equal(version.status, 0, version.stderr);
  const stage0Version = spawnSync(process.execPath, [cli, "version"], {
    encoding: "utf8",
  });
  assert.equal(stage0Version.status, 0, stage0Version.stderr);
  assert.equal(version.stdout, stage0Version.stdout);

  const metadata = spawnSync(
    executable,
    [
      "metadata",
      resolve(projectRoot, "tests/fixtures/self-host-program-metadata.zs"),
    ],
    { encoding: "utf8" },
  );
  assert.equal(metadata.status, 0, metadata.stderr);
  const decodedMetadata = JSON.parse(metadata.stdout);
  assert.equal(decodedMetadata.schemaVersion, 1);
  assert.deepEqual(
    decodedMetadata.modules[0].symbols.map((symbol: { name: string }) => symbol.name),
    ["MetadataSource", "MetadataService", "MetadataHandlers", "attach", "register"],
  );
  const metadataSource = decodedMetadata.modules[0].symbols.find(
    (symbol: { name: string }) => symbol.name === "MetadataSource",
  );
  assert.deepEqual(metadataSource.typeSignature.typeParameters, ["T"]);
  const metadataService = decodedMetadata.modules[0].symbols.find(
    (symbol: { name: string }) => symbol.name === "MetadataService",
  );
  assert.equal(
    metadataService.typeSignature.methods[0].signature.executorAffinity,
    "thread.main",
  );
  // Types read as source spells them, with the thread in front.
  const metadataHandlers = decodedMetadata.modules[0].symbols.find(
    (symbol: { name: string }) => symbol.name === "MetadataHandlers",
  );
  assert.deepEqual(
    metadataHandlers.typeSignature.fields.map((field: { typeName: string }) => field.typeName),
    ["@thread(main) () => String", "Option<@thread(main) () => i32>"],
  );
  const metadataAttach = decodedMetadata.modules[0].symbols.find(
    (symbol: { name: string }) => symbol.name === "attach",
  );
  assert.deepEqual(metadataAttach.functionSignature.parameterTypes, ["@thread(main) (value: i32) => void"]);
  const stage0Metadata = spawnSync(
    process.execPath,
    [
      cli,
      "metadata",
      resolve(projectRoot, "tests/fixtures/self-host-program-metadata.zs"),
    ],
    { encoding: "utf8" },
  );
  assert.equal(stage0Metadata.status, 0, stage0Metadata.stderr);
  // A call entry's `end` (just past its closing parenthesis) and the
  // `structLiterals` list are native only: Stage 0 is frozen. Everything else
  // matches.
  const withoutEnds = (document: unknown) =>
    JSON.parse(JSON.stringify(document, (key, value) => key === "end" || key === "structLiterals" ? undefined : value));
  assert.deepEqual(withoutEnds(decodedMetadata), JSON.parse(stage0Metadata.stdout));
  const registerMetadata = decodedMetadata.modules[0].calls.find(
    (call: { target: { name: string } }) => call.target.name === "register",
  );
  assert.deepEqual(registerMetadata.arguments, [
    { kind: "string", type: "String", value: "notes" },
    { kind: "other", type: "MetadataService" },
  ]);
  const metadataFixtureSource = readFileSync(resolve(projectRoot, "tests/fixtures/self-host-program-metadata.zs"), "utf8");
  assert.equal(metadataFixtureSource.slice(registerMetadata.offset, registerMetadata.end), '("notes", MetadataService())');

  const constructorFixture = resolve(
    projectRoot,
    "tests/fixtures/self-host-program-metadata-constructor.zs",
  );
  const constructorMetadata = spawnSync(
    executable,
    ["metadata", constructorFixture],
    { encoding: "utf8" },
  );
  assert.equal(constructorMetadata.status, 0, constructorMetadata.stderr);
  const decodedConstructorMetadata = JSON.parse(constructorMetadata.stdout);
  const constructorCall = decodedConstructorMetadata.modules[0].calls.find(
    (call: { target: { kind: string } }) => call.target.kind === "constructor",
  );
  assert.deepEqual(constructorCall.target, {
    module: constructorFixture,
    symbol: "Application",
    kind: "constructor",
    name: "Application.constructor",
  });
  assert.deepEqual(constructorCall.arguments, [{
    kind: "string",
    type: "String",
    value: "Notes",
  }]);
  const stage0ConstructorMetadata = spawnSync(
    process.execPath,
    [cli, "metadata", constructorFixture],
    { encoding: "utf8" },
  );
  assert.equal(
    stage0ConstructorMetadata.status,
    0,
    stage0ConstructorMetadata.stderr,
  );
  assert.deepEqual(
    withoutEnds(decodedConstructorMetadata),
    JSON.parse(stage0ConstructorMetadata.stdout),
  );
  assert.equal(readFileSync(constructorFixture, "utf8").slice(constructorCall.offset, constructorCall.end), 'new Application("Notes")');

  const aliasConstructorFixture = resolve(
    projectRoot,
    "tests/fixtures/self-host-program-metadata-alias-constructor.zs",
  );
  const aliasConstructorMetadata = spawnSync(
    executable,
    ["metadata", aliasConstructorFixture],
    { encoding: "utf8" },
  );
  assert.equal(aliasConstructorMetadata.status, 0, aliasConstructorMetadata.stderr);
  const decodedAliasConstructorMetadata = JSON.parse(aliasConstructorMetadata.stdout);
  const aliasGetCall = decodedAliasConstructorMetadata.modules[0].calls.find(
    (call: { target: { name: string } }) => call.target.name === "Registry.get",
  );
  assert.deepEqual(aliasGetCall.typeArguments, ["Command", "Message"]);
  assert.deepEqual(aliasGetCall.parameterTypes, ["Protocol<Command, Message>"]);
  assert.deepEqual(aliasGetCall.arguments, [{
    kind: "other",
    type: "Protocol<Command, Message>",
  }]);
  const stage0AliasConstructorMetadata = spawnSync(
    process.execPath,
    [cli, "metadata", aliasConstructorFixture],
    { encoding: "utf8" },
  );
  assert.equal(
    stage0AliasConstructorMetadata.status,
    0,
    stage0AliasConstructorMetadata.stderr,
  );
  assert.deepEqual(
    withoutEnds(decodedAliasConstructorMetadata),
    JSON.parse(stage0AliasConstructorMetadata.stdout),
  );

  const checking = spawnSync(
    executable,
    ["check", resolve(projectRoot, "tests/fixtures/self-host-emit-input.zs")],
    { encoding: "utf8" },
  );
  assert.equal(checking.status, 0, checking.stderr);
  assert.match(checking.stdout, /checked 1 Z modules/);

  if (process.platform === "darwin") {
    const protocolAdapter = resolve(
      projectRoot,
      "examples/interop/objc/protocol-adapter.zs",
    );
    const protocolChecking = spawnSync(
      executable,
      ["check", protocolAdapter],
      { encoding: "utf8" },
    );
    assert.equal(protocolChecking.status, 0, protocolChecking.stderr);
    const protocolOutput = resolve(directory, "protocol-adapter.m");
    const protocolEmission = spawnSync(
      executable,
      ["emit", protocolAdapter, protocolOutput],
      { encoding: "utf8" },
    );
    assert.equal(protocolEmission.status, 0, protocolEmission.stderr);
    const protocolSource = readFileSync(protocolOutput, "utf8");
    assert.match(protocolSource, /__strong id<WKURLSchemeHandler> adapter;/);
    assert.match(
      protocolSource,
      /id<WKURLSchemeTask> task/,
    );
    assert.match(
      protocolSource,
      /\[NSArray arrayWithObject:\s*task\]/,
    );
    assert.match(
      protocolSource,
      /int32_t _z_init_id, id<WKURLSchemeHandler> _z_init_adapter/,
    );
    assert.match(
      protocolSource,
      /z_stage1_objc_adapt_[0-9_]+\(handler\)/,
    );

    const projectedBorrowFixture = resolve(
      projectRoot,
      "tests/fixtures/objc-projected-borrow.zs",
    );
    const projectedBorrowRun = spawnSync(executable, ["run", projectedBorrowFixture], {
      encoding: "utf8", timeout: 60_000,
    });
    assert.equal(projectedBorrowRun.status, 0, projectedBorrowRun.stderr);
    assert.equal(projectedBorrowRun.stdout.split("\n").filter((line) => line.startsWith("released ")).join("\n"),
      "released 4\nreleased 4");

    const objectiveCStringFixture = resolve(
      projectRoot,
      "tests/fixtures/objc-strings.zs",
    );
    const objectiveCStringRun = spawnSync(
      executable,
      ["run", objectiveCStringFixture],
      { encoding: "utf8" },
    );
    assert.equal(objectiveCStringRun.status, 0, objectiveCStringRun.stderr);
    assert.equal(
      objectiveCStringRun.stdout.split("\n").slice(1).join("\n"),
      "round trip=answer=42\n"
        + "property=answer=42\n"
        + "scheme=https\n"
        + "nullable=answer=42\n"
        + "narrowed=yes\n"
        + "embedded=a\0b\n",
    );
    const objectiveCStringOutput = resolve(directory, "objc-strings.m");
    const objectiveCStringEmission = spawnSync(
      executable,
      ["emit", objectiveCStringFixture, objectiveCStringOutput],
      { encoding: "utf8" },
    );
    assert.equal(
      objectiveCStringEmission.status,
      0,
      objectiveCStringEmission.stderr,
    );
    const objectiveCStringSource = readFileSync(
      objectiveCStringOutput,
      "utf8",
    );
    assert.match(objectiveCStringSource, /isEqualToString:/);
    assert.doesNotMatch(objectiveCStringSource, /\.isEqualToString\(/);
    assert.match(objectiveCStringSource, /NSLocalizedDescriptionKey/);
    assert.doesNotMatch(
      objectiveCStringSource,
      /Foundation\.NSLocalizedDescriptionKey/,
    );
  }

  const contextualOptionChecking = spawnSync(
    executable,
    ["check", resolve(projectRoot, "tests/fixtures/self-host-emit-option.zs")],
    { encoding: "utf8" },
  );
  assert.equal(
    contextualOptionChecking.status,
    0,
    contextualOptionChecking.stderr,
  );
  assert.match(contextualOptionChecking.stdout, /checked 1 Z modules/);

  const jsonRun = spawnSync(
    executable,
    ["run", resolve(projectRoot, "tests/fixtures/std-json-smoke.zs")],
    { encoding: "utf8" },
  );
  assert.equal(jsonRun.status, 0, jsonRun.stderr);

  // A non-tail placed call in a worker frame hops to main.
  const nonTailChecking = spawnSync(
    executable,
    [
      "check",
      resolve(
        projectRoot,
        "tests/fixtures/self-host-emit-thread-main-nontail-suspension.zs",
      ),
    ],
    { encoding: "utf8" },
  );
  assert.equal(nonTailChecking.status, 0, nonTailChecking.stderr);

  const nativeTests = spawnSync(
    executable,
    [
      "test",
      resolve(projectRoot, "tests/fixtures/native-test-project/main.zs"),
    ],
    { encoding: "utf8" },
  );
  assert.equal(nativeTests.status, 0, nativeTests.stderr);
  assert.equal(
    nativeTests.stdout,
    "running 2 tests\n"
      + "test imported module tests are discovered ... ok\n"
      + "test entry module expectations run ... ok\n"
      + "test result: ok. 2 passed; 0 failed\n",
  );

  for (const name of [
    "numeric-expression-context", "numeric-conditional-operands", "integer-shift-widths",
    "borrowed-capture-retention", "indexed-owned-replacement",
  ]) {
    const result = spawnSync(executable, ["run", resolve(projectRoot, `tests/fixtures/${name}.zs`)], {
      encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL",
    });
    assert.equal(result.status, 0, result.stderr);
  }
  const invalidNumericFile = resolve(directory, "invalid-numeric-context.zs");
  for (const body of [
    "const value: u8 = true ? 256 : 0;",
    "const value: u64 = 1 << 64;",
    "const value: u64 = 0xFFFF_FFFF_FFFF_FFFF << 1;",
    "const typed: i32 = 7; const value: u64 = true ? typed : 0;",
    "const typed: i32 = 7; const value: u64 = typed << 1;",
    "const value: Small = 256;",
    "const index: usize = 1; const value = index + (true ? -1 : 0);",
    "const index: usize = 1; const typed: i32 = 2; const value = index + (true ? typed : 0);",
  ]) {
    writeFileSync(invalidNumericFile, `type Small = u8; function main(): i32 { ${body} return 0; }`);
    const result = spawnSync(executable, ["check", invalidNumericFile], {
      encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL",
    });
    assert.notEqual(result.status, 0, body);
    assert.match(result.stderr, /invalid-numeric-context\.zs:\d+:\d+: error/);
    assert.doesNotMatch(result.stderr, /internal compiler error|\.c:\d+|\[-W/);
  }

  for (const [name, status] of [["test-numeric-context", 0], ["test-numeric-context-failure", 1]] as const) {
    const result = spawnSync(executable, ["test", resolve(projectRoot, `tests/fixtures/${name}.zs`)], {
      encoding: "utf8", timeout: 30_000,
    });
    assert.equal(result.status, status, result.stderr);
    if (status === 1) {
      assert.match(result.stdout, /expected 0 to equal 18446744073709551615/);
      assert.match(result.stdout, /expected 18446744073709551615 to equal 0/);
      assert.match(result.stdout, /expected 0 to equal -9223372036854775808/);
    }
  }

  const invalidExpectationFile = resolve(directory, "invalid-expectation.zs");
  for (const body of [
    "const value: u8 = 1; expect(value).toEqual(256);",
    "const value: u8 = 1; expect(256).toEqual(value);",
    "const value: u32 = 1; expect(value).toEqual(-1);",
    "const value: u32 = 1; expect(-1).toEqual(value);",
    "const value: u32 = 1; const other: i32 = 1; expect(value).toEqual(other);",
    "const value: u32 = 1; const other: i32 = 1; expect(other).toEqual(value);",
  ]) {
    writeFileSync(invalidExpectationFile, `import { expect } from "std/test"; test "invalid comparison" { ${body} }`);
    const result = spawnSync(executable, ["test", invalidExpectationFile], { encoding: "utf8", timeout: 30_000 });
    assert.notEqual(result.status, 0, body);
    assert.match(result.stderr, /invalid-expectation\.zs:\d+:\d+: error/);
    assert.doesNotMatch(result.stderr, /internal compiler error|\.c:\d+|\[-W/);
  }

  const failingNativeTests = spawnSync(
    executable,
    [
      "test",
      resolve(projectRoot, "tests/fixtures/native-test-expectations.zs"),
    ],
    { encoding: "utf8" },
  );
  assert.equal(failingNativeTests.status, 1);
  assert.match(failingNativeTests.stdout, /^running 4 tests/m);
  assert.match(
    failingNativeTests.stdout,
    /test native parser sees expectations \.\.\. ok/,
  );
  assert.match(
    failingNativeTests.stdout,
    /test native runner reports expectation failures \.\.\. FAILED/,
  );
  assert.match(
    failingNativeTests.stdout,
    /native-test-expectations\.zs:\d+:\d+: expected 41 to equal 42/,
  );
  assert.match(
    failingNativeTests.stdout,
    /test native parser sees explicit failure \.\.\. FAILED\ndeliberate fixture failure/,
  );
  assert.match(
    failingNativeTests.stdout,
    /test native runner continues after failure \.\.\. ok/,
  );
  assert.match(
    failingNativeTests.stdout,
    /test result: FAILED\. 2 passed; 2 failed/,
  );

  // A String a call or a template makes for an expectation is held by the
  // statement: made in order, compared, and destroyed on either path (it
  // leaked), and so is a temporary an operand lends to a call of its own
  // (it was never declared). Stage 0 asks for a binding first, so the
  // output is recorded.
  const ownedOperandTests = spawnSync(
    executable,
    ["test", resolve(projectRoot, "tests/fixtures/native-test-owned-operands.zs")],
    { encoding: "utf8" },
  );
  assert.equal(ownedOperandTests.status, 1, ownedOperandTests.stderr);
  assert.equal(ownedOperandTests.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, "").replace(/^.*(?=native-test-owned-operands\.zs:)/m, ""), [
    "running 7 tests",
    "test a call result against a literal ... made 3", "ok",
    "test a local against a call result ... made 8", "made 8", "ok",
    "test a template against a call result ... made 4", "ok",
    "test two call results that differ ... made 1", "made 2", "FAILED",
    "native-test-owned-operands.zs:27:3: expected label-1 to equal label-2",
    "test the runner continues ... made 5", "ok",
    "test an operand that lends a literal ... ok",
    "test an operand that lends a template ... ok",
    "test result: FAILED. 6 passed; 1 failed", "",
  ].join("\n"));

  // A `@thread(main)` test is main-thread code, so it may use main-thread
  // classes, functions, and callables; a test without it may not. Stage 0 is
  // frozen and does not parse it.
  const mainThreadTests = spawnSync(
    executable,
    ["test", resolve(projectRoot, "tests/fixtures/native-main-thread-tests.zs")],
    { encoding: "utf8" },
  );
  assert.equal(mainThreadTests.status, 1, mainThreadTests.stderr);
  assert.equal(mainThreadTests.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, "").replace(/^.*(?=native-main-thread-tests\.zs:)/m, ""), [
    "running 3 tests",
    "test a main-thread class in a test ... ok",
    "test an ordinary test beside it ... ok",
    "test a failing main-thread test ... FAILED",
    "native-main-thread-tests.zs:32:3: expected main to equal other",
    "test result: FAILED. 2 passed; 1 failed", "",
  ].join("\n"));
  const mainThreadTestFile = resolve(directory, "main-thread-test.zs");
  for (const [attribute, message] of [
    ["", "10:20: error[Z0711]: function \"hello\" requires thread.main executor context"],
    ["@thread(any)", "8:1: error: a test can only run on the main thread: `@thread(main)`"],
  ]) {
    writeFileSync(mainThreadTestFile, [
      "import { expect } from \"std/test\";",
      "",
      "@thread(main)",
      "function hello(): String {",
      "  return \"main\";",
      "}",
      "",
      attribute,
      'test "main" {',
      "  const got = hello();",
      "  expect(got).toEqual(\"main\");",
      "}",
      "",
    ].join("\n"));
    const result = spawnSync(executable, ["test", mainThreadTestFile], { encoding: "utf8", timeout: 30_000 });
    assert.equal(result.status, 1, attribute);
    assert.ok(result.stderr.includes(`${mainThreadTestFile}:${message}`), result.stderr);
  }
  // Beside a header import: the foreign adapter reads the module's imports
  // only, so the rest may use syntax Stage 0 does not parse.
  writeFileSync(resolve(directory, "answer.h"), "#define Z_ANSWER 42\n");
  const headerTestFile = resolve(directory, "main-thread-header-test.zs");
  writeFileSync(headerTestFile, [
    "import { expect } from \"std/test\";",
    "import { thread } from \"std/thread\";",
    "import answers from \"./answer.h\";",
    "",
    "@thread(main)",
    "test \"beside a header\" {",
    "  const answer: i32 = answers.Z_ANSWER;",
    "  expect(answer).toEqual(42);",
    "}",
    "",
  ].join("\n"));
  const headerTests = spawnSync(executable, ["test", headerTestFile], { encoding: "utf8", timeout: 60_000 });
  assert.equal(headerTests.status, 0, headerTests.stderr);
  assert.match(headerTests.stdout, /test beside a header \.\.\. ok/);

  const noNativeTests = spawnSync(
    executable,
    ["test", resolve(projectRoot, "tests/fixtures/self-host-emit-input.zs")],
    { encoding: "utf8" },
  );
  assert.equal(noNativeTests.status, 1);
  assert.match(
    noNativeTests.stderr,
    /no tests were found in this module or its imports/,
  );

  const usage = spawnSync(executable, [], { encoding: "utf8" });
  assert.equal(usage.status, 2);
  assert.match(usage.stderr, /^usage: z /);

  const adapterUsage = spawnSync(foreignAdapter, [], { encoding: "utf8" });
  assert.equal(adapterUsage.status, 2);
  assert.match(adapterUsage.stderr, /^usage: z-foreign-adapter /);

  const foreignProject = resolve(directory, "foreign-project");
  mkdirSync(foreignProject);
  const foreignSource = resolve(foreignProject, "main.zs");
  writeFileSync(
    foreignSource,
    readFileSync(
      resolve(
        projectRoot,
        "tests/fixtures/self-host-foreign-call-input.zs",
      ),
      "utf8",
    ),
  );
  writeFileSync(
    resolve(foreignProject, "foreign-functions-only.h"),
    readFileSync(
      resolve(projectRoot, "tests/fixtures/foreign-functions-only.h"),
      "utf8",
    ),
  );
  writeFileSync(
    resolve(foreignProject, "foreign-functions-only.h.zd"),
    readFileSync(
      resolve(projectRoot, "tests/fixtures/foreign-functions-only.h.zd"),
      "utf8",
    ),
  );
  writeFileSync(
    resolve(foreignProject, "z.json"),
    JSON.stringify({
      target: {
        name: "foreign-project",
        entry: "main.zs",
        includeDirectories: ["."],
      },
    }),
  );
  const foreignChecking = spawnSync(
    executable,
    ["check", foreignSource],
    {
      encoding: "utf8",
      env: {
        ...process.env,
        PATH: "/usr/bin:/bin",
      },
    },
  );
  assert.equal(foreignChecking.status, 0, foreignChecking.stderr);
  assert.match(foreignChecking.stdout, /checked 1 Z modules/);
  assert.equal(
    readdirSync(resolve(foreignProject, ".z-cache/foreign"))
      .some((entry) => entry.endsWith(".zfdcl")),
    true,
  );

  if (process.platform === "darwin") {
    const sdk = spawnSync(
      "xcrun",
      ["--sdk", "macosx", "--show-sdk-path"],
      { encoding: "utf8" },
    );
    assert.equal(sdk.status, 0, sdk.stderr);
    const objcProject = resolve(directory, "objc-project");
    const objcLibraries = resolve(directory, "objc-libraries");
    mkdirSync(objcProject);
    mkdirSync(objcLibraries);
    const foundationStub = resolve(
      sdk.stdout.trim(),
      "System/Library/Frameworks/Foundation.framework/Foundation.tbd",
    );
    const foundationLink = spawnSync(
      "ln",
      ["-s", foundationStub, resolve(objcLibraries, "libFoundation.tbd")],
      { encoding: "utf8" },
    );
    assert.equal(foundationLink.status, 0, foundationLink.stderr);
    writeFileSync(
      resolve(objcProject, "NativeOwner.h"),
      [
        "typedef signed char BOOL;",
        "typedef struct objc_class *Class;",
        "#define nil ((id)0)",
        "#define NSUTF8StringEncoding 4UL",
        "",
        "typedef enum __attribute__((flag_enum)) NativeOptions : unsigned int {",
        "  NativeOptionFirst = 1,",
        "  NativeOptionSecond = 2",
        "} NativeOptions;",
        "",
        "typedef struct NativeRect {",
        "  int value;",
        "} NativeRect;",
        "typedef NativeRect NativeRectAlias;",
        "NativeRect native_make_rect(void) {",
        "  return (NativeRect){ .value = 42 };",
        "}",
        "int native_read_rect_alias(NativeRectAlias value) {",
        "  return value.value;",
        "}",
        "",
        "__attribute__((objc_root_class))",
        "@interface NSObject",
        "+ (instancetype)alloc;",
        "- (instancetype)init;",
        "+ (Class)class;",
        "- (BOOL)isKindOfClass:(Class)aClass;",
        "@end",
        "",
        "@interface NSString : NSObject",
        "- (instancetype)initWithBytes:(const void *)bytes",
        "                       length:(unsigned long)length",
        "                     encoding:(unsigned long)encoding;",
        "- (unsigned long)lengthOfBytesUsingEncoding:(unsigned long)encoding;",
        "- (const char *)UTF8String;",
        "@end",
        "",
        "@interface NativeBase : NSObject",
        "@property(nonatomic, readonly) int baseValue;",
        "@end",
        "",
        "@interface NativeOwner : NativeBase",
        "+ (instancetype)sharedOwner;",
        "@property(class, nonatomic, readonly) NativeOwner *currentOwner;",
        "@property(nonatomic, readonly, getter=answer) int value;",
        "@property(nonatomic) int writableValue;",
        "@property(nonatomic) NativeBase *writableBase;",
        "@property(nonatomic, readonly) NativeBase *base;",
        "@property(nonatomic, readonly) id body;",
        "@property(nonatomic, readonly) NSString *text;",
        "@property(nonatomic, copy) NSString *title;",
        "@end",
        "",
        "@implementation NativeBase",
        "- (int)baseValue {",
        "  return 40;",
        "}",
        "@end",
        "",
        "@implementation NativeOwner",
        "+ (instancetype)sharedOwner {",
        "  return [[self alloc] init];",
        "}",
        "",
        "+ (NativeOwner *)currentOwner {",
        "  return [self sharedOwner];",
        "}",
        "",
        "- (int)answer {",
        "  return 42;",
        "}",
        "",
        "- (int)writableValue {",
        "  return 0;",
        "}",
        "",
        "- (void)setWritableValue:(int)value {",
        "  (void)value;",
        "}",
        "",
        "- (NativeBase *)writableBase {",
        "  return (NativeBase *)0;",
        "}",
        "",
        "- (void)setWritableBase:(NativeBase *)value {",
        "  (void)value;",
        "}",
        "",
        "- (NativeBase *)base {",
        "  return self;",
        "}",
        "",
        "- (id)body {",
        "  return self;",
        "}",
        "",
        "- (NSString *)text {",
        "  return (NSString *)0;",
        "}",
        "",
        "- (NSString *)title {",
        "  return (NSString *)0;",
        "}",
        "",
        "- (void)setTitle:(NSString *)value {",
        "  (void)value;",
        "}",
        "@end",
        "",
      ].join("\n"),
    );
    writeFileSync(
      resolve(objcProject, "main.zs"),
      [
        'import native from "NativeOwner.h";',
        "",
        "class NativeRoot {",
        "  owner: native.NativeOwner;",
        "}",
        "",
        "function createOwnedNative(): native.NativeOwner throws i32 {",
        "  return native.NativeOwner.sharedOwner();",
        "}",
        "",
        "function inspectOwnedNativeContainers(): i32 throws i32 {",
        "  const created = try createOwnedNative();",
        "  let owners = Array<native.NativeOwner>();",
        "  owners.push(created);",
        "  owners.push(native.NativeOwner.sharedOwner());",
        "  return owners[0].value;",
        "}",
        "",
        "type ToggleHandler = (in enabled: boolean) => void;",
        "",
        "class ToggleObservation {",
        "  value: i32;",
        "}",
        "",
        "function registerToggle(handler: ToggleHandler): i32 throws i32 {",
        "  const enabled = true;",
        "  handler(in enabled);",
        "  return 1;",
        "}",
        "",
        "function inspectClosureInMatchSubject(): i32 {",
        "  const observed = new ToggleObservation({ value: 0 });",
        "  const registered = match (attempt registerToggle(",
        "    move (in enabled: boolean): void => {",
        "      if (enabled) observed.value = 41;",
        "    }",
        "  )) {",
        "    success(value) => value;",
        "    failure(_) => return -1;",
        "  };",
        "  return observed.value + registered;",
        "}",
        "",
        "function main(): i32 {",
        "  if (inspectClosureInMatchSubject() != 42) return 5;",
        "  const owned = attempt inspectOwnedNativeContainers();",
        "  const ownedValue = match (owned) {",
        "    success(value) => value;",
        "    failure(error) => -error;",
        "  };",
        "  if (ownedValue != 42) return 4;",
        "  const options = native.NativeOptionFirst | native.NativeOptionSecond;",
        "  if (options == native.NativeOptionFirst) return 2;",
        "  const rect = native.native_make_rect();",
        "  if (native.native_read_rect_alias(rect) != 42) return 3;",
        "  const owner = native.NativeOwner.currentOwner;",
        "  const root = new NativeRoot({ owner });",
        "  const base = owner.base;",
        "  const body = owner.body;",
        "  const nativeText = owner.text;",
        "  owner.writableValue = 9;",
        "  owner.writableBase = owner;",
        '  owner.title = "Native Z";',
        "  if (owner.value == 0) {",
        "    const text: String = nativeText;",
        "    return i32(text.byteLength);",
        "  }",
        "  if (body instanceof native.NativeBase) {",
        "    return owner.value + base.baseValue + body.baseValue - 80;",
        "  }",
        "  return 1;",
        "}",
        "",
      ].join("\n"),
    );
    writeFileSync(
      resolve(objcProject, "z.json"),
      JSON.stringify({
        target: {
          name: "native-objc-probe",
          entry: "main.zs",
          link: {
            directories: [objcLibraries],
            libraries: ["Foundation"],
          },
        },
      }),
    );
    const objcRun = spawnSync(executable, ["run", objcProject], {
      encoding: "utf8",
    });
    assert.equal(objcRun.status, 42, objcRun.stderr);
    assert.match(objcRun.stdout, /compiled 1 Z modules/);
    const objcEmissionPath = resolve(
      objcProject,
      ".z-cache/run/program.m",
    );
    assert.equal(existsSync(objcEmissionPath), true);
    assert.equal(
      existsSync(resolve(objcProject, ".z-cache/run/program.c")),
      false,
    );
    const objcEmission = readFileSync(objcEmissionPath, "utf8");
    assert.match(
      objcEmission,
      /typedef struct Z_ObjCOwned \{\s+__unsafe_unretained id value;/,
    );
    assert.match(
      objcEmission,
      /\.payload = \{ \.success = z_stage1_objc_owned\(\[NativeOwner sharedOwner\]\)/,
    );
    assert.match(
      objcEmission,
      /z_stage1_objc_take\(&_z_stage1_try_\d+\.payload\.success\)/,
    );
    assert.match(
      objcEmission,
      /NativeOwner \* __strong \*storage = \(NativeOwner \* __strong \*\)calloc/,
    );
    assert.match(
      objcEmission,
      /items\[self->length\] = nil;/,
    );
    assert.match(
      objcEmission,
      /NativeOwner \* const owner = \[NativeOwner currentOwner\]/,
    );
    assert.match(
      objcEmission,
      /NativeBase \* const base = \[owner base\]/,
    );
    assert.match(objcEmission, /id const body = \[owner body\]/);
    assert.match(objcEmission, /\[owner setWritableValue: 9\]/);
    assert.match(objcEmission, /\[owner setWritableBase: owner\]/);
    assert.match(
      objcEmission,
      /Z_NativeRoot \*self = \(Z_NativeRoot \*\)calloc\(1, sizeof\(Z_NativeRoot\)\)/,
    );
    assert.match(
      objcEmission,
      /Z_NativeRoot \* const root[^=]*= Z_NativeRoot_new\(owner\)/,
    );
    assert.match(
      objcEmission,
      /\[owner setTitle: z_stage1_nsstring_from_string\(Z_STRING_LITERAL\("Native Z"\)\)\]/,
    );
    assert.match(
      objcEmission,
      /Z_String text = z_stage1_string_from_nsstring\(nativeText\)/,
    );
    assert.match(
      objcEmission,
      /lengthOfBytesUsingEncoding:NSUTF8StringEncoding/,
    );
    assert.match(
      objcEmission,
      /\[body isKindOfClass:\[NativeBase class\]\]/,
    );
    assert.match(objcEmission, /\[owner answer\]/);
    assert.match(objcEmission, /\[base baseValue\]/);
    // A read of the narrowed `body` is cast to the proved class.
    assert.match(objcEmission, /\[\(\(NativeBase \*\)body\) baseValue\]/);

    writeFileSync(
      resolve(objcProject, "readonly-property-write.zs"),
      [
        'import native from "NativeOwner.h";',
        "",
        "function main(): i32 {",
        "  const owner = native.NativeOwner.sharedOwner();",
        "  owner.value = 1;",
        "  return 0;",
        "}",
        "",
      ].join("\n"),
    );
    const propertyWriteCheck = spawnSync(
      executable,
      ["check", resolve(objcProject, "readonly-property-write.zs")],
      { encoding: "utf8" },
    );
    assert.notEqual(propertyWriteCheck.status, 0);
    assert.match(
      propertyWriteCheck.stderr,
      /cannot assign to readonly field "value"/,
    );

    const registrationProject = resolve(directory, "objc-registration-project");
    mkdirSync(registrationProject);
    for (const name of [
      "objc-registration-native.h",
      "objc-registration-native.zs",
    ]) {
      writeFileSync(
        resolve(registrationProject, name),
        readFileSync(resolve(projectRoot, "tests/fixtures", name)),
      );
    }
    writeFileSync(
      resolve(registrationProject, "z.json"),
      JSON.stringify({
        target: {
          name: "native-objc-registration",
          entry: "objc-registration-native.zs",
          link: {
            directories: [objcLibraries],
            libraries: ["Foundation"],
          },
        },
      }),
    );
    const registrationRun = spawnSync(
      executable,
      ["run", registrationProject, "--release"],
      { encoding: "utf8" },
    );
    assert.equal(registrationRun.status, 0, registrationRun.stderr);
    assert.match(registrationRun.stdout, /^compiled 1 Z modules to /);
    assert.match(
      registrationRun.stdout,
      /registered bridge\nreceived 42\nunregistered bridge\n$/,
    );
    const registrationEmission = readFileSync(
      resolve(registrationProject, ".z-cache/run/program.m"),
      "utf8",
    );
    assert.match(
      registrationEmission,
      /objc_precise_lifetime/,
    );
    assert.match(
      registrationEmission,
      /struct Z_NativeRegistrationRoot \{[^}]*__strong ZNativeRegistrationOwner \* owner;[^}]*__strong ZObjCRegistration \* registration;/,
    );
    assert.match(registrationEmission, /self->registration = nil;/);
    assert.match(
      registrationEmission,
      /Z_NativeRegistrationHandler_retain\(owner\)/,
    );
    assert.match(
      registrationEmission,
      /Z_NativeRegistrationRoot_publish\(root\)/,
    );
    assert.match(
      registrationEmission,
      /\[_z_object removeHandlerForName:_z_stored_1\]/,
    );
  }

  rmSync(directory, { recursive: true, force: true });
}, 300_000);
