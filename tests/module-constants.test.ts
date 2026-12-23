import {
  assert,
  cli,
  compileToC,
  completions,
  decodeSemanticTokens,
  diagnostics,
  hover,
  mkdirSync,
  mkdtempSync,
  projectRoot,
  readFileSync,
  realpathSync,
  resolve,
  rmSync,
  spawnSync,
  semanticTokens,
  semanticTokenTypes,
  test,
  writeFileSync,
} from "./support/bootstrap.ts";
import { createHash } from "node:crypto";
import { exerciseGeneratedAdapterLinking } from "./support/generated-adapter-linking.ts";
import type { ZProgramMetadata } from "../compiler/src/program-metadata.ts";
import { lex } from "../compiler/src/lexer.ts";
import { linkSourceModules } from "../compiler/src/modules.ts";
import { parse } from "../compiler/src/parser.ts";
import { compileToNative } from "../compiler/src/compiler.ts";
import {
  applyGeneratedBuildOverlay,
  prepareProject,
} from "../compiler/src/project.ts";

test("transfers a shared Once lifetime to a worker without invalidating retained handles", () => {
  const file = resolve(projectRoot, "tests/fixtures/shareable-once.zs");
  const source = readFileSync(file, "utf8");
  const native = spawnSync(process.execPath, [cli, "self-host-emit", file], {
    encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(native.status, 0, native.stderr || String(native.error));
  const directory = mkdtempSync("/tmp/z-shared-once-");
  try {
    for (const generated of [compileToC(source, file), native.stdout]) {
      for (const optimization of ["-O0", "-O2"]) {
        const executable = resolve(directory, "program");
        const compilation = spawnSync("clang", [
          "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread",
          optimization, "-fsanitize=undefined", "-fno-sanitize-recover=all", "-", "-o", executable,
        ], { input: generated, encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
        assert.equal(compilation.status, 0, compilation.stderr || String(compilation.error));
        const result = spawnSync(executable, [], { encoding: "utf8", timeout: 5_000, killSignal: "SIGKILL" });
        assert.equal(result.status, 0, result.stderr || String(result.error));
        assert.equal(result.stdout, "released engine\n");
      }
    }
    for (const [fragment, within] of [["engine.initialize", "engine.".length], ["lifetime =", 1], ["const engine", "const ".length + 1]] as const) {
      const offset = source.indexOf(fragment) + within;
      const detail = hover(source, file, offset)?.contents.value ?? "";
      assert.notEqual(detail, "");
      assert.doesNotMatch(detail, /thread\.main/);
    }
    const offset = source.indexOf("engine.initialize") + "engine.".length;
    const item = completions(source, file, offset).find((entry) => entry.label === "initialize");
    assert.match(item?.detail ?? "", /OnceLifetime<Engine>/);
    assert.doesNotMatch(item?.detail ?? "", /@thread\(main\)/);
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("proves shared Once payloads independently of declaration order", () => {
  const source = `
    import { Mutex, Once } from "std/sync";
    class Root { readonly leaf: Mutex<Leaf>; }
    class Leaf { readonly answer: i32; }
    type RootAlias = Root;
    const root = Once<RootAlias>();
    function main(): i32 {
      const lifetime = root.initialize(new Root({ leaf: Mutex(new Leaf({ answer: 42 })) }));
      return 0;
    }
  `;
  const directory = mkdtempSync("/tmp/z-shared-once-order-");
  const file = resolve(directory, "main.zs");
  try {
    for (const variant of [source, source.replace(
      "class Root { readonly leaf: Mutex<Leaf>; }\n    class Leaf { readonly answer: i32; }",
      "class Leaf { readonly answer: i32; }\n    class Root { readonly leaf: Mutex<Leaf>; }",
    )]) {
      assert.deepEqual(diagnostics(variant, file), []);
      writeFileSync(file, variant);
      const native = spawnSync(process.execPath, [cli, "check", file, "--native-frontend"], {
        encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL",
      });
      assert.equal(native.status, 0, native.stderr || String(native.error));
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("rejects unsafe Once sharing and preserves unique and main-bound lifetime rules", () => {
  const prelude = `import { Mutex, Once, OnceLifetime } from "std/sync";
    import { thread } from "std/thread";`;
  const cases = [
    `struct Root { value: i32; } const root = Once<Root>();`,
    `class Root { value: i32; } const root = Once<Root>();`,
    `class Root { readonly value: i32; function update(inout this): void {} }
      const root = Once<Root>();`,
    `class Root { readonly value: i32; deinit {} } const root = Once<Root>();`,
    `class Mutable { value: i32; } class Root { readonly state: Mutex<Mutable>; }
      const root = Once<Root>();`,
    `@thread(main)\nclass UI {} class Root { readonly ui: UI; } const root = Once<Root>();`,
    `@thread(main)\nfunction touch(): void {}
      class Root { readonly value: i32; @thread(any) deinit { touch(); } }
      const root = Once<Root>();`,
    `@thread(main)\nclass Root {} const root = Once<Root>();
      function start(): OnceLifetime<Root> { return root.initialize(new Root({})); }`,
    `@thread(main)\nclass Root {} const root = Once<Root>();
      function publish(value: Root): OnceLifetime<Root> { return root.initialize(move value); }`,
    `@thread(main)\nclass Root {} const root = Once<Root>();

      @thread(main)
      async function transfer(): i32 {
        const lifetime = root.initialize(new Root({}));
        const worker = thread.spawn(move (): i32 => { const owner = move lifetime; return 0; });
        return await worker;
      }`,
    `class Root { readonly value: i32; } const root = Once<Root>();
      function duplicate(): void {
        const lifetime = root.initialize(new Root({ value: 1 }));
        const alias = copy lifetime;
      }`,
    `class Root { readonly value: i32; } const root = Once<Root>();
      function close(value: OnceLifetime<Root>): void {}
      function twice(): void {
        const lifetime = root.initialize(new Root({ value: 1 }));
        close(move lifetime);
        close(move lifetime);
      }`,
  ];
  const directory = mkdtempSync("/tmp/z-once-safety-");
  const file = resolve(directory, "main.zs");
  try {
    for (const body of cases) {
      const source = `${prelude}\n${body}\nfunction main(): i32 { return 0; }`;
      const result = diagnostics(source, file);
      assert.ok(result.length, body);
      assert.match(result[0].message, /shareable|thread\.main|arbitrary thread|move-only|cannot copy|cannot.*thread|moved/i);
      writeFileSync(file, source);
      const native = spawnSync(process.execPath, [cli, "self-host-resolve", file], {
        encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL",
      });
      assert.equal(native.status, 1, `${body}\n${native.stderr}`);
      assert.match(native.stderr, /shareable|thread\.main|arbitrary thread|move-only|cannot.*cop|cannot.*thread|moved/i);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("embeds a worker-initialized shared Once root without main-thread hooks", () => {
  const project = resolve(projectRoot, "tests/fixtures/shareable-once-library");
  const build = spawnSync(process.execPath, [cli, "build", project], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(build.status, 0, build.stderr || String(build.error));
  const executable = resolve(project, "build/consumer");
  const compilation = spawnSync("clang", [
    "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread",
    "-I", resolve(project, "build"), resolve(project, "consumer.c"),
    resolve(project, "build/libshared_root.a"), "-o", executable,
  ], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
  assert.equal(compilation.status, 0, compilation.stderr || String(compilation.error));
  const result = spawnSync(executable, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
  assert.equal(result.status, 0, result.stderr || String(result.error));
  assert.equal(result.stdout, "released shared root\nworker-first lifecycle ok\n");
  const file = resolve(project, "library.zs");
  const mixed = compileToNative(readFileSync(file, "utf8")
    + "\n@thread(main)\nclass MainIdentity { readonly value: i32; }\n", file);
  assert.match(mixed.header ?? "", /SHARED_ROOT_RUNTIME_REQUIRES_MAIN_THREAD 1/);
  assert.match(mixed.header ?? "", /SHARED_ROOT_RUNTIME_REQUIRES_ENQUEUE_RELEASE 1/);
});

test("embeds immutable file bytes as a cleanup-free module constant", () => {
  const example = resolve(projectRoot, "examples/language/modules/embedded-assets.zs");
  const asset = resolve(projectRoot, "examples/language/modules/assets/embedded-message.txt");
  const artifact = compileToNative(readFileSync(example, "utf8"), example);
  assert.deepEqual(artifact.embeddedFiles, [realpathSync(asset)]);
  assert.match(artifact.source, /typedef struct Z_StaticBytes/);
  assert.match(artifact.source, /static const uint8_t z_embedded_bytes_[0-9]+\[[0-9]+\]/);
  assert.match(artifact.source, /const Z_StaticBytes MESSAGE = \(Z_StaticBytes\)\{ \.data = z_embedded_bytes_[0-9]+, \.length = [0-9]+ \}/);
  assert.match(artifact.source, /firstByte\(\(Z_Slice_[A-Za-z0-9_]+\)\{ \.data = \(void \*\)\(MESSAGE\)\.data, \.length = \(MESSAGE\)\.length \}\)/);

  const result = spawnSync(process.execPath, [cli, "run", example], { encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);

  const source = readFileSync(example, "utf8");
  const bytesOffset = source.indexOf("embed.bytes") + "embed.".length + 1;
  assert.match(hover(source, example, bytesOffset)?.contents.value ?? "", /embed\.StaticBytes/);
  const typeOffset = source.indexOf("embed.StaticBytes") + "embed.".length + 1;
  assert.match(hover(source, example, typeOffset)?.contents.value ?? "", /process-lifetime byte storage/);

  const incomplete = source.replace("embed.bytes", "embed.by");
  const completionOffset = incomplete.indexOf("embed.by") + "embed.by".length;
  assert.equal(completions(incomplete, example, completionOffset).some((item) => item.label === "bytes"), true);

  const dynamicPath = source.replace('embed.bytes("./assets/embedded-message.txt")', "embed.bytes(path)");
  assert.match(diagnostics(dynamicPath, example)[0]?.message ?? "", /compile-time string literal path/);
  const missingPath = source.replace("embedded-message.txt", "missing.txt");
  assert.match(diagnostics(missingPath, example)[0]?.message ?? "", /could not embed file/);
});

test("emits the StaticBytes ABI for type-only asset catalogs", () => {
  const example = resolve(
    projectRoot,
    "tests/fixtures/static-bytes-type-only.zs",
  );
  const artifact = compileToNative(readFileSync(example, "utf8"), example);
  assert.deepEqual(artifact.embeddedFiles, []);
  assert.match(artifact.source, /typedef struct Z_StaticBytes/);
  assert.match(artifact.source, /Z_StaticBytes bytes;/);
  assert.equal(/z_embedded_bytes_/.test(artifact.source), false);

  const directory = mkdtempSync("/tmp/z-static-bytes-type-only-");
  try {
    const executable = resolve(directory, "static-bytes-type-only");
    const compilation = spawnSync(
      "clang",
      ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
      { encoding: "utf8", input: artifact.source },
    );
    assert.equal(compilation.status, 0, compilation.stderr);
    const execution = spawnSync(executable, [], { encoding: "utf8" });
    assert.equal(execution.status, 0, execution.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("keeps visibility modifiers distinct from declaration keywords", () => {
  const source = `
    internal function packageAnswer(): i32 { return 42; }
    class Session {
      internal readonly value: i32;
      internal constructor(value: i32) { this.value = value; }
      internal function read(): i32 { return this.value; }
    }
  `;
  const directory = mkdtempSync("/tmp/z-internal-highlighting-");
  try {
    const file = resolve(directory, "main.zs");
    writeFileSync(file, source);
    writeFileSync(resolve(directory, "z.json"), JSON.stringify({
      package: { name: "highlighting", version: "0.1.0" },
      target: { name: "highlighting", entry: "main.zs" },
    }));
    const modifier = semanticTokenTypes.indexOf("modifier");
    const tokens = decodeSemanticTokens(semanticTokens(source, file).data);
    const lines = source.split("\n");
    const internalOffsets = lines.flatMap((line, lineIndex) => {
      const offsets: Array<{ line: number; character: number }> = [];
      let character = line.indexOf("internal");
      while (character >= 0) {
        offsets.push({ line: lineIndex, character });
        character = line.indexOf("internal", character + 1);
      }
      return offsets;
    });
    assert.equal(internalOffsets.length, 4);
    for (const offset of internalOffsets) {
      assert.ok(tokens.some((token) => (
        token.line === offset.line
        && token.character === offset.character
        && token.length === "internal".length
        && token.type === modifier
      )));
    }
    const functionOffsets = lines.flatMap((line, lineIndex) => {
      const offsets: Array<{ line: number; character: number }> = [];
      let character = line.indexOf("function");
      while (character >= 0) {
        offsets.push({ line: lineIndex, character });
        character = line.indexOf("function", character + 1);
      }
      return offsets;
    });
    assert.equal(functionOffsets.length, 2);
    for (const offset of functionOffsets) {
      assert.equal(tokens.some((token) => (
        token.line === offset.line
        && token.character === offset.character
        && token.length === "function".length
      )), false, "TextMate owns declaration-keyword coloring");
    }
    const internalOffset = source.indexOf("internal");
    assert.match(
      hover(source, file, internalOffset + 1)?.contents.value ?? "",
      /visible only inside the exact manifest package/,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }

  const grammarSource = readFileSync(
    resolve(import.meta.dir, "../editors/vscode/syntaxes/z.tmLanguage.json"),
    "utf8",
  );
  const grammar = JSON.parse(grammarSource) as {
    repository: {
      declarations: { patterns: Array<{ match?: string; captures?: Record<string, { name: string }> }> };
      keywords: { patterns: Array<{ name?: string; match?: string }> };
    };
  };
  const visibility = grammar.repository.keywords.patterns.find((pattern) => (
    pattern.name === "storage.modifier.visibility.z"
  ));
  assert.match(visibility?.match ?? "", /private\|internal\|public/);
  const functionDeclaration = grammar.repository.declarations.patterns.find((pattern) => (
    pattern.captures?.["1"]?.name === "storage.type.function.z"
  ));
  assert.equal(functionDeclaration?.captures?.["1"]?.name, "storage.type.function.z");
  assert.equal(functionDeclaration?.captures?.["2"]?.name, "entity.name.function.z");
  assert.match("internal function read", new RegExp(functionDeclaration?.match ?? "a^"));
});

test("resolves generated modules without editing authored source", () => {
  const directory = mkdtempSync("/tmp/z-generated-build-");
  const applicationDirectory = resolve(directory, "application");
  const frameworkDirectory = resolve(directory, "framework");
  const generatedDirectory = resolve(directory, "generated");
  const entryFile = resolve(applicationDirectory, "main.zs");
  const overlayFile = resolve(generatedDirectory, "services.zbuild.json");
  try {
    mkdirSync(applicationDirectory, { recursive: true });
    mkdirSync(frameworkDirectory, { recursive: true });
    mkdirSync(generatedDirectory, { recursive: true });
    writeFileSync(resolve(frameworkDirectory, "framework.zs"), `
      internal function frameworkAnswer(): i32 { return 42; }
    `);
    writeFileSync(resolve(frameworkDirectory, "z.json"), JSON.stringify({
      package: { name: "framework", version: "0.1.0" },
      library: { entry: "framework.zs" },
    }));
    writeFileSync(resolve(generatedDirectory, "service-dispatchers.zs"), `
      import { frameworkAnswer } from "framework";
      export function generatedAnswer(): i32 { return frameworkAnswer(); }
    `);
    writeFileSync(entryFile, `
      import { generatedAnswer } from "framework/generated/services";
      function main(): i32 { return generatedAnswer() - 42; }
    `);
    writeFileSync(resolve(applicationDirectory, "z.json"), JSON.stringify({
      dependencies: { framework: { path: "../framework" } },
      target: { name: "generated-build", entry: "main.zs" },
    }));
    writeFileSync(overlayFile, JSON.stringify({
      schemaVersion: 1,
      modules: {
        "framework/generated/services": {
          source: "service-dispatchers.zs",
          package: "framework",
        },
      },
      callAdapters: [],
    }));

    const project = applyGeneratedBuildOverlay(prepareProject(entryFile), overlayFile);
    const artifact = compileToNative(readFileSync(entryFile, "utf8"), entryFile, {
      projectBuild: project,
    });
    assert.match(artifact.source, /generatedAnswer/);
    assert.match(artifact.source, /frameworkAnswer/);

    const checked = spawnSync(process.execPath, [
      cli,
      "check",
      applicationDirectory,
      "--generated",
      overlayFile,
    ], { encoding: "utf8", timeout: 30_000 });
    assert.equal(checked.status, 0, checked.stderr);

    writeFileSync(overlayFile, JSON.stringify({
      schemaVersion: 1,
      modules: {
        "framework/generated/services": {
          source: "service-dispatchers.zs",
          package: "framework",
        },
      },
      callAdapters: [{
        source: "../application/main.zs",
        sourceHash: "0".repeat(64),
        offset: 1,
        target: "ApplicationServicesBuilder.register",
        replacement: "ApplicationServicesBuilder.__registerGenerated",
        argument: 1,
        adapter: {
          module: "framework/generated/services",
          export: "generatedAnswer",
        },
      }],
    }));
    const staleProject = applyGeneratedBuildOverlay(prepareProject(entryFile), overlayFile);
    assert.throws(
      () => compileToNative(readFileSync(entryFile, "utf8"), entryFile, {
        projectBuild: staleProject,
      }),
      /source hash is stale/,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("links generated adapters back to entry declarations without allowing source cycles", () => {
  exerciseGeneratedAdapterLinking([process.execPath, cli]);
});

test("checks and lowers source-hashed generated call adaptations", () => {
  const directory = mkdtempSync("/tmp/z-generated-call-adapter-");
  const applicationDirectory = resolve(directory, "application");
  const frameworkDirectory = resolve(directory, "framework");
  const generatedDirectory = resolve(directory, "generated");
  const entryFile = resolve(applicationDirectory, "main.zs");
  const generatedFile = resolve(generatedDirectory, "service-adapters.zs");
  const overlayFile = resolve(generatedDirectory, "services.zbuild.json");
  try {
    mkdirSync(applicationDirectory, { recursive: true });
    mkdirSync(frameworkDirectory, { recursive: true });
    mkdirSync(generatedDirectory, { recursive: true });
    writeFileSync(resolve(frameworkDirectory, "framework.zs"), `
      export struct Builder {
        result: i32;

        function register<T>(inout this, name: String, value: T): void {}

        internal function install(inout this, name: String, value: i32): void {
          this.result = value;
        }
      }
    `);
    writeFileSync(resolve(frameworkDirectory, "z.json"), JSON.stringify({
      package: { name: "framework", version: "0.1.0" },
      library: { entry: "framework.zs" },
    }));
    writeFileSync(generatedFile, `
      export function adapt(value: i32): i32 { return value + 1; }
    `);
    const source = `
      import { Builder } from "framework";

      function answer(): i32 { return 41; }

      function main(): i32 {
        let builder = Builder({ result: 0 });
        builder.register("answer", answer());
        return builder.result - 42;
      }
    `;
    writeFileSync(entryFile, source);
    writeFileSync(resolve(applicationDirectory, "z.json"), JSON.stringify({
      dependencies: { framework: { path: "../framework" } },
      target: { name: "generated-call-adapter", entry: "main.zs" },
    }));
    const overlay = {
      schemaVersion: 1,
      modules: {
        "framework/generated/services": {
          source: "service-adapters.zs",
          package: "framework",
        },
      },
      callAdapters: [{
        source: "../application/main.zs",
        sourceHash: createHash("sha256").update(source).digest("hex"),
        offset: source.indexOf("(\"answer\""),
        target: "Builder.register",
        replacement: "Builder.install",
        argument: 1,
        adapter: {
          module: "framework/generated/services",
          export: "adapt",
        },
      }],
    };
    writeFileSync(overlayFile, JSON.stringify(overlay));

    const project = applyGeneratedBuildOverlay(prepareProject(entryFile), overlayFile);
    const artifact = compileToNative(source, entryFile, { projectBuild: project });
    assert.match(artifact.source, /adapt/);
    assert.match(artifact.source, /install/);

    const ran = spawnSync(process.execPath, [
      cli,
      "run",
      applicationDirectory,
      "--generated",
      overlayFile,
    ], { encoding: "utf8", timeout: 30_000 });
    assert.equal(ran.status, 0, ran.stderr);

    const directInternalCall = source.replace(
      'builder.register("answer", answer());',
      'builder.install("answer", answer());',
    );
    assert.throws(
      () => compileToNative(directInternalCall, entryFile, {
        projectBuild: prepareProject(entryFile),
      }),
      /method "install" is internal to its package/,
    );

    writeFileSync(overlayFile, JSON.stringify({
      ...overlay,
      modules: {
        "framework/generated/services": {
          source: "service-adapters.zs",
        },
      },
    }));
    const unownedGeneratedModule = applyGeneratedBuildOverlay(
      prepareProject(entryFile),
      overlayFile,
    );
    assert.throws(
      () => compileToNative(source, entryFile, {
        projectBuild: unownedGeneratedModule,
      }),
      /method "install" is internal to its package/,
    );
    writeFileSync(overlayFile, JSON.stringify(overlay));

    const nativeChecked = spawnSync(process.execPath, [
      cli,
      "check",
      applicationDirectory,
      "--generated",
      overlayFile,
      "--native-frontend",
    ], { encoding: "utf8", timeout: 30_000 });
    assert.notEqual(nativeChecked.status, 0);
    assert.match(nativeChecked.stderr, /call adaptation is not yet available through the native frontend/);

    writeFileSync(overlayFile, JSON.stringify({
      ...overlay,
      callAdapters: [{ ...overlay.callAdapters[0], target: "Builder.missing" }],
    }));
    const mismatched = applyGeneratedBuildOverlay(prepareProject(entryFile), overlayFile);
    assert.throws(
      () => compileToNative(source, entryFile, { projectBuild: mismatched }),
      /expected "Builder\.missing" but resolved "Builder\.register"/,
    );

    writeFileSync(overlayFile, JSON.stringify(overlay));
    writeFileSync(generatedFile, `
      export function adapt(value: i32): String { return "not an i32"; }
    `);
    const illTyped = applyGeneratedBuildOverlay(prepareProject(entryFile), overlayFile);
    assert.throws(
      () => compileToNative(source, entryFile, { projectBuild: illTyped }),
      /expected i32, found String/,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("links bundled source-backed standard modules as ordinary Z source", () => {
  const directory = mkdtempSync("/tmp/z-source-stdlib-");
  const entryFile = resolve(directory, "main.zs");
  const standardLibraryRoot = resolve(directory, "stdlib");
  const standardModule = resolve(standardLibraryRoot, "math.zs");
  try {
    mkdirSync(standardLibraryRoot, { recursive: true });
    writeFileSync(standardModule, "export function answer(): i32 { return 42; }");
    const source = `
      import { answer } from "std/math";
      function main(): i32 { return answer() - 42; }
    `;
    writeFileSync(entryFile, source);
    const program = parse(lex(source, entryFile), entryFile);
    const linked = linkSourceModules(source, program, entryFile, {
      standardLibraryRoot,
    });

    assert.equal(linked.sourceBatch.modules.length, 2);
    assert.equal(linked.program.imports.length, 0);
    assert.ok(linked.program.functions.some((declaration) => declaration.name === "main"));
    assert.ok(linked.program.functions.some((declaration) => (
      declaration.name.startsWith("__z_module_")
      && declaration.name.endsWith("_answer")
    )));
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("resolves local package roots, subpath exports, and transitive dependencies", () => {
  const directory = mkdtempSync("/tmp/z-package-imports-");
  const applicationDirectory = resolve(directory, "application");
  const zappDirectory = resolve(directory, "zapp");
  const utilityDirectory = resolve(directory, "utility");
  const rootModule = resolve(zappDirectory, "src/zapp.zs");
  const windowModule = resolve(zappDirectory, "src/window.zs");
  const utilityModule = resolve(utilityDirectory, "src/utility.zs");
  const utilityIncludeDirectory = resolve(utilityDirectory, "include");
  const decoyModule = resolve(applicationDirectory, "zapp.zs");
  const mainFile = resolve(applicationDirectory, "main.zs");
  try {
    mkdirSync(resolve(zappDirectory, "src"), { recursive: true });
    mkdirSync(resolve(utilityDirectory, "src"), { recursive: true });
    mkdirSync(utilityIncludeDirectory, { recursive: true });
    mkdirSync(applicationDirectory, { recursive: true });
    writeFileSync(resolve(utilityIncludeDirectory, "utility-native.h"), `
      #include <stdint.h>
      static inline int32_t utility_native_answer(void) { return 40; }
    `);
    writeFileSync(utilityModule, `
      import native from "utility-native.h";
      export function baseAnswer(): i32 { return native.utility_native_answer(); }
    `);
    writeFileSync(resolve(utilityDirectory, "z.json"), JSON.stringify({
      package: { name: "utility", version: "0.1.0" },
      library: {
        entry: "src/utility.zs",
        native: { includeDirectories: ["include"] },
      },
    }));
    writeFileSync(rootModule, `
      import { baseAnswer } from "utility";
      export function frameworkAnswer(): i32 { return baseAnswer(); }
    `);
    writeFileSync(windowModule, `
      export function windowAnswer(): i32 { return 2; }
    `);
    writeFileSync(resolve(zappDirectory, "z.json"), JSON.stringify({
      package: { name: "zapp", version: "0.1.0-dev.1+local" },
      library: {
        entry: "src/zapp.zs",
        exports: { "./window": "src/window.zs" },
      },
      dependencies: { utility: { path: "../utility" } },
    }));
    writeFileSync(decoyModule, `
      export function decoyAnswer(): i32 { return 0; }
    `);
    writeFileSync(mainFile, `
      import { frameworkAnswer } from "zapp";
      import { windowAnswer } from "zapp/window";
      import { decoyAnswer } from "./zapp.zs";

      function main(): i32 {
        return frameworkAnswer() + windowAnswer() + decoyAnswer() - 42;
      }
    `);
    writeFileSync(resolve(applicationDirectory, "z.json"), JSON.stringify({
      dependencies: { zapp: { path: "../zapp" } },
      target: {
        name: "package-imports",
        entry: "main.zs",
      },
    }));

    const generated = compileToC(readFileSync(mainFile, "utf8"), mainFile);
    assert.match(generated, /frameworkAnswer/);
    assert.match(generated, /windowAnswer/);
    assert.deepEqual(prepareProject(mainFile).includeDirectories, [
      realpathSync(utilityIncludeDirectory),
    ]);
    const editorSource = readFileSync(mainFile, "utf8");
    const usageOffset = editorSource.lastIndexOf("frameworkAnswer") + 1;
    assert.match(
      hover(editorSource, mainFile, usageOffset)?.contents.value ?? "",
      /function frameworkAnswer\(\): i32/,
    );
    const importCompletionSource = editorSource.replace(
      "{ frameworkAnswer }",
      "{ frame }",
    );
    const importCompletionOffset = importCompletionSource.indexOf("frame }")
      + "frame".length;
    assert.equal(
      completions(importCompletionSource, mainFile, importCompletionOffset)
        .find((item) => item.label === "frameworkAnswer")?.detail,
      "function frameworkAnswer(): i32",
    );

    const libraryCheck = spawnSync(process.execPath, [
      cli,
      "check",
      zappDirectory,
      "--native-frontend",
    ], {
      encoding: "utf8",
      timeout: 30_000,
    });
    assert.equal(libraryCheck.status, 0, libraryCheck.stderr);

    const native = spawnSync(
      process.execPath,
      [cli, "check", mainFile, "--native-frontend"],
      { encoding: "utf8", timeout: 30_000 },
    );
    assert.equal(native.status, 0, native.stderr);

    const execution = spawnSync(process.execPath, [cli, "run", mainFile], {
      encoding: "utf8",
      timeout: 30_000,
    });
    assert.equal(execution.status, 0, execution.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("enforces manifest-scoped internal declarations and members", () => {
  const directory = mkdtempSync("/tmp/z-package-internal-");
  const applicationDirectory = resolve(directory, "application");
  const packageDirectory = resolve(directory, "framework");
  const packageSourceDirectory = resolve(packageDirectory, "src");
  const internalsFile = resolve(packageSourceDirectory, "internals.zs");
  const apiFile = resolve(packageSourceDirectory, "api.zs");
  const mainFile = resolve(applicationDirectory, "main.zs");
  try {
    mkdirSync(applicationDirectory, { recursive: true });
    mkdirSync(packageSourceDirectory, { recursive: true });
    writeFileSync(internalsFile, `
      internal function packageAnswer(): i32 { return 42; }

      export struct PackageCounter {
        internal value: i32 = 42;

        internal function secret(): i32 {
          return this.value;
        }

        function publicValue(): i32 {
          return this.value;
        }
      }

      export class PackageSession {
        internal readonly value: i32;

        internal constructor(value: i32) {
          this.value = value;
        }

        function read(): i32 {
          return this.value;
        }
      }

      export class PrivateSession {
        private readonly value: i32;

        private constructor(value: i32) {
          this.value = value;
        }

        static function create(value: i32): PrivateSession {
          return new PrivateSession(value);
        }

        function read(): i32 {
          return this.value;
        }
      }
    `);
    writeFileSync(apiFile, `
      import {
        packageAnswer,
        PackageCounter,
        PackageSession,
        PrivateSession,
      } from "./internals.zs";

      export type PackageSessionHandle = PackageSession;
      export type PrivateSessionHandle = PrivateSession;

      export function answer(): i32 {
        const counter = PackageCounter();
        const packageSession = new PackageSession(21);
        const privateSession = PrivateSession.create(21);
        return packageAnswer()
          + counter.secret()
          - counter.publicValue()
          + packageSession.read()
          + privateSession.read()
          - 42;
      }
    `);
    writeFileSync(resolve(packageDirectory, "z.json"), JSON.stringify({
      package: { name: "framework", version: "0.1.0" },
      library: {
        entry: "src/api.zs",
        exports: { "./internals": "src/internals.zs" },
      },
    }));
    writeFileSync(resolve(applicationDirectory, "z.json"), JSON.stringify({
      dependencies: { framework: { path: "../framework" } },
      target: { name: "package-internal", entry: "main.zs" },
    }));

    writeFileSync(mainFile, `
      import { answer } from "framework";
      function main(): i32 { return answer() - 42; }
    `);
    assert.doesNotThrow(() => compileToC(readFileSync(mainFile, "utf8"), mainFile));
    const native = spawnSync(process.execPath, [cli, "check", mainFile, "--native-frontend"], {
      encoding: "utf8",
      timeout: 30_000,
    });
    assert.equal(native.status, 0, native.stderr);
    const metadata = spawnSync(process.execPath, [cli, "metadata", mainFile], {
      encoding: "utf8",
      timeout: 30_000,
    });
    assert.equal(metadata.status, 0, metadata.stderr);
    assert.doesNotMatch(metadata.stdout, /packageAnswer|secret|\"name\":\"value\"/);
    assert.match(metadata.stdout, /publicValue/);
    const metadataDocument = JSON.parse(metadata.stdout) as ZProgramMetadata;
    const frameworkMetadata = metadataDocument.modules.find((module) => (
      module.path === realpathSync(internalsFile)
    ));
    const packageSessionMetadata = frameworkMetadata?.symbols.find((symbol) => (
      symbol.name === "PackageSession"
    ));
    const privateSessionMetadata = frameworkMetadata?.symbols.find((symbol) => (
      symbol.name === "PrivateSession"
    ));
    assert.equal(packageSessionMetadata?.typeSignature?.constructorVisibility, "internal");
    assert.equal(packageSessionMetadata?.typeSignature?.constructorSignature, null);
    assert.equal(privateSessionMetadata?.typeSignature?.constructorVisibility, "private");
    assert.equal(privateSessionMetadata?.typeSignature?.constructorSignature, null);

    const siblingCompletionSource = `
      import { pack } from "./internals.zs";
      function probe(): i32 { return 0; }
    `;
    const siblingCompletionOffset = siblingCompletionSource.indexOf("pack }") + "pack".length;
    const siblingItems = completions(siblingCompletionSource, apiFile, siblingCompletionOffset);
    assert.ok(siblingItems.some((item) => (
      item.label === "packageAnswer" && item.detail?.startsWith("internal function")
    )), JSON.stringify(siblingItems));

    const siblingMemberSource = `
      import { PackageCounter } from "./internals.zs";
      function probe(): i32 {
        const counter = PackageCounter();
        return counter.se;
      }
    `;
    const siblingMemberOffset = siblingMemberSource.indexOf("counter.se") + "counter.se".length;
    const siblingMemberItems = completions(siblingMemberSource, apiFile, siblingMemberOffset);
    assert.ok(siblingMemberItems.some((item) => (
      item.label === "secret" && item.detail?.startsWith("internal function")
    )), JSON.stringify(siblingMemberItems));

    const externalCompletionSource = `
      import { pack } from "framework/internals";
      function main(): i32 { return 0; }
    `;
    const externalCompletionOffset = externalCompletionSource.indexOf("pack }") + "pack".length;
    const externalItems = completions(externalCompletionSource, mainFile, externalCompletionOffset);
    assert.ok(externalItems.some((item) => item.label === "PackageCounter"));
    assert.ok(!externalItems.some((item) => item.label === "packageAnswer"));

    const externalMemberSource = `
      import { PackageCounter } from "framework/internals";
      function main(): i32 {
        const counter = PackageCounter();
        return counter.pu;
      }
    `;
    const externalMemberOffset = externalMemberSource.indexOf("counter.pu") + "counter.pu".length;
    const externalMemberItems = completions(externalMemberSource, mainFile, externalMemberOffset);
    assert.ok(externalMemberItems.some((item) => item.label === "publicValue"));
    assert.ok(!externalMemberItems.some((item) => item.label === "secret"));

    writeFileSync(mainFile, `
      import { packageAnswer } from "framework/internals";
      function main(): i32 { return packageAnswer(); }
    `);
    assert.throws(
      () => compileToC(readFileSync(mainFile, "utf8"), mainFile),
      /packageAnswer.*internal to package "framework"/,
    );

    writeFileSync(mainFile, `
      import { PackageCounter } from "framework/internals";
      function main(): i32 {
        const counter = PackageCounter();
        return counter.secret();
      }
    `);
    assert.throws(
      () => compileToC(readFileSync(mainFile, "utf8"), mainFile),
      /method "secret" is internal to its package/,
    );

    writeFileSync(mainFile, `
      import { PackageCounter } from "framework/internals";
      function main(): i32 {
        const counter = PackageCounter();
        return counter.value;
      }
    `);
    assert.throws(
      () => compileToC(readFileSync(mainFile, "utf8"), mainFile),
      /field "value" is internal to its package/,
    );

    writeFileSync(mainFile, `
      import { PackageSessionHandle } from "framework";
      function main(): i32 {
        const session = new PackageSessionHandle(42);
        return session.read();
      }
    `);
    assert.throws(
      () => compileToC(readFileSync(mainFile, "utf8"), mainFile),
      /constructor for class "PackageSession" is internal to its package/,
    );
    const nativeInternal = spawnSync(
      process.execPath,
      [cli, "check", mainFile, "--native-frontend"],
      { encoding: "utf8", timeout: 30_000 },
    );
    assert.notEqual(nativeInternal.status, 0);
    assert.match(
      nativeInternal.stderr,
      /constructor for class "PackageSession" is internal to its package/,
    );

    writeFileSync(mainFile, `
      import { PrivateSessionHandle } from "framework";
      function main(): i32 {
        const session = new PrivateSessionHandle(42);
        return session.read();
      }
    `);
    assert.throws(
      () => compileToC(readFileSync(mainFile, "utf8"), mainFile),
      /constructor for class "PrivateSession" is private/,
    );

    writeFileSync(mainFile, `
      import { PrivateSessionHandle } from "framework";
      function main(): i32 {
        const session = PrivateSessionHandle.create(42);
        return session.read() - 42;
      }
    `);
    assert.doesNotThrow(() => compileToC(readFileSync(mainFile, "utf8"), mainFile));
    const nativeFactory = spawnSync(
      process.execPath,
      [cli, "check", mainFile, "--native-frontend"],
      { encoding: "utf8", timeout: 30_000 },
    );
    assert.equal(nativeFactory.status, 0, nativeFactory.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("requires a manifest-defined package identity for top-level internal declarations", () => {
  const fileName = "/tmp/z-internal-without-package.zs";
  assert.match(
    diagnostics("internal function helper(): i32 { return 42; }", fileName)[0]?.message ?? "",
    /requires a manifest-defined package identity/,
  );
});

test("composes and deduplicates package-owned native link requirements", () => {
  const directory = mkdtempSync("/tmp/z-package-native-");
  const applicationDirectory = resolve(directory, "application");
  const packageDirectory = resolve(directory, "library");
  const includeDirectory = resolve(packageDirectory, "include");
  const linkDirectory = resolve(packageDirectory, "lib");
  const mainFile = resolve(applicationDirectory, "main.zs");
  try {
    mkdirSync(applicationDirectory, { recursive: true });
    mkdirSync(resolve(packageDirectory, "src"), { recursive: true });
    mkdirSync(includeDirectory, { recursive: true });
    mkdirSync(linkDirectory, { recursive: true });
    writeFileSync(resolve(packageDirectory, "src/library.zs"),
      "export function answer(): i32 { return 42; }");
    writeFileSync(resolve(packageDirectory, "z.json"), JSON.stringify({
      package: { name: "native_sample", version: "0.1.0" },
      library: {
        entry: "src/library.zs",
        native: {
          includeDirectories: ["include"],
          link: {
            directories: ["lib"],
            libraries: ["sample_native", "sample_native"],
            frameworks: ["AppKit", "AppKit"],
          },
        },
      },
    }));
    writeFileSync(mainFile, `
      import { answer } from "native_sample";
      function main(): i32 { return answer() - 42; }
    `);
    writeFileSync(resolve(applicationDirectory, "z.json"), JSON.stringify({
      dependencies: { native_sample: { path: "../library" } },
      target: {
        name: "native-consumer",
        entry: "main.zs",
        includeDirectories: ["../library/include"],
        link: {
          directories: ["../library/lib"],
          libraries: ["sample_native"],
          frameworks: ["AppKit"],
        },
      },
    }));

    const build = prepareProject(mainFile);
    assert.deepEqual(build.includeDirectories, [realpathSync(includeDirectory)]);
    assert.deepEqual(build.nativeLinkerArguments, [
      `-L${realpathSync(linkDirectory)}`,
      "-lsample_native",
    ]);
    assert.deepEqual(build.frameworks, ["AppKit"]);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("rejects a missing package-owned native include directory", () => {
  const directory = mkdtempSync("/tmp/z-package-native-missing-");
  const mainFile = resolve(directory, "main.zs");
  try {
    writeFileSync(mainFile, "export function answer(): i32 { return 42; }");
    writeFileSync(resolve(directory, "z.json"), JSON.stringify({
      package: { name: "broken_native", version: "0.1.0" },
      library: {
        entry: "main.zs",
        native: { includeDirectories: ["missing"] },
      },
    }));
    assert.throws(
      () => prepareProject(mainFile),
      /library\.native\.includeDirectories directory .* does not exist/,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("rejects malformed public package export names in z.json", () => {
  const directory = mkdtempSync("/tmp/z-package-import-diagnostic-");
  const mainFile = resolve(directory, "main.zs");
  try {
    writeFileSync(mainFile, "function main(): i32 { return 0; }");
    writeFileSync(resolve(directory, "module.zs"), "export function value(): i32 { return 0; }");
    writeFileSync(resolve(directory, "z.json"), JSON.stringify({
      package: { name: "invalid", version: "0.1.0" },
      library: {
        entry: "module.zs",
        exports: { "../internal": "module.zs" },
      },
    }));
    assert.throws(
      () => compileToC(readFileSync(mainFile, "utf8"), mainFile),
      /library\.exports key .* must be a public subpath/,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("rejects undeclared package subpaths before native-header import", () => {
  const directory = mkdtempSync("/tmp/z-package-private-");
  const packageDirectory = resolve(directory, "library");
  const applicationDirectory = resolve(directory, "application");
  const mainFile = resolve(applicationDirectory, "main.zs");
  try {
    mkdirSync(resolve(packageDirectory, "src"), { recursive: true });
    mkdirSync(applicationDirectory, { recursive: true });
    writeFileSync(resolve(packageDirectory, "src/root.zs"), "export function value(): i32 { return 42; }");
    writeFileSync(resolve(packageDirectory, "src/private.zs"), "export function secret(): i32 { return 1; }");
    writeFileSync(resolve(packageDirectory, "z.json"), JSON.stringify({
      package: { name: "sample", version: "0.1.0" },
      library: { entry: "src/root.zs" },
    }));
    writeFileSync(mainFile, `
      import { secret } from "sample/private";
      function main(): i32 { return secret(); }
    `);
    writeFileSync(resolve(applicationDirectory, "z.json"), JSON.stringify({
      dependencies: { sample: { path: "../library" } },
      target: { name: "package-private", entry: "main.zs" },
    }));
    assert.throws(
      () => compileToC(readFileSync(mainFile, "utf8"), mainFile),
      /package "sample" does not export subpath "\.\/private"/,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("runs local, namespace-imported, and selectively aliased module constants", () => {
  const directory = mkdtempSync("/tmp/z-module-constants-");
  const valuesFile = resolve(directory, "values.zs");
  const mainFile = resolve(directory, "main.zs");
  try {
    writeFileSync(valuesFile, `
      export const ANSWER: i32 = 42;
      export const ENABLED: boolean = true;
      export const TITLE: String = "Z";
    `);
    const source = `
      import values from "./values.zs";
      import { ANSWER as selected } from "./values.zs";

      const OFFSET = 1;

      function main(): i32 {
        if (!values.ENABLED) return 1;
        return values.ANSWER + selected + OFFSET - 85;
      }
    `;
    writeFileSync(mainFile, source);

    const generated = compileToC(source, mainFile);
    assert.match(generated, /static __attribute__\(\(unused\)\) const int32_t OFFSET = 1;/);
    assert.match(generated, /static __attribute__\(\(unused\)\) const int32_t __z_module_\d+_ANSWER = 42;/);
    assert.match(generated, /static __attribute__\(\(unused\)\) const bool __z_module_\d+_ENABLED = true;/);
    assert.match(generated, /static __attribute__\(\(unused\)\) const Z_String __z_module_\d+_TITLE =/);

    const result = spawnSync(process.execPath, [cli, "run", mainFile], { encoding: "utf8" });
    assert.equal(result.status, 0, result.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("preserves module constant String receivers through imports, shadowing, and async frames", () => {
  const directory = mkdtempSync("/tmp/z-module-constant-methods-");
  const file = resolve(directory, "main.zs");
  try {
    writeFileSync(resolve(directory, "values.zs"), `export const TABLE: String = "abc";`);
    const source = `
      import values from "./values.zs";
      import { TABLE as selected } from "./values.zs";
      import { scheduler } from "std/async";
      const TABLE: String = "abc";
      const INFERRED = "abc";
      function inspect(): i32 {
        if (TABLE.byteAt(0) != 97) return 1;
        if (INFERRED.byteAt(1) != 98) return 2;
        if (values.TABLE.byteAt(2) != 99) return 3;
        if (selected.byteAt(0) != 97) return 4;
        if (TABLE.byteLength != 3) return 5;
        const copied = selected.copyBytes(1, 3);
        if (copied != "bc") return 6;
        const TABLE: String = "xyz";
        if (TABLE.byteAt(0) != 120) return 7;
        return 0;
      }
      async function main(): i32 {
        if (inspect() != 0) return 10;
        if (TABLE.byteAt(0) != 97) return 11;
        await scheduler.yield();
        if (values.TABLE.byteAt(1) != 98) return 12;
        const copied = TABLE.copyBytes(0, 2);
        if (copied != "ab") return 13;
        return 0;
      }
    `;
    writeFileSync(file, source);
    const generated = compileToC(source, file);
    assert.match(generated, /z_string_byte_at\(TABLE,/);
    assert.match(generated, /z_string_byte_at\(__z_module_\d+_TABLE,/);
    assert.doesNotMatch(generated, /(?<![_a-zA-Z])byteAt\(/);
    const run = (command: string, args: string[]) => spawnSync(command, args, {
      encoding: "utf8", timeout: 180_000, maxBuffer: 32 * 1024 * 1024,
    });
    const stage0 = run(process.execPath, [cli, "run", file]);
    assert.equal(stage0.status, 0, stage0.stderr);
    const parity = run(process.execPath, [cli, "check", file, "--native-frontend"]);
    assert.equal(parity.status, 0, parity.stderr);
    const native = run(process.execPath, [cli, "self-host-emit", file]);
    assert.equal(native.status, 0, native.stderr);
    const executable = resolve(directory, "native");
    const compiled = spawnSync("clang", ["-x", "c", "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror",
      "-fsanitize=undefined", "-fno-sanitize-recover=all", "-pthread", "-", "-o", executable], {
      input: native.stdout, encoding: "utf8", timeout: 30_000,
    });
    assert.equal(compiled.status, 0, compiled.stderr);
    const execution = run(executable, []);
    assert.equal(execution.status, 0, execution.stderr);
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 300_000);

test("requires exported module constants to state their public type", () => {
  const source = "export const ANSWER = 42;";
  const diagnostic = diagnostics(source, "/tmp/z-module-constant-inferred-export.zs")[0];
  assert.equal(diagnostic?.code, "Z0604");
  assert.match(diagnostic?.message ?? "", /exported module constant "ANSWER" requires an explicit type/);
  assert.match(diagnostic?.message ?? "", /help: write `export const ANSWER: Type/);
});

test("rejects runtime module initialization in the literal-only tier", () => {
  const source = `
    function loadAnswer(): i32 {
      return 42;
    }

    export const ANSWER: i32 = loadAnswer();
  `;
  const diagnostic = diagnostics(source, "/tmp/z-module-constant-runtime.zs")[0];
  assert.equal(diagnostic?.code, "Z0604");
  assert.match(diagnostic?.message ?? "", /requires a compile-time literal initializer in the first tier/);
  assert.match(diagnostic?.message ?? "", /note: module constants do not run initialization code and therefore introduce no module initialization order/);
});

test("surfaces module constants through hover and completion", () => {
  const directory = mkdtempSync("/tmp/z-module-constant-editor-");
  const valuesFile = resolve(directory, "values.zs");
  const mainFile = resolve(directory, "main.zs");
  try {
    const valuesSource = `
      export const ANSWER: i32 = 42;
      export const TITLE: String = "Z";
    `;
    writeFileSync(valuesFile, valuesSource);
    const source = `
      import values from "./values.zs";
      import { ANSWER as selected } from "./values.zs";

      const LOCAL_LIMIT = 8;

      function main(): i32 {
        return selected + LOCAL_LIMIT;
      }
    `;
    writeFileSync(mainFile, source);

    const declarationOffset = source.indexOf("LOCAL_LIMIT") + 1;
    assert.match(
      hover(source, mainFile, declarationOffset)?.contents.value ?? "",
      /const LOCAL_LIMIT: i32/,
    );

    const aliasOffset = source.lastIndexOf("selected") + 1;
    const aliasHover = hover(source, mainFile, aliasOffset)?.contents.value ?? "";
    assert.match(aliasHover, /const selected: i32/);
    assert.match(aliasHover, /Alias of `ANSWER` from `"\.\/values\.zs"`/);

    const localCompletionSource = source.replace("selected + LOCAL_LIMIT", "selected + LOCAL");
    const localCompletionOffset = localCompletionSource.indexOf("LOCAL;") + "LOCAL".length;
    assert.equal(
      completions(localCompletionSource, mainFile, localCompletionOffset)
        .find((item) => item.label === "LOCAL_LIMIT")?.detail,
      "const LOCAL_LIMIT: i32",
    );

    const namespaceCompletionSource = source.replace("selected + LOCAL_LIMIT", "values.AN + LOCAL_LIMIT");
    const namespaceCompletionOffset = namespaceCompletionSource.indexOf("values.AN") + "values.AN".length;
    const namespaceItem = completions(namespaceCompletionSource, mainFile, namespaceCompletionOffset)
      .find((item) => item.label === "ANSWER");
    assert.equal(namespaceItem?.detail, "const ANSWER: i32");

    const importCompletionSource = source.replace(
      "import { ANSWER as selected }",
      "import { TI }",
    );
    const importCompletionOffset = importCompletionSource.indexOf("TI }") + 2;
    assert.equal(
      completions(importCompletionSource, mainFile, importCompletionOffset)
        .find((item) => item.label === "TITLE")?.detail,
      "const TITLE: String",
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("owns a main-affine class in Once until the inferred lifetime leaves scope", () => {
  const directory = mkdtempSync("/tmp/z-once-lifetime-");
  const stateFile = resolve(directory, "state.zs");
  const mainFile = resolve(directory, "main.zs");
  try {
    writeFileSync(stateFile, `
      import console from "std/console";
      import { Once } from "std/sync";
      import { thread } from "std/thread";

      @thread(main)
      export class Application {
        readonly id: i32;

        deinit {
          console.log(\`released application \${this.id}\`);
        }
      }

      export const application: Once<Application> = Once<Application>();
    `);
    const source = `
      import { Application, application } from "./state.zs";
      import console from "std/console";

      function main(): i32 {
        {
          const lifetime = application.initialize(
            new Application({ id: 42 })
          );
          const current = application.get();
          if (current.id != 42) return 1;
        }
        return 0;
      }
    `;
    writeFileSync(mainFile, source);

    const generated = compileToC(source, mainFile);
    assert.match(generated, /Once/);
    assert.match(generated, /OnceLifetime/);

    const result = spawnSync(process.execPath, [cli, "run", mainFile], {
      encoding: "utf8",
    });
    assert.equal(result.status, 0, result.stderr);
    assert.equal(result.stdout, "released application 42\n");

    const native = spawnSync(
      process.execPath,
      [cli, "check", mainFile, "--native-frontend"],
      { encoding: "utf8" },
    );
    assert.equal(native.status, 0, native.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("traps when Once is read before initialization, after lifetime cleanup, or initialized twice", () => {
  const directory = mkdtempSync("/tmp/z-once-invariants-");
  const stateFile = resolve(directory, "state.zs");
  try {
    writeFileSync(stateFile, `
      import { Once } from "std/sync";
      import { thread } from "std/thread";

      @thread(main)
      export class Application {
        readonly id: i32;
      }

      export const application: Once<Application> = Once<Application>();
    `);

    const cases = new Map<string, { readonly source: string; readonly expected: RegExp }>([
      ["before", { source: `
        import { application } from "./state.zs";
        function main(): i32 {
          const current = application.get();
          return current.id;
        }
      `, expected: /Once<.*Application> has not been initialized/i }],
      ["after", { source: `
        import { Application, application } from "./state.zs";
        function main(): i32 {
          {
            const lifetime = application.initialize(
              new Application({ id: 1 })
            );
          }
          const current = application.get();
          return current.id;
        }
      `, expected: /Once<.*Application> lifetime has already closed/i }],
      ["duplicate", { source: `
        import { Application, application } from "./state.zs";
        function main(): i32 {
          const lifetime = application.initialize(
            new Application({ id: 1 })
          );
          const duplicate = application.initialize(
            new Application({ id: 2 })
          );
          return 0;
        }
      `, expected: /Once<.*Application> is already initialized and cannot reinitialize/i }],
      ["reinitialize", { source: `
        import { Application, application } from "./state.zs";
        function main(): i32 {
          {
            const lifetime = application.initialize(
              new Application({ id: 1 })
            );
          }
          const second = application.initialize(
            new Application({ id: 2 })
          );
          return 0;
        }
      `, expected: /Once<.*Application> lifetime has already closed and cannot reinitialize/i }],
    ]);

    for (const [name, current] of cases) {
      const file = resolve(directory, `${name}.zs`);
      writeFileSync(file, current.source);
      const result = spawnSync(process.execPath, [cli, "run", file], {
        encoding: "utf8",
      });
      assert.notEqual(result.status, 0, `${name} unexpectedly succeeded`);
      assert.match(result.stderr, current.expected);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("observes synchronized Once lifecycle state without weakening its invariants", () => {
  const directory = mkdtempSync("/tmp/z-once-state-");
  const file = resolve(directory, "main.zs");
  try {
    const source = `
      import { Once, OnceState } from "std/sync";
      import { thread } from "std/thread";

      @thread(main)
      class Application {
        readonly id: i32;
      }

      const application = Once<Application>();

      function observedState(): OnceState {
        return application.state();
      }

      function stateCode(): i32 {
        return match (observedState()) {
          empty => 0;
          initialized => 1;
          closed => 2;
        };
      }

      function main(): i32 {
        if (stateCode() != 0) return 1;
        {
          const lifetime = application.initialize(
            new Application({ id: 42 })
          );
          if (stateCode() != 1) return 2;
          const explicit = OnceState.initialized;
          const explicitCode = match (explicit) {
            empty => 0;
            initialized => 1;
            closed => 2;
          };
          if (explicitCode != 1) return 3;
        }
        return stateCode() == 2 ? 0 : 4;
      }
    `;
    writeFileSync(file, source);

    const result = spawnSync(process.execPath, [cli, "run", file], {
      encoding: "utf8",
    });
    assert.equal(result.status, 0, result.stderr);

    const native = spawnSync(
      process.execPath,
      [cli, "check", file, "--native-frontend"],
      { encoding: "utf8" },
    );
    assert.equal(native.status, 0, native.stderr);

    assert.match(
      hover(source, file, source.indexOf("OnceState }") + 1)?.contents.value ?? "",
      /enum OnceState \{ empty, initialized, closed \}.*lifecycle snapshot/s,
    );
    assert.match(
      hover(source, file, source.indexOf("application.state") + "application.".length + 1)?.contents.value ?? "",
      /state\(\): OnceState.*synchronized lifecycle snapshot/s,
    );

    const memberSource = source.replace(
      "return application.state();",
      "return application.sta;",
    );
    const memberOffset = memberSource.indexOf("application.sta")
      + "application.sta".length;
    assert.match(
      completions(memberSource, file, memberOffset)
        .find((item) => item.label === "state")?.detail ?? "",
      /state\(\): OnceState/,
    );

    const variantSource = source.replace(
      "OnceState.initialized",
      "OnceState.ini",
    );
    const variantOffset = variantSource.indexOf("OnceState.ini")
      + "OnceState.ini".length;
    assert.equal(
      completions(variantSource, file, variantOffset)
        .some((item) => item.label === "initialized"),
      true,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("keeps a class retained by get alive after its Once lifetime closes", () => {
  const directory = mkdtempSync("/tmp/z-once-retained-get-");
  const mainFile = resolve(directory, "main.zs");
  try {
    const source = `
      import { Once } from "std/sync";
      import { thread } from "std/thread";

      @thread(main)
      class Application {
        readonly id: i32;
      }

      const application = Once<Application>();

      @thread(main)
      function retainApplication(): Application {
        const lifetime = application.initialize(
          new Application({ id: 42 })
        );
        const current = application.get();
        return current;
      }

      function main(): i32 {
        const retained = retainApplication();
        return retained.id - 42;
      }
    `;
    writeFileSync(mainFile, source);

    const result = spawnSync(process.execPath, [cli, "run", mainFile], {
      encoding: "utf8",
    });
    assert.equal(result.status, 0, result.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("cleans a Once lifetime when an async frame throws", () => {
  const directory = mkdtempSync("/tmp/z-once-async-cleanup-");
  const mainFile = resolve(directory, "main.zs");
  try {
    const source = `
      import console from "std/console";
      import { Once } from "std/sync";
      import { thread } from "std/thread";

      struct StartupError {
        code: i32;
      }

      @thread(main)
      class Application {
        readonly id: i32;

        deinit {
          console.log(\`released async application \${this.id}\`);
        }
      }

      const application = Once<Application>();

      @thread(main)
      async function failAfterPublish(): i32 throws StartupError {
        const lifetime = application.initialize(
          new Application({ id: 42 })
        );
        throw StartupError({ code: 7 });
      }

      @thread(main)
      async function main(): i32 {
        const outcome = attempt await failAfterPublish();
        return match (outcome) {
          success(value) => value + 1;
          failure(error) => error.code - 7;
        };
      }
    `;
    writeFileSync(mainFile, source);

    const result = spawnSync(process.execPath, [cli, "run", mainFile], {
      encoding: "utf8",
    });
    assert.equal(result.status, 0, result.stderr);
    assert.equal(result.stdout, "released async application 42\n");
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("leaves Once empty when evaluating its class value throws", () => {
  const directory = mkdtempSync("/tmp/z-once-construction-failure-");
  const mainFile = resolve(directory, "main.zs");
  try {
    const source = `
      import { Once } from "std/sync";
      import { thread } from "std/thread";

      struct StartupError {
        code: i32;
      }

      @thread(main)
      class Application {
        readonly id: i32;

        constructor(id: i32, shouldFail: boolean) throws StartupError {
          if (shouldFail) throw StartupError({ code: id });
          this.id = id;
        }
      }

      const application = Once<Application>();

      @thread(main)
      function initializeFailure(): void throws StartupError {
        const value = try new Application(7, true);
        const lifetime = application.initialize(move value);
      }

      @thread(main)
      function initializeSuccessfully(): i32 throws StartupError {
        const ready = try new Application(42, false);
        const lifetime = application.initialize(move ready);
        const current = application.get();
        return current.id - 42;
      }

      function main(): i32 {
        const attempted = attempt initializeFailure();
        const failedBeforeInitialization = match (attempted) {
          success => false;
          failure(error) => error.code == 7;
        };
        if (!failedBeforeInitialization) return 1;

        const initialized = attempt initializeSuccessfully();
        return match (initialized) {
          success(value) => value;
          failure(error) => error.code;
        };
      }
    `;
    writeFileSync(mainFile, source);

    const result = spawnSync(process.execPath, [cli, "run", mainFile], {
      encoding: "utf8",
    });
    assert.equal(result.status, 0, result.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("restricts Once to main-lifecycle or safely shareable classes", () => {
  const structSource = `
    import { Once } from "std/sync";
    struct Application { id: i32; }
    const application = Once<Application>();
    function main(): i32 { return 0; }
  `;
  assert.match(
    diagnostics(structSource, "/tmp/z-once-struct.zs")[0]?.message ?? "",
    /Once<T>.*thread\.main-lifecycle or safely shareable Z class/i,
  );

  const ordinaryClassSource = `
    import { Once } from "std/sync";
    class Application { readonly id: i32; }
    const application = Once<Application>();
    function main(): i32 {
      const application = new Application({ id: 42 });
      return application.id - 42;
    }
  `;
  assert.deepEqual(
    diagnostics(
      ordinaryClassSource,
      "/tmp/z-once-ordinary-class.zs",
    ),
    [],
  );

  const storedHandleSource = `
    import { Once } from "std/sync";
    import { thread } from "std/thread";

    @thread(main)
    class Controller {
      readonly id: i32;
    }

    class Application {
      readonly controller: Controller;
    }

    const application = Once<Application>();
    function main(): i32 { return 0; }
  `;
  assert.match(
    diagnostics(
      storedHandleSource,
      "/tmp/z-once-stored-handle.zs",
    )[0]?.message ?? "",
    /Once<T>.*thread\.main-lifecycle or safely shareable Z class/i,
  );

  const inheritedValueAffinitySource = `
    import { Once } from "std/sync";
    import { thread } from "std/thread";

    struct WindowState {
      @thread(main)
      id: i32;
    }

    class Application {
      readonly state: WindowState;
    }

    const application = Once<Application>();
    function main(): i32 { return 0; }
  `;
  assert.equal(
    diagnostics(
      inheritedValueAffinitySource,
      "/tmp/z-once-inherited-value-affinity.zs",
    ).length,
    0,
  );

  const offMainSource = `
    import { Once } from "std/sync";
    import { thread } from "std/thread";

    @thread(main)
    class Application {
      readonly id: i32;
    }

    const application = Once<Application>();

    function inspect(): i32 {
      const current = application.get();
      return current.id;
    }

    function main(): i32 { return 0; }
  `;
  const diagnostic = diagnostics(
    offMainSource,
    "/tmp/z-once-off-main.zs",
  )[0];
  assert.equal(diagnostic?.code, "Z0711");
  assert.match(
    diagnostic?.message ?? "",
    /field "Application\.id".*requires thread\.main executor context/i,
  );
});

test("retrieves a mixed-affinity Once identity on a worker and routes final cleanup to main", () => {
  const directory = mkdtempSync("/tmp/z-once-worker-get-");
  const mainFile = resolve(directory, "main.zs");
  try {
    const source = `
      import { Mutex, Once } from "std/sync";
      import { thread } from "std/thread";

      struct State {
        value: i32;
      }

      class Application {
        readonly state: Mutex<State>;

        @thread(main)
        windowId: i32;

        function value(): i32 {
          return this.state.withLock(
            (in state): i32 => state.value
          );
        }

        @thread(main)
        function window(): i32 {
          return this.windowId;
        }
      }

      const application = Once<Application>();

      function currentApplication(): Application {
        return application.get();
      }

      @thread(main)
      async function main(): i32 {
        const lifetime = application.initialize(
          new Application({
            state: Mutex(State({ value: 42 })),
            windowId: 7
          })
        );
        const worker = thread.spawn((): i32 => {
          const current = currentApplication();
          return current.value();
        });
        const value = await worker;
        const current = currentApplication();
        return value - current.window() - 35;
      }
    `;
    writeFileSync(mainFile, source);

    const generated = compileToC(source, mainFile);
    assert.match(generated, /pthread_mutex_lock|AcquireSRWLockShared/);
    assert.match(generated, /__atomic_add_fetch/);
    assert.match(generated, /z_async_release_from_thread/);
    assert.match(generated, /z_executor_bound_release_enqueue/);
    assert.match(generated, /finalize_on_executor/);

    const result = spawnSync(process.execPath, [cli, "run", mainFile], {
      encoding: "utf8",
    });
    assert.equal(result.status, 0, result.stderr);

    const native = spawnSync(
      process.execPath,
      [cli, "check", mainFile, "--native-frontend"],
      { encoding: "utf8" },
    );
    assert.equal(native.status, 0, native.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("tracks one canonical ARC identity through a transparent Once accessor", () => {
  const directory = mkdtempSync("/tmp/z-once-accessor-identity-");
  const stateFile = resolve(directory, "state.zs");
  const mainFile = resolve(directory, "main.zs");
  try {
    writeFileSync(stateFile, `
      import { Once } from "std/sync";
      import { thread } from "std/thread";

      export class Application {
        value: i32;

        @thread(main)
        marker: i32;

        @thread(main)
        function increment(inout this): void {
          this.value = this.value + 1;
        }

        @thread(main)
        function read(): i32 {
          return this.value;
        }
      }

      const application = Once<Application>();
      const previewApplicationCell = Once<Application>();

      export function currentApplication(): Application {
        return application.get();
      }

      export function previewApplication(): Application {
        return previewApplicationCell.get();
      }
    `);
    const source = `
      import { thread } from "std/thread";
      import {
        Application,
        currentApplication,
        previewApplication,
      } from "./state.zs";

      @thread(main)
      function updateAndInspect(
        inout updated: Application,
        in observed: Application
      ): i32 {
        updated.increment();
        return observed.read();
      }

      @thread(main)
      function main(): i32 {
        let primary = currentApplication();
        const alias = currentApplication();
        return updateAndInspect(inout primary, alias);
      }
    `;
    writeFileSync(mainFile, source);

    const diagnostic = diagnostics(source, mainFile)[0];
    assert.equal(diagnostic?.code, "Z0306");
    assert.match(
      diagnostic?.message ?? "",
      /overlapping inout and in uses of ARC aliases "primary" and "alias"/,
    );

    const sequential = source.replace(
      "return updateAndInspect(inout primary, alias);",
      "primary.increment();\n        return alias.read();",
    );
    assert.doesNotThrow(() => compileToC(sequential, mainFile));

    const distinctCells = source.replace(
      "const alias = currentApplication();",
      "const alias = previewApplication();",
    );
    assert.doesNotThrow(() => compileToC(distinctCells, mainFile));
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("keeps Once cell identity confined to its declaring module constant", () => {
  const prelude = `
    import { Once } from "std/sync";
    import { thread } from "std/thread";

    @thread(main)
    class Application {
      readonly id: i32;
    }

    const application = Once<Application>();
  `;
  const cases = new Map<string, string>([
    ["parameter", `
      function inspect(root: Once<Application>): i32 { return 0; }
      function main(): i32 { return 0; }
    `],
    ["return", `
      function expose(): Once<Application> { return application; }
      function main(): i32 { return 0; }
    `],
    ["field", `
      struct Holder {
        root: Once<Application>;
      }
      function main(): i32 { return 0; }
    `],
    ["local", `
      function main(): i32 {
        const alias: Once<Application> = application;
        return 0;
      }
    `],
  ]);

  for (const [name, body] of cases) {
    const diagnostic = diagnostics(
      `${prelude}\n${body}`,
      `/tmp/z-once-${name}-storage.zs`,
    )[0];
    assert.match(
      diagnostic?.message ?? "",
      /Once(?:<T>|<Application>).*?(?:only.*module.*const|cannot.*(?:parameter|return|field|local|storage))/i,
    );
  }
});

test("keeps OnceLifetime payloads main-affine and emits their standalone ABI shape", () => {
  const invalid = `
    import { OnceLifetime } from "std/sync";
    function pass(value: OnceLifetime<i32>): OnceLifetime<i32> {
      return move value;
    }
    function main(): i32 { return 0; }
  `;
  assert.match(
    diagnostics(invalid, "/tmp/z-once-lifetime-invalid.zs")[0]?.message ?? "",
    /OnceLifetime<T>.*thread\.main-lifecycle or safely shareable Z class/i,
  );

  const valid = `
    import { OnceLifetime } from "std/sync";
    import { thread } from "std/thread";

    @thread(main)
    class Application {
      readonly id: i32;
    }

    @thread(main)
    function pass(
      value: OnceLifetime<Application>
    ): OnceLifetime<Application> {
      return move value;
    }

    function main(): i32 {
      const application = new Application({ id: 42 });
      return application.id - 42;
    }
  `;
  const directory = mkdtempSync("/tmp/z-once-lifetime-standalone-");
  const file = resolve(directory, "main.zs");
  try {
    writeFileSync(file, valid);
    const generated = compileToC(valid, file);
    assert.match(generated, /typedef struct Z_OnceLifetime_Application/);
    assert.match(generated, /z_once_lifetime_Application_deinit/);
    const result = spawnSync(process.execPath, [cli, "run", file], {
      encoding: "utf8",
    });
    assert.equal(result.status, 0, result.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("canonicalizes generic and aliased main-affine class payloads", () => {
  const directory = mkdtempSync("/tmp/z-once-generic-alias-");
  const file = resolve(directory, "main.zs");
  try {
    const source = `
      import { Once } from "std/sync";
      import { thread } from "std/thread";

      @thread(main)
      class Root<T> {
        readonly value: T;
      }

      type ApplicationRoot = Root<i32>;
      const root = Once<ApplicationRoot>();

      function main(): i32 {
        const lifetime = root.initialize(
          new Root<i32>({ value: 42 })
        );
        const current = root.get();
        return current.value - 42;
      }
    `;
    writeFileSync(file, source);
    const result = spawnSync(process.execPath, [cli, "run", file], {
      encoding: "utf8",
    });
    assert.equal(result.status, 0, result.stderr);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("requires named Once values to move into initialize and makes its lifetime move-only", () => {
  const missingMove = `
    import { Once } from "std/sync";
    import { thread } from "std/thread";

    @thread(main)
    class Application {
      readonly id: i32;
    }

    const application = Once<Application>();

    function main(): i32 {
      const value = new Application({ id: 42 });
      const lifetime = application.initialize(value);
      return 0;
    }
  `;
  assert.match(
    diagnostics(missingMove, "/tmp/z-once-missing-move.zs")[0]?.message ?? "",
    /initialize.*move value|pass.*move value/i,
  );

  const copiedLifetime = missingMove
    .replace(
      "application.initialize(value)",
      "application.initialize(move value)",
    )
    .replace(
      "return 0;",
      "const copied = copy lifetime;\n      return 0;",
    );
  assert.match(
    diagnostics(
      copiedLifetime,
      "/tmp/z-once-copy-lifetime.zs",
    )[0]?.message ?? "",
    /OnceLifetime<Application>.*move-only|cannot copy.*OnceLifetime/i,
  );

  const discardedLifetime = missingMove
    .replace(
      "const lifetime = application.initialize(value);",
      "application.initialize(move value);",
    );
  assert.match(
    diagnostics(
      discardedLifetime,
      "/tmp/z-once-discarded-lifetime.zs",
    )[0]?.message ?? "",
    /ownership-bearing value must be bound or transferred|cleanup-bearing return value|OnceLifetime<Application>.*must be owned/i,
  );
});

test("surfaces Once imports, aliases, members, and inferred lifetimes in the editor", () => {
  const directory = mkdtempSync("/tmp/z-once-editor-");
  const stateFile = resolve(directory, "state.zs");
  const mainFile = resolve(directory, "main.zs");
  try {
    writeFileSync(stateFile, `
      import { Once } from "std/sync";
      import { thread } from "std/thread";

      @thread(main)
      export class Application {
        readonly id: i32;
      }

      export const application: Once<Application> = Once<Application>();
    `);
    const source = `
      import state from "./state.zs";
      import { application as root, Application } from "./state.zs";

      function main(): i32 {
        const lifetime = root.initialize(
          new Application({ id: 42 })
        );
        const current = root.get();
        const namespaced = state.application.get();
        return current.id - namespaced.id;
      }
    `;
    writeFileSync(mainFile, source);

    const result = spawnSync(process.execPath, [cli, "run", mainFile], {
      encoding: "utf8",
    });
    assert.equal(result.status, 0, result.stderr);

    assert.match(
      hover(
        source,
        mainFile,
        source.indexOf("root.initialize") + 1,
      )?.contents.value ?? "",
      /const root: Once<Application>.*Alias of `application`/s,
    );
    assert.match(
      hover(
        source,
        mainFile,
        source.indexOf("initialize") + 1,
      )?.contents.value ?? "",
      /@thread\(main\) initialize\(move value: Application\): OnceLifetime<Application>/,
    );
    assert.match(
      hover(
        source,
        mainFile,
        source.indexOf("lifetime =") + 1,
      )?.contents.value ?? "",
      /lifetime: OnceLifetime<Application>/,
    );
    assert.match(
      hover(
        source,
        mainFile,
        source.indexOf("current =") + 1,
      )?.contents.value ?? "",
      /current: Application/,
    );

    const memberSource = source.replace("const current = root.get()", "const current = root.ge");
    const memberOffset = memberSource.indexOf("root.ge") + "root.ge".length;
    const getItem = completions(memberSource, mainFile, memberOffset)
      .find((item) => item.label === "get");
    assert.match(getItem?.detail ?? "", /get\(\): Application/);
    assert.doesNotMatch(getItem?.detail ?? "", /@thread\(main\)/);

    assert.match(
      hover(
        source,
        mainFile,
        source.indexOf("root.get") + "root.".length + 1,
      )?.contents.value ?? "",
      /get\(\): Application.*synchronized retrieval from any Z-managed thread/s,
    );

    const namespaceSource = source.replace(
      "state.application.get()",
      "state.appl",
    );
    const namespaceOffset = namespaceSource.indexOf("state.appl")
      + "state.appl".length;
    const applicationItem = completions(
      namespaceSource,
      mainFile,
      namespaceOffset,
    ).find((item) => item.label === "application");
    assert.match(
      applicationItem?.detail ?? "",
      /const application: Once<Application>/,
    );
    assert.match(applicationItem?.detail ?? "", /thread\.main/);

    const importSource = `
      import { On } from "std/sync";
      function main(): i32 { return 0; }
    `;
    const importOffset = importSource.indexOf("On }") + 2;
    assert.equal(
      completions(importSource, mainFile, importOffset)
        .find((item) => item.label === "Once")?.kind,
      22,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});
