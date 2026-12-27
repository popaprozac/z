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
  renameSync,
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
import type {
  ForeignFunctionDeclaration,
  ForeignModuleDeclarations,
  ImportDeclaration,
} from "./support/bootstrap.ts";

test("keeps labeled arguments reserved for Objective-C selectors", () => {
  const source = `
    function identity(value: i32): i32 { return value; }
    function main(): i32 { return identity(value: 1); }
  `;
  assert.throws(
    () => compileToC(source, "labeled-native-call.zs"),
    /labeled arguments are currently supported only for Objective-C method calls/,
  );
});

test("invalidates shared editor analysis when source or an imported module changes", () => {
  const directory = mkdtempSync("/tmp/z-editor-analysis-cache-");
  const dependencyFile = resolve(directory, "dependency.zs");
  const entryFile = resolve(directory, "main.zs");
  const entry = `
    import { value } from "./dependency.zs";
    function main(): i32 { return value(); }
  `;
  try {
    writeFileSync(dependencyFile, `export function value(): i32 { return 1; }`);
    writeFileSync(entryFile, entry);
    assert.deepEqual(diagnostics(entry, entryFile), []);
    // Hover and semantic tokens reuse the successful graph built above.
    assert.match(hover(entry, entryFile, entry.indexOf("value()") + 2)?.contents.value ?? "", /value/);
    assert.ok(semanticTokens(entry, entryFile).data.length > 0);

    writeFileSync(dependencyFile, `export function value(): String { return "changed"; }`);
    const future = new Date(Date.now() + 2_000);
    utimesSync(dependencyFile, future, future);
    assert.match(diagnostics(entry, entryFile)[0]?.message ?? "", /expected i32, found String/);
    // A newly broken dependency must not blank editor information from this
    // unchanged document while the diagnostic is being fixed.
    assert.match(hover(entry, entryFile, entry.indexOf("value()") + 2)?.contents.value ?? "", /value\(\): i32/);
    assert.ok(semanticTokens(entry, entryFile).data.length > 0);

    writeFileSync(dependencyFile, `export function value(): i32 { return 2; }`);
    const repairedDependency = new Date(Date.now() + 4_000);
    utimesSync(dependencyFile, repairedDependency, repairedDependency);
    assert.deepEqual(diagnostics(entry, entryFile), []);

    const repaired = entry.replace("function main(): i32", "function inspect(): i32");
    assert.deepEqual(diagnostics(repaired, entryFile), []);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("keeps syntax classifications and local hover available after a semantic error", () => {
  const source = `
    trait Named {}

    function broken(): i32 {
      return "wrong";
    }

    function healthy<T: Named>(name: String, service: T): String {
      const snapshot = copy name;
      return snapshot;
    }
  `;
  const fileName = resolve(projectRoot, "error-recovery-editor.zs");
  assert.match(diagnostics(source, fileName)[0]?.message ?? "", /expected i32, found String/);

  const tokens = decodeSemanticTokens(semanticTokens(source, fileName).data);
  const tokenAt = (text: string, offset: number, type: (typeof semanticTokenTypes)[number]) => {
    const position = positionForOffset(source, offset);
    assert.ok(tokens.some((token) => (
      token.line === position.line
      && token.character === position.character
      && token.length === text.length
      && semanticTokenTypes[token.type] === type
    )), `expected ${JSON.stringify(text)} at ${position.line + 1}:${position.character + 1} to remain ${type}`);
  };

  const healthyOffset = source.indexOf("healthy");
  const typeParameterOffset = source.indexOf("T: Named");
  const stringOffset = source.indexOf("name: String") + "name: ".length;
  const nameOffset = source.indexOf("name: String");
  const serviceTypeOffset = source.indexOf("service: T") + "service: ".length;
  const copyOffset = source.indexOf("copy name");
  const copiedNameOffset = copyOffset + "copy ".length;

  tokenAt("healthy", healthyOffset, "function");
  tokenAt("T", typeParameterOffset, "typeParameter");
  tokenAt("String", stringOffset, "type");
  tokenAt("name", nameOffset, "parameter");
  tokenAt("T", serviceTypeOffset, "typeParameter");
  tokenAt("copy", copyOffset, "keyword");
  tokenAt("name", copiedNameOffset, "parameter");

  assert.match(hover(source, fileName, healthyOffset + 2)?.contents.value ?? "", /function healthy<T: Named>/);
  assert.match(hover(source, fileName, stringOffset + 2)?.contents.value ?? "", /owned UTF-8 value/);
  assert.match(hover(source, fileName, nameOffset + 2)?.contents.value ?? "", /name: String/);
  assert.match(hover(source, fileName, serviceTypeOffset)?.contents.value ?? "", /T: Named/);
});

test("leaves identifiers that a failed analysis did not resolve to the grammar", () => {
  const valid = `
    class Events {
      count: i32;
    }
    function track(events: Events): i32 {
      const tracked = new Events({ count: events.count });
      return tracked.count;
    }
  `;
  const fileName = resolve(projectRoot, "failed-analysis-tokens.zs");
  const kindAt = (source: string, text: string, skip = 0) => {
    const position = positionForOffset(source, source.indexOf(text) + skip);
    const token = decodeSemanticTokens(semanticTokens(source, fileName).data)
      .find((item) => item.line === position.line && item.character === position.character);
    return token ? semanticTokenTypes[token.type] : undefined;
  };
  assert.deepEqual(diagnostics(valid, fileName), []);
  assert.equal(kindAt(valid, "Events({"), "class");
  assert.equal(kindAt(valid, "events.count", "events.".length), "property");
  assert.equal(kindAt(valid, "track("), "function");

  // A parse error leaves only what the tokens themselves establish.
  const unparsed = valid.replace(
    "return tracked.count;",
    "const delegate = objc.adapt<WebKit.NSWindowDelegate>(tracked);\n      return tracked.count +;",
  );
  assert.ok(diagnostics(unparsed, fileName).length > 0);
  for (const text of ["Events({", "adapt", "WebKit", "NSWindowDelegate"]) assert.equal(kindAt(unparsed, text), undefined, text);
  assert.equal(kindAt(unparsed, "events.count", "events.".length), undefined);
  assert.equal(kindAt(unparsed, "track("), "function");
  assert.equal(kindAt(unparsed, "Events {"), "class");

  // A semantic error keeps declarations, but a member needs its receiver's type.
  const unchecked = valid.replace("return tracked.count;", 'return "wrong";');
  assert.match(diagnostics(unchecked, fileName)[0]?.message ?? "", /expected i32, found String/);
  assert.equal(kindAt(unchecked, "Events({"), "class");
  assert.equal(kindAt(unchecked, "events.count", "events.".length), undefined);
});

test("highlights and explains wildcard match arms", () => {
  const source = `
    enum Value { number i32, empty, }
    function inspect(value: Value): i32 {
      return match (value) {
        number(number) => number;
        _ => 0;
      };
    }
  `;
  const fileName = resolve(projectRoot, "wildcard-editor.zs");
  const offset = source.indexOf("_ =>") + 1;
  assert.match(
    hover(source, fileName, offset)?.contents.value ?? "",
    /wildcard match arm; matches every remaining case/,
  );
  const tokens = decodeSemanticTokens(semanticTokens(source, fileName).data);
  const wildcardLine = source.slice(0, source.indexOf("_ =>")).split("\n").length - 1;
  assert.ok(tokens.some((token) => (
    token.line === wildcardLine
    && semanticTokenTypes[token.type] === "keyword"
  )));
});

test("keeps service-style callable registries clean across diagnostics, hover, completion, and tokens", () => {
  const directory = mkdtempSync("/tmp/z-service-editor-");
  const contractFile = resolve(directory, "service-contract.zs");
  const servicesFile = resolve(directory, "services.zs");
  const contract = `
    import { Map } from "std/collections";
    import { thread } from "std/thread";

    export struct Invocation { method: String; }
    export enum Outcome {
      success String,
      failure String,
    }
    export type Handler =
      @thread(any) (in invocation: Invocation) => Outcome;
    export struct Registry { handlers: Map<String, Handler>; }
    export function createRegistry(): Registry {
      return Registry({ handlers: Map<String, Handler>() });
    }
  `;
  const services = `
    import {
      Handler,
      Invocation,
      Outcome,
      Registry,
      createRegistry as makeRegistry,
    } from "./service-contract.zs";
    import { Map } from "std/collections";
    import { thread } from "std/thread";

    @thread(any)
    function invokeAny(in invocation: Invocation): Outcome {
      return Outcome.success(copy invocation.method);
    }

    export function createHandler(): Handler {
      return move (in invocation: Invocation): Outcome => invokeAny(in invocation);
    }

    export struct Builder {
      registry: Registry;

      function freeze(move this): Services {
        return new Services({ handlers: this.registry.handlers.freeze() });
      }
    }

    export readonly class Services {
      readonly handlers: readonly Map<String, Handler>;

      function invoke(in invocation: Invocation): Outcome {
        const found = this.handlers.get(invocation.method);
        return match (in found) {
          some(handler) => handler(in invocation);
          none => Outcome.failure("UNKNOWN_METHOD");
        };
      }
    }

    export function createBuilder(): Builder {
      return Builder({ registry: makeRegistry() });
    }
  `;
  try {
    writeFileSync(contractFile, contract);
    writeFileSync(servicesFile, services);

    assert.deepEqual(diagnostics(contract, contractFile), []);
    assert.deepEqual(diagnostics(services, servicesFile), []);

    const successOffset = contract.indexOf("success String") + 2;
    assert.match(
      hover(contract, contractFile, successOffset)?.contents.value ?? "",
      /Outcome\.success\(String\)/,
    );
    const handlerFieldOffset = services.indexOf("handlers: this.registry") + 2;
    const handlerFieldHover = hover(services, servicesFile, handlerFieldOffset)?.contents.value ?? "";
    assert.match(handlerFieldHover, /readonly Map<String, Handler>/);
    assert.doesNotMatch(handlerFieldHover, /__z_/);

    const someOffset = services.indexOf("some(handler)") + 2;
    const someHover = hover(services, servicesFile, someOffset)?.contents.value ?? "";
    assert.match(someHover, /Option<@thread\(any\) .*Invocation.*Outcome>\.some/s);
    assert.doesNotMatch(someHover, /__z_/);

    const freezeOffset = services.indexOf("freeze(move this)") + 2;
    assert.match(
      hover(services, servicesFile, freezeOffset)?.contents.value ?? "",
      /freeze\(move this\): Services/,
    );
    const moveOffset = services.indexOf("move this");
    assert.match(
      hover(services, servicesFile, moveOffset + 2)?.contents.value ?? "",
      /consumes this value-struct receiver/,
    );

    const completionSource = services.replace(
      "const found = this.handlers.get(invocation.method);",
      "this.handlers.;\n        const found = this.handlers.get(invocation.method);",
    );
    const completionOffset = completionSource.indexOf("this.handlers.") + "this.handlers.".length;
    const getCompletion = completions(completionSource, servicesFile, completionOffset)
      .find((item) => item.label === "get");
    assert.match(getCompletion?.detail ?? "", /@thread\(any\) .*Invocation.*Outcome/s);
    assert.doesNotMatch(getCompletion?.detail ?? "", /__z_/);

    const contractTokens = decodeSemanticTokens(semanticTokens(contract, contractFile).data);
    const successPosition = positionForOffset(contract, contract.indexOf("success String"));
    assert.ok(contractTokens.some((token) => (
      token.line === successPosition.line
      && token.character === successPosition.character
      && semanticTokenTypes[token.type] === "enumMember"
      && token.modifiers === 1
    )));

    const importedHandler = services.indexOf("Handler,") + 2;
    assert.match(definition(services, `file://${servicesFile}`, importedHandler)?.uri ?? "", /service-contract\.zs$/);
    const importedCreateRegistry = services.indexOf("createRegistry as");
    const aliasedMakeRegistry = services.indexOf("makeRegistry,");
    const calledMakeRegistry = services.lastIndexOf("makeRegistry()");
    const serviceTokens = decodeSemanticTokens(semanticTokens(services, servicesFile).data);
    for (const offset of [importedCreateRegistry, aliasedMakeRegistry, calledMakeRegistry]) {
      const position = positionForOffset(services, offset);
      assert.ok(serviceTokens.some((token) => (
        token.line === position.line
        && token.character === position.character
        && semanticTokenTypes[token.type] === "function"
      )));
    }
    assert.match(hover(services, servicesFile, importedCreateRegistry + 2)?.contents.value ?? "", /function createRegistry/);
    assert.match(hover(services, servicesFile, calledMakeRegistry + 2)?.contents.value ?? "", /Alias of `createRegistry`/);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("keeps generic service methods fully classified in source and hover signatures", () => {
  const directory = mkdtempSync("/tmp/z-generic-service-editor-");
  const fileName = resolve(directory, "services.zs");
  const source = `
    import { thread } from "std/thread";
    import { Mutex } from "std/sync";

    internal type AsyncHandler =
      @thread(any) async (in invocation: String) => String;

    trait Service {}
    trait ServiceLifecycle {}

    struct State {
      active: boolean = false;
    }

    class Holder<T> {
      readonly state: Mutex<State>;

      function isActive(): boolean {
        return this.state.withLock(
          (in state): boolean => state.active
        );
      }
    }

    internal struct Routes {
      function register<T: Service>(
        inout this,
        name: String,
        service: T
      ): void {}
    }

    export struct ApplicationServicesBuilder {
      internal routes: Routes;

      @thread(main)
      internal function registerGeneratedWithLifecycle<
        T: Service & ServiceLifecycle
      >(
        inout this,
        name: String,
        service: T
      ): void {
        this.routes.register(move name, service);
      }
    }
  `;
  try {
    writeFileSync(resolve(directory, "z.json"), JSON.stringify({
      package: { name: "generic-service-editor", version: "0.1.0" },
      library: { entry: "services.zs" },
    }));
    writeFileSync(fileName, source);
    assert.deepEqual(diagnostics(source, fileName), []);

    const tokens = decodeSemanticTokens(semanticTokens(source, fileName).data);
    const tokenAt = (text: string, offset: number, type: (typeof semanticTokenTypes)[number]) => {
      const position = positionForOffset(source, offset);
      assert.ok(tokens.some((token) => (
        token.line === position.line
        && token.character === position.character
        && token.length === text.length
        && semanticTokenTypes[token.type] === type
      )), `expected ${JSON.stringify(text)} at ${position.line + 1}:${position.character + 1} to be ${type}`);
    };

    const methodOffset = source.indexOf("registerGeneratedWithLifecycle");
    const invocationOffset = source.indexOf("invocation: String");
    const constraintOffset = source.indexOf("ServiceLifecycle");
    const typeParameterOffset = source.indexOf("T: Service & ServiceLifecycle");
    const stringOffset = source.indexOf("name: String", methodOffset) + "name: ".length;
    const nameOffset = source.indexOf("name: String", methodOffset);
    const serviceOffset = source.indexOf("service: T", methodOffset);
    const threadOffset = source.indexOf("@thread(main)") + "@".length;
    const mainOffset = threadOffset + "thread(".length;
    const thisOffset = source.indexOf("this.routes", methodOffset);
    const routesOffset = thisOffset + "this.".length;
    const moveOffset = source.indexOf("move name", methodOffset);
    const movedNameOffset = moveOffset + "move ".length;

    tokenAt("registerGeneratedWithLifecycle", methodOffset, "method");
    tokenAt("invocation", invocationOffset, "parameter");
    tokenAt("T", typeParameterOffset, "typeParameter");
    tokenAt("ServiceLifecycle", constraintOffset, "interface");
    tokenAt("String", stringOffset, "type");
    tokenAt("name", nameOffset, "parameter");
    tokenAt("service", serviceOffset, "parameter");
    tokenAt("thread", threadOffset, "modifier");
    tokenAt("main", mainOffset, "property");
    tokenAt("this", thisOffset, "keyword");
    tokenAt("routes", routesOffset, "property");
    tokenAt("move", moveOffset, "keyword");
    tokenAt("name", movedNameOffset, "parameter");

    const methodHover = hover(source, fileName, methodOffset + 2)?.contents.value ?? "";
    assert.match(methodHover, /```z\n@thread\(main\) internal function registerGeneratedWithLifecycle<T: Service & ServiceLifecycle>/);
    assert.match(methodHover, /name: String, service: T\): void/);
    assert.match(hover(source, fileName, invocationOffset + 2)?.contents.value ?? "", /in invocation: String/);
    assert.match(hover(source, fileName, stringOffset + 2)?.contents.value ?? "", /owned UTF-8 value/);
    assert.match(hover(source, fileName, nameOffset + 2)?.contents.value ?? "", /name: String/);
    assert.match(hover(source, fileName, moveOffset + 2)?.contents.value ?? "", /move String -> String/);
    assert.match(hover(source, fileName, typeParameterOffset)?.contents.value ?? "", /T: Service & ServiceLifecycle/);
    const activeOffset = source.indexOf("state.active") + "state.".length;
    assert.match(hover(source, fileName, activeOffset + 2)?.contents.value ?? "", /active: boolean/);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("keeps package diagnostics and definitions available past native-only async lowering", () => {
  const directory = mkdtempSync("/tmp/z-package-editor-definition-");
  const applicationDirectory = resolve(directory, "application");
  const packageDirectory = resolve(directory, "zapp");
  const packageEntry = resolve(packageDirectory, "api.zs");
  const packageWindow = resolve(packageDirectory, "window.zs");
  const mainFile = resolve(applicationDirectory, "main.zs");
  const packageSource = `
    struct ApplicationError {
      code: i32;
    }

    function requireReady(): void throws ApplicationError {
      return;
    }

    @raw(c)
    function nativeMarker(): i32 {
      return 42;
    }

    export readonly class Application {
      constructor() {}

      async function run(): i32 throws ApplicationError {
        try requireReady();
        return nativeMarker();
      }
    }
  `;
  const windowSource = `
    export struct WindowOptions {
      title: String = "Zapp";
    }
  `;
  const mainSource = `
    import { Application } from "zapp";
    import zappApi from "zapp";
    import { WindowOptions } from "zapp/window";

    function main(): i32 {
      const app = new Application();
      const secondApp = new zappApi.Application();
      const options = WindowOptions();
      return options.title.byteLength == 4 ? 0 : 1;
    }
  `;
  try {
    mkdirSync(applicationDirectory, { recursive: true });
    mkdirSync(packageDirectory, { recursive: true });
    writeFileSync(resolve(packageDirectory, "z.json"), JSON.stringify({
      package: { name: "zapp", version: "0.1.0" },
      library: {
        entry: "api.zs",
        exports: { "./window": "window.zs" },
      },
    }));
    writeFileSync(resolve(applicationDirectory, "z.json"), JSON.stringify({
      dependencies: { zapp: { path: "../zapp" } },
      target: { name: "package-editor-definition", entry: "main.zs" },
    }));
    writeFileSync(packageEntry, packageSource);
    writeFileSync(packageWindow, windowSource);
    writeFileSync(mainFile, mainSource);

    assert.deepEqual(diagnostics(mainSource, mainFile), []);
    const uri = `file://${mainFile}`;
    for (const offset of [
      mainSource.indexOf("Application }"),
      mainSource.indexOf("new Application") + "new ".length,
    ]) {
      assert.equal(definition(mainSource, uri, offset + 1)?.uri, `file://${realpathSync(packageEntry)}`);
    }
    assert.equal(
      definition(mainSource, uri, mainSource.indexOf("zappApi from") + 1)?.uri,
      `file://${realpathSync(packageEntry)}`,
    );
    assert.equal(
      definition(mainSource, uri, mainSource.indexOf("zappApi.Application") + 1)?.uri,
      `file://${realpathSync(packageEntry)}`,
    );
    for (const offset of [
      mainSource.indexOf("WindowOptions }"),
      mainSource.indexOf("WindowOptions()"),
    ]) {
      assert.equal(definition(mainSource, uri, offset + 1)?.uri, `file://${realpathSync(packageWindow)}`);
    }
    assert.equal(
      definition(mainSource, uri, mainSource.indexOf('"zapp"') + 2)?.uri,
      `file://${realpathSync(packageEntry)}`,
    );
    assert.equal(
      definition(mainSource, uri, mainSource.indexOf('"zapp/window"') + 2)?.uri,
      `file://${realpathSync(packageWindow)}`,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("keeps test matcher hover after earlier selective imports", () => {
  const source = `
    import { sleep } from "std/time";
    import { expect } from "std/test";

    test "matcher hover" {
      sleep(0);
      expect(42).toEqual(42);
    }
  `;
  const fileName = resolve(projectRoot, "test-matcher-editor.zs");
  assert.deepEqual(diagnostics(source, fileName), []);
  const offset = source.indexOf("toEqual");
  assert.match(
    hover(source, fileName, offset + 2)?.contents.value ?? "",
    /toEqual\(expected: T\): void/,
  );
});

test("keeps hover through indexed and multiline member chains", () => {
  const source = `
    struct Profile {
      workerIds: Array<String>;
    }

    function copyWorkerId(in profile: Profile, workerIndex: usize): String {
      return profile.workerIds[
        workerIndex
      ].copyBytes(
        0,
        profile.workerIds[workerIndex].byteLength
      );
    }
  `;
  const fileName = resolve(projectRoot, "indexed-chain-editor.zs");
  assert.deepEqual(diagnostics(source, fileName), []);

  const copyOffset = source.indexOf("copyBytes");
  assert.match(
    hover(source, fileName, copyOffset + 2)?.contents.value ?? "",
    /copyBytes\(start: usize, end: usize\): String/,
  );
  const lengthOffset = source.indexOf("byteLength");
  assert.match(
    hover(source, fileName, lengthOffset + 2)?.contents.value ?? "",
    /byteLength: usize/,
  );

});

test("keeps authored generic hover through transitive modules and trait constraints", () => {
  const directory = mkdtempSync("/tmp/z-authored-generic-hover-");
  const contractFile = resolve(directory, "contract.zs");
  const routesFile = resolve(directory, "routes.zs");
  const entryFile = resolve(directory, "main.zs");
  const contract = `
    export struct Registry {
      function add(inout this, value: String): void {}
    }

    export trait Engine {
      function result(): i32;
    }
  `;
  const routes = `
    import { Registry } from "./contract.zs";

    export struct Routes {
      registry: Registry;
    }
  `;
  const entry = `
    import { Engine } from "./contract.zs";
    import { Routes } from "./routes.zs";

    struct Builder<T> {
      routes: Routes;

      function register(inout this, value: String): void {
        this.routes.registry.add(move value);
      }
    }

    function observe<E: Engine>(in engine: E): i32 {
      return engine.result();
    }
  `;
  try {
    writeFileSync(resolve(directory, "z.json"), JSON.stringify({
      package: { name: "authored-generic-hover", version: "0.1.0" },
      library: { entry: "main.zs" },
    }));
    writeFileSync(contractFile, contract);
    writeFileSync(routesFile, routes);
    writeFileSync(entryFile, entry);
    assert.deepEqual(diagnostics(entry, entryFile), []);

    const addOffset = entry.indexOf("add(move");
    assert.match(
      hover(entry, entryFile, addOffset + 1)?.contents.value ?? "",
      /add\(inout this, value: String\): void/,
    );
    const resultOffset = entry.indexOf("result()");
    assert.match(
      hover(entry, entryFile, resultOffset + 1)?.contents.value ?? "",
      /result\(\): i32/,
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("treats canonical C record typedef aliases as one editor-visible argument type", () => {
  const directory = mkdtempSync("/tmp/z-editor-record-alias-");
  const header = resolve(directory, "native.h");
  const file = resolve(directory, "main.zs");
  const source = `
    import native from "./native.h";

    function main(): i32 {
      const point = native.make_point();
      return native.read_alias(point);
    }
  `;
  try {
    writeFileSync(header, `
      typedef struct ZEditorPoint { int value; } ZEditorPoint;
      typedef ZEditorPoint ZEditorPointAlias;
      static inline ZEditorPoint make_point(void) { return (ZEditorPoint){ 42 }; }
      static inline int read_alias(ZEditorPointAlias point) { return point.value - 42; }
    `);
    writeFileSync(file, source);
    assert.deepEqual(diagnostics(source, file), []);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("provides compiler-backed AppKit completion, labels, hover, diagnostics, and definitions", () => {
  if (process.platform !== "darwin") return;
  const example = resolve(projectRoot, "examples/interop/objc/nswindow.zs");
  const source = readFileSync(example, "utf8");

  const memberSource = source.replace("window.center();", "window.");
  const memberOffset = memberSource.indexOf("window.\n") + "window.".length;
  const members = completions(memberSource, example, memberOffset);
  assert.ok(members.some((item) => item.label === "title" && item.kind === 10));
  assert.ok(members.some((item) => item.label === "center" && item.insertText === "center()"));
  assert.ok(members.some((item) => (
    item.label === "makeKeyAndOrderFront"
    && item.insertText === "makeKeyAndOrderFront(${1:sender})"
  )));
  assert.equal(members.filter((item) => item.label === "title").length, 1);

  const partialMemberSource = source.replace("window.center();", "window.ce");
  const partialMemberOffset = partialMemberSource.indexOf("window.ce\n") + "window.ce".length;
  const partialWindowMembers = completions(partialMemberSource, example, partialMemberOffset);
  assert.ok(partialWindowMembers.some((item) => item.label === "center"));
  assert.ok(partialWindowMembers.every((item) => item.label.toLowerCase().startsWith("ce")));

  const localSource = source.replace("window.center();", "win");
  const localOffset = localSource.indexOf("win\n") + "win".length;
  const locals = completions(localSource, example, localOffset);
  assert.ok(locals.some((item) => item.label === "window" && /const window: AppKit\.NSWindow/.test(item.detail ?? "")));

  const namespaceSource = source.replace("AppKit.NSApplication.sharedApplication", "AppKit.");
  const namespaceOffset = namespaceSource.indexOf("AppKit.;") + "AppKit.".length;
  const namespaceMembers = completions(namespaceSource, example, namespaceOffset);
  assert.ok(namespaceMembers.some((item) => item.label === "NSWindow"));
  assert.ok(namespaceMembers.some((item) => item.label === "NSMakeRect"));
  assert.ok(namespaceMembers.length <= 2500);

  const partialNamespace = source.replace("AppKit.NSApplication.sharedApplication", "AppKit.NSW");
  const partialOffset = partialNamespace.indexOf("AppKit.NSW;") + "AppKit.NSW".length;
  const partialMembers = completions(partialNamespace, example, partialOffset);
  assert.ok(partialMembers.some((item) => item.label === "NSWindow"));
  assert.ok(partialMembers.every((item) => item.label.toLowerCase().startsWith("nsw")));

  const labelOffset = source.indexOf("styleMask:");
  const labels = completions(source, example, labelOffset);
  assert.ok(labels.some((item) => item.label === "styleMask:" && item.detail === "AppKit.NSWindowStyleMask"));

  const titleOffset = source.indexOf("title") + 2;
  assert.match(hover(source, example, titleOffset)?.contents.value ?? "", /copy title: NSString/);

  const chainedMethod = source.indexOf("initWithContentRect") + 4;
  const chainedHover = hover(source, example, chainedMethod)?.contents.value ?? "";
  assert.match(chainedHover, /initWithContentRect\(contentRect: AppKit\.NSRect, styleMask: AppKit\.NSWindowStyleMask/);
  assert.match(chainedHover, /initWithContentRect:styleMask:backing:defer:/);

  const frameBinding = source.indexOf("frame =") + 2;
  assert.match(hover(source, example, frameBinding)?.contents.value ?? "", /frame: AppKit\.NSRect/);

  const appKitNamespace = source.indexOf("AppKit") + 2;
  assert.match(hover(source, example, appKitNamespace)?.contents.value ?? "", /import AppKit from "AppKit\/AppKit\.h"/);

  const semantic = decodeSemanticTokens(semanticTokens(source, example).data);
  assert.ok(semantic.some((token) => token.line === 11 && token.character === 8
    && semanticTokenTypes[token.type] === "variable" && token.modifiers === 3));
  assert.ok(semantic.some((token) => token.line === 18 && token.character === 2
    && semanticTokenTypes[token.type] === "variable" && token.modifiers === 2));
  assert.ok(semantic.some((token) => token.line === 0 && token.character === 7
    && semanticTokenTypes[token.type] === "namespace"));

  const invalid = source.replace("window.center();", "window.center(1);");
  assert.match(diagnostics(invalid, example)[0]?.message ?? "", /has no method "center" accepting 1 argument/);

  const styleUse = source.indexOf("styleMask: style") + "styleMask: ".length;
  const styleDefinition = definition(source, `file://${example}`, styleUse);
  assert.equal(styleDefinition?.range.start.line, 7);

  const centerUse = source.indexOf("window.center") + "window.".length + 2;
  const centerDefinition = definition(source, `file://${example}`, centerUse);
  assert.match(centerDefinition?.uri ?? "", /AppKit\.framework\/Headers\/NSWindow\.h$/);
});

test("the TextMate grammar scopes literal keys and signature parameters by context", () => {
  const grammar = JSON.parse(readFileSync(resolve(projectRoot, "editors/vscode/syntaxes/z.tmLanguage.json"), "utf8"));
  type Rule = { begin?: string; match?: string; captures?: Record<string, { name?: string }>; patterns?: Rule[] };
  const captured = (rules: Rule[], scope: string) => rules
    .filter((rule) => rule.captures?.["1"]?.name === scope)
    .map((rule) => new RegExp(rule.match!));

  // Parameter lists open after a function or constructor name, and before a
  // closure's `=>`; a match arm's bindings and a call's arguments are not one.
  const [functionList, constructorList, closureList] = (grammar.repository.parameterLists.patterns as Rule[])
    .map((rule) => new RegExp(rule.begin!));
  assert.equal(functionList.exec("static function open<T: Named>(window: WindowRef)")?.[2], "open");
  assert.match("constructor(value: i32)", constructorList);
  for (const closure of ["(item, index) => item", "move (): void => {", "(value: i32): i32 throws Failure => value", "type Handler = (value: i32) => void;"]) {
    assert.match(closure, closureList, closure);
  }
  for (const other of ["number(value) => value", "match (value) {", "content.listen(resized);"]) {
    assert.doesNotMatch(other, closureList, other);
  }
  const parameters = grammar.repository.parameters.patterns as Rule[];
  const [qualifiedParameter, parameter] = captured(parameters, "variable.parameter.z");
  assert.deepEqual([...qualifiedParameter.exec("view: WebKit.NSView")!].slice(5), ["WebKit.", "NSView"]);
  assert.equal(parameter.exec("in title: String")?.[1], "title");
  const untyped = new RegExp(parameters.find((rule) => rule.match && !rule.captures)!.match!, "g");
  assert.deepEqual("(item, index) =>".match(untyped), ["item", "index"]);
  assert.deepEqual("(i32, String) => void".match(untyped), ["i32"]);

  // Struct literals open after `(`, `[`, `,` or `=`; blocks do not.
  const literal = grammar.repository.literals.patterns[0] as Rule;
  const opensLiteral = new RegExp(literal.begin!);
  for (const opened of ['WebView({ entry: "web/index.html" })', "const options: Options = { label: name };", "function center(options: Options = { animate: true })", "list.push(a, { b: 1 })"]) {
    assert.match(opened, opensLiteral, opened);
  }
  for (const block of ["if (ready) {", "run: (): void => {", "match (value) {", "function show(): void {", "struct Inset {", "} else {"]) {
    assert.doesNotMatch(block, opensLiteral, block);
  }
  const [key] = captured(literal.patterns!, "variable.other.property.z");
  const keys = new RegExp(key.source, "g");
  assert.deepEqual(
    [...'{ entry: "web/index.html", inset: Inset.all(12), bridge: bridge }'.matchAll(keys)].map((found) => found[1]),
    ["entry", "inset", "bridge"],
  );

  // A call taking a closure is not a match arm, and a closure's return type stays a type.
  const arm = new RegExp(grammar.repository.matchPatterns.patterns
    .find((rule: Rule & { name?: string }) => rule.name === "constant.language.enum-member.z").match);
  for (const variant of ["some(value) =>", "tag({ name, x }) =>", "empty =>"]) assert.match(variant, arm, variant);
  for (const other of ['Text({ value: () => "A" })', "items.map((item) => item)", "(): void => {}"]) {
    assert.doesNotMatch(other, arm, other);
  }
});

test("speaks the LSP initialize and shutdown protocol over stdio", () => {
  const lsp = resolve(projectRoot, "compiler/src/lsp.ts");
  const messages = [
    { jsonrpc: "2.0", id: 1, method: "initialize", params: { capabilities: {} } },
    { jsonrpc: "2.0", id: 2, method: "shutdown", params: null },
    { jsonrpc: "2.0", method: "exit", params: null },
  ];
  const input = messages.map((message) => {
    const body = JSON.stringify(message);
    return `Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`;
  }).join("");
  const result = spawnSync(process.execPath, [lsp], { input, encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /"name":"z-language-server"/);
  assert.match(result.stdout, /"completionProvider"/);
  assert.match(result.stdout, /"semanticTokensProvider"/);
  assert.match(result.stdout, /"triggerCharacters":\["\.",",","\{","_","a","b".*"Z","@"\]/);
});

test("reports the native compiler's check on open and save over LSP", async () => {
  const directory = mkdtempSync("/tmp/z-lsp-native-");
  try {
    const file = resolve(directory, "main.zs");
    writeFileSync(file, 'function main(): i32 {\n  return "no";\n}\n');
    // Stands in for `z check`, in its diagnostic format.
    const compiler = resolve(directory, "z");
    writeFileSync(compiler, [
      "#!/bin/sh",
      "if grep -q '\"no\"' \"$2\"; then",
      "  printf '%s:2:10: error[Z0300]: expected i32, found String\\n2 |   return \"no\";\\n  |          ^^^^ expected i32, found String\\n' \"$2\" >&2",
      "  exit 1",
      "fi",
      "echo 'checked 1 Z modules'",
      "",
    ].join("\n"), { mode: 0o755 });
    const server = spawn(process.execPath, [resolve(projectRoot, "compiler/src/lsp.ts")], {
      env: { ...process.env, Z_COMPILER_PATH: compiler },
      stdio: ["pipe", "pipe", "inherit"],
    });
    const published: any[] = [];
    let waiting: (() => void) | undefined;
    let buffer = Buffer.alloc(0);
    server.stdout!.on("data", (chunk: Buffer) => {
      buffer = Buffer.concat([buffer, chunk]);
      while (true) {
        const headerEnd = buffer.indexOf("\r\n\r\n");
        if (headerEnd < 0) return;
        const length = Number(/Content-Length: (\d+)/.exec(buffer.subarray(0, headerEnd).toString())![1]);
        if (buffer.length < headerEnd + 4 + length) return;
        const message = JSON.parse(buffer.subarray(headerEnd + 4, headerEnd + 4 + length).toString());
        buffer = buffer.subarray(headerEnd + 4 + length);
        if (message.method === "textDocument/publishDiagnostics") {
          published.push(message.params);
          waiting?.();
        }
      }
    });
    const send = (message: unknown) => {
      const body = JSON.stringify(message);
      server.stdin!.write(`Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`);
    };
    const nextDiagnostics = async () => {
      if (published.length === 0) await new Promise<void>((done) => { waiting = done; });
      return published.shift();
    };
    const uri = `file://${file}`;

    send({ jsonrpc: "2.0", id: 1, method: "initialize", params: { capabilities: {} } });
    send({ jsonrpc: "2.0", method: "textDocument/didOpen", params: {
      textDocument: { uri, languageId: "z", version: 1, text: readFileSync(file, "utf8") },
    } });
    const opened = await nextDiagnostics();
    assert.equal(opened.uri, uri);
    assert.deepEqual(opened.diagnostics, [{
      range: { start: { line: 1, character: 9 }, end: { line: 1, character: 13 } },
      severity: 1,
      source: "z",
      code: "Z0300",
      message: "expected i32, found String",
    }]);

    writeFileSync(file, "function main(): i32 {\n  return 0;\n}\n");
    send({ jsonrpc: "2.0", method: "textDocument/didSave", params: { textDocument: { uri } } });
    assert.deepEqual((await nextDiagnostics()).diagnostics, []);

    send({ jsonrpc: "2.0", id: 2, method: "shutdown", params: null });
    send({ jsonrpc: "2.0", method: "exit", params: null });
    assert.equal(await new Promise((done) => server.on("exit", done)), 0);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("leaves diagnostics to z lsp when the client asks", async () => {
  const directory = mkdtempSync("/tmp/z-lsp-no-diagnostics-");
  try {
    const file = resolve(directory, "main.zs");
    writeFileSync(file, 'function main(): i32 {\n  return "no";\n}\n');
    // Records that a check ran.
    const compiler = resolve(directory, "z");
    const ran = resolve(directory, "ran");
    writeFileSync(compiler, `#!/bin/sh\ntouch "${ran}"\nexit 1\n`, { mode: 0o755 });
    const uri = `file://${file}`;
    const messages = [
      { jsonrpc: "2.0", id: 1, method: "initialize", params: { capabilities: {}, initializationOptions: { diagnostics: false } } },
      { jsonrpc: "2.0", method: "textDocument/didOpen", params: {
        textDocument: { uri, languageId: "z", version: 1, text: readFileSync(file, "utf8") },
      } },
      { jsonrpc: "2.0", method: "textDocument/didSave", params: { textDocument: { uri } } },
      { jsonrpc: "2.0", id: 2, method: "shutdown", params: null },
      { jsonrpc: "2.0", method: "exit", params: null },
    ];
    const input = messages.map((message) => {
      const body = JSON.stringify(message);
      return `Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`;
    }).join("");
    const result = spawnSync(process.execPath, [resolve(projectRoot, "compiler/src/lsp.ts")], {
      input, encoding: "utf8", env: { ...process.env, Z_COMPILER_PATH: compiler },
    });
    assert.equal(result.status, 0, result.stderr);
    assert.doesNotMatch(result.stdout, /publishDiagnostics/);
    await new Promise((done) => setTimeout(done, 300));
    assert.equal(existsSync(ran), false);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

// Loads the VS Code extension against just enough of the `vscode` API to
// start `z lsp` and reach the providers it registers.
function loadExtension(settings: Record<string, string>, workspace: string) {
  const disposable = { dispose() {} };
  const listeners = new Map<string, ((value: any) => void)[]>();
  const on = (name: string) => (listener: (value: any) => void) => {
    listeners.set(name, [...(listeners.get(name) || []), listener]);
    return disposable;
  };
  const errors: string[] = [];
  const textDocuments: unknown[] = [];
  const published: { uri: unknown; values: any[] }[] = [];
  let tokens: { provider: any; legend: any } | undefined;
  let completion: any;
  class EventEmitter {
    listeners: ((value: unknown) => void)[] = [];
    event = (listener: (value: unknown) => void) => { this.listeners.push(listener); return disposable; };
    fire(value?: unknown) { for (const listener of this.listeners) listener(value); }
    dispose() {}
  }
  const vscode = {
    EventEmitter,
    SemanticTokensLegend: class { constructor(public tokenTypes: string[], public tokenModifiers: string[]) {} },
    SemanticTokens: class { constructor(public data: Uint32Array) {} },
    // The extension builds these for every diagnostic a server publishes.
    Range: class { constructor(public startLine: number, public startCharacter: number, public endLine: number, public endCharacter: number) {} },
    Diagnostic: class { constructor(public range: unknown, public message: string, public severity: number) {} },
    DiagnosticRelatedInformation: class { constructor(public location: any, public message: string) {} },
    Location: class { constructor(public uri: any, public range: unknown) {} },
    CompletionItem: class { constructor(public label: string, public kind: number) {} },
    CompletionList: class { constructor(public items: any[], public isIncomplete: boolean) {} },
    Uri: { parse: (value: string) => ({ toString: () => value }) },
    CompletionItemKind: {},
    DiagnosticSeverity: { Error: 0 },
    window: {
      createOutputChannel: () => ({ appendLine() {}, dispose() {} }),
      showErrorMessage: async (message: string) => { errors.push(message); },
    },
    languages: {
      createDiagnosticCollection: () => ({
        set(uri: unknown, values: any[]) { published.push({ uri, values }); },
        clear() {}, delete() {}, dispose() {},
      }),
      registerDocumentSemanticTokensProvider: (_language: string, provider: any, legend: any) => {
        tokens = { provider, legend };
        return disposable;
      },
      registerCompletionItemProvider: (_language: string, provider: any) => {
        completion = provider;
        return disposable;
      },
      registerHoverProvider: () => disposable,
      registerDefinitionProvider: () => disposable,
    },
    workspace: {
      getConfiguration: () => ({ get: (key: string, fallback: string) => settings[key] ?? fallback }),
      workspaceFolders: [{ uri: { fsPath: workspace, toString: () => `file://${workspace}` } }],
      textDocuments,
      onDidOpenTextDocument: on("open"),
      onDidChangeTextDocument: on("change"),
      onDidSaveTextDocument: on("save"),
      onDidCloseTextDocument: on("close"),
    },
  };
  const extensionPath = resolve(projectRoot, "editors/vscode/extension.js");
  const module = { exports: {} as any };
  const load = new Function("require", "module", "exports", readFileSync(extensionPath, "utf8"));
  load((name: string) => name === "vscode" ? vscode : require(name), module, module.exports);
  const context = { extensionPath: resolve(projectRoot, "editors/vscode"), subscriptions: [] as { dispose(): void }[] };
  return {
    extension: module.exports as { activate(context: unknown): Promise<void> },
    // As VS Code does when the window closes.
    close: async () => {
      await module.exports.deactivate();
      for (const subscription of context.subscriptions) subscription.dispose();
    },
    context,
    errors,
    // Each set of diagnostics the extension gave VS Code.
    published,
    tokens: () => tokens!,
    complete: (document: unknown) => completion.provideCompletionItems(document, { line: 0, character: 0 }),
    // Opens a document, as the editor does, for a running and a restarted server.
    open: (document: unknown) => {
      textDocuments.push(document);
      for (const listener of listeners.get("open") || []) listener(document);
    },
  };
}

// Writes a `z` whose `lsp` answers from `body`, which sees each `message` and
// can `send`.
function writeFakeCompiler(directory: string, body: string) {
  const fake = resolve(directory, `fake-lsp-${Math.random()}.ts`);
  writeFileSync(fake, `
    let buffer = Buffer.alloc(0);
    const send = (message) => {
      const body = JSON.stringify({ jsonrpc: "2.0", ...message });
      process.stdout.write("Content-Length: " + Buffer.byteLength(body) + "\\r\\n\\r\\n" + body);
    };
    process.stdin.on("data", (chunk) => {
      buffer = Buffer.concat([buffer, chunk]);
      while (true) {
        const headerEnd = buffer.indexOf("\\r\\n\\r\\n");
        if (headerEnd < 0) return;
        const length = Number(/Content-Length: (\\d+)/.exec(buffer.subarray(0, headerEnd).toString())[1]);
        if (buffer.length < headerEnd + 4 + length) return;
        const message = JSON.parse(buffer.subarray(headerEnd + 4, headerEnd + 4 + length).toString());
        buffer = buffer.subarray(headerEnd + 4 + length);
        if (message.method === "exit") process.exit(0);
        ${body}
      }
    });
  `);
  const compiler = resolve(directory, "z");
  // Replaces the old one in one step, as a bootstrap does.
  writeFileSync(`${compiler}.pending`, `#!/bin/sh\nexec "${process.execPath}" "${fake}" "$@"\n`, { mode: 0o755 });
  renameSync(`${compiler}.pending`, compiler);
  return compiler;
}

// A `z lsp` that names itself in its one completion, colors nothing until a
// file is open, and crashes when it is asked to complete `crashing` text.
function namedCompiler(directory: string, name: string) {
  return writeFakeCompiler(directory, `
    if (message.method === "textDocument/didOpen") globalThis.opened = message.params.textDocument.text;
    if (message.id === undefined) continue;
    if (message.method === "textDocument/completion" && globalThis.opened === "crashing") process.kill(process.pid, "SIGKILL");
    send({ id: message.id, result: message.method === "initialize"
      ? { capabilities: { semanticTokensProvider: { legend: { tokenTypes: ["function"], tokenModifiers: [] }, full: true } } }
      : message.method === "textDocument/completion" ? { isIncomplete: true, items: [{ label: ${JSON.stringify(name)}, kind: 3 }] }
      : message.method === "textDocument/semanticTokens/full" ? { data: globalThis.opened ? [0, 0, 8, 0, 0] : [] } : null });
  `);
}

async function eventually(condition: () => unknown) {
  for (let wait = 0; wait < 200; wait += 1) {
    if (await condition()) return true;
    await new Promise((done) => setTimeout(done, 50));
  }
  return false;
}

test("completes and colors from z lsp and starts it again when it ends or z changes", async () => {
  const directory = realpathSync(mkdtempSync("/tmp/z-lsp-restart-"));
  const compiler = namedCompiler(directory, "first");
  const editor = loadExtension({ compilerPath: compiler }, directory);
  try {
    await editor.extension.activate(editor.context);
    const document = (name: string, text: string) => (
      { uri: { toString: () => `file://${directory}/${name}` }, languageId: "z", version: 1, getText: () => text }
    );
    const main = document("main.zs", "function main(): i32 { return 0; }");
    editor.open(main);
    const labels = async () => {
      try {
        return (await editor.complete(main)).items.map((item: any) => item.label).join();
      } catch (error) {
        return String(error);
      }
    };
    const colors = async () => [...(await editor.tokens().provider.provideDocumentSemanticTokens(main)).data];
    assert.equal(await labels(), "first");
    assert.deepEqual(editor.tokens().legend.tokenTypes, ["function"]);
    assert.deepEqual(await colors(), [0, 0, 8, 0, 0]);

    // A rebuilt z takes over, with the open files.
    namedCompiler(directory, "second");
    assert.ok(await eventually(async () => await labels() === "second"), await labels());
    assert.deepEqual(await colors(), [0, 0, 8, 0, 0]);

    // One that crashes is started again, until it has five times in a row.
    const crashing = document("crashing.zs", "crashing");
    editor.open(crashing);
    for (let crash = 1; crash <= 5; crash += 1) {
      assert.deepEqual(editor.errors, []);
      assert.ok(await eventually(async () => await labels() === "Error: Z language server stopped"), `crash ${crash}`);
    }
    assert.ok(await eventually(() => editor.errors.length > 0));
    assert.match(editor.errors.join("\n"), /^Z: `.*z lsp` ended 5 times in 3 minutes, last with SIGKILL\. Reload/);
    assert.equal(await labels(), "");
    assert.deepEqual(await colors(), []);

    // A new z gets a new try.
    crashing.getText = () => "fine";
    namedCompiler(directory, "third");
    assert.ok(await eventually(async () => await labels() === "third"), await labels());
    assert.equal(editor.errors.length, 1);
  } finally {
    await editor.close();
    rmSync(directory, { recursive: true, force: true });
  }
}, 60_000);

test("says once that the editor has no z", async () => {
  const directory = realpathSync(mkdtempSync("/tmp/z-lsp-missing-"));
  const editor = loadExtension({ compilerPath: resolve(directory, "z") }, directory);
  try {
    await editor.extension.activate(editor.context);
    assert.equal(editor.errors.length, 1);
    assert.match(editor.errors[0], /^Z: `.*z lsp` did not start \(.*ENOENT.*\)\.$/);
    assert.deepEqual((await editor.complete({ uri: "file:///main.zs" })).items, []);
  } finally {
    await editor.close();
    rmSync(directory, { recursive: true, force: true });
  }
});

test("gives VS Code a native diagnostic's related information", async () => {
  const directory = realpathSync(mkdtempSync("/tmp/z-lsp-related-"));
  try {
    const file = resolve(directory, "main.zs");
    const text = "function main(): i32 {\n  return 0;\n}\n";
    const uri = `file://${file}`;
    const range = (line: number, start: number, end: number) => ({ start: { line, character: start }, end: { line, character: end } });
    const diagnostic = {
      range: range(1, 9, 10), severity: 1, source: "z", code: "Z0201", message: 'use of moved value "x"',
      relatedInformation: [{ location: { uri, range: range(0, 9, 13) }, message: '"x" was moved here' }],
    };
    // A `z lsp` that reports one diagnostic on each file opened.
    const compiler = writeFakeCompiler(directory, `
      if (message.method === "textDocument/didOpen") {
        send({ method: "textDocument/publishDiagnostics", params: {
          uri: message.params.textDocument.uri, diagnostics: [${JSON.stringify(diagnostic)}],
        } });
      }
      if (message.id !== undefined) send({ id: message.id, result: message.method === "initialize" ? { capabilities: {} } : null });
    `);
    const editor = loadExtension({ compilerPath: compiler }, directory);
    await editor.extension.activate(editor.context);
    editor.open({ uri: { toString: () => uri }, languageId: "z", version: 1, getText: () => text });
    assert.ok(await eventually(() => editor.published.length > 0));
    const [shown] = editor.published[0]?.values ?? [];
    assert.equal(shown?.code, "Z0201");
    assert.equal(shown.relatedInformation.length, 1);
    const [related] = shown.relatedInformation;
    assert.equal(related.message, '"x" was moved here');
    assert.equal(related.location.uri.toString(), uri);
    assert.deepEqual({ ...related.location.range }, { startLine: 0, startCharacter: 9, endLine: 0, endCharacter: 13 });
    await editor.close();
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 60_000);

test("lets a running native check finish and queues one more for later saves", async () => {
  const directory = mkdtempSync("/tmp/z-lsp-native-queue-");
  try {
    const file = resolve(directory, "main.zs");
    const source = (value: string) => `function main(): i32 {\n  return ${value};\n}\n`;
    writeFileSync(file, source('"no"'));
    // A slow `z check` that logs each run's start, with the return it read,
    // and its end.
    const compiler = resolve(directory, "z");
    writeFileSync(compiler, [
      "#!/bin/sh",
      'source=$(cat "$2")',
      'echo "start $(printf %s "$source" | grep -o "return [^;]*")" >> "$0.log"',
      "sleep 1",
      'echo end >> "$0.log"',
      "if printf %s \"$source\" | grep -q '\"no\"'; then",
      "  printf '%s:2:10: error[Z0300]: expected i32, found String\\n' \"$2\" >&2",
      "  exit 1",
      "fi",
      "",
    ].join("\n"), { mode: 0o755 });
    const runs = () => existsSync(`${compiler}.log`) ? readFileSync(`${compiler}.log`, "utf8").trim().split("\n") : [];
    const until = async (condition: () => boolean) => {
      while (!condition()) await new Promise((done) => setTimeout(done, 20));
    };
    const server = spawn(process.execPath, [resolve(projectRoot, "compiler/src/lsp.ts")], {
      env: { ...process.env, Z_COMPILER_PATH: compiler },
      stdio: ["pipe", "pipe", "inherit"],
    });
    const received: any[] = [];
    const taken = new Set<any>();
    let wake: (() => void) | undefined;
    let buffer = Buffer.alloc(0);
    const send = (message: unknown) => {
      const body = JSON.stringify({ jsonrpc: "2.0", ...(message as object) });
      server.stdin!.write(`Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`);
    };
    server.stdout!.on("data", (chunk: Buffer) => {
      buffer = Buffer.concat([buffer, chunk]);
      while (true) {
        const headerEnd = buffer.indexOf("\r\n\r\n");
        if (headerEnd < 0) return;
        const length = Number(/Content-Length: (\d+)/.exec(buffer.subarray(0, headerEnd).toString())![1]);
        if (buffer.length < headerEnd + 4 + length) return;
        const message = JSON.parse(buffer.subarray(headerEnd + 4, headerEnd + 4 + length).toString());
        buffer = buffer.subarray(headerEnd + 4 + length);
        if (message.method === "window/workDoneProgress/create") send({ id: message.id, result: null });
        received.push(message);
        wake?.();
      }
    });
    const progress = () => received.filter((message) => message.method === "$/progress").map((message) => message.params);
    // The fake compiler read the file for its `count`th run, and the client shows it.
    const running = (count: number) => until(() => (
      runs().filter((line) => line.startsWith("start")).length === count
      && progress().filter((item) => item.value.kind === "begin").length === count
    ));
    const next = async (method: string) => {
      while (true) {
        const message = received.find((candidate) => candidate.method === method && !taken.has(candidate));
        if (message) {
          taken.add(message);
          return message.params;
        }
        await new Promise<void>((done) => { wake = done; });
      }
    };
    const uri = `file://${file}`;
    const save = (version: number, value: string) => {
      writeFileSync(file, source(value));
      send({ method: "textDocument/didChange", params: {
        textDocument: { uri, version },
        contentChanges: [{ text: source(value) }],
      } });
      send({ method: "textDocument/didSave", params: { textDocument: { uri }, text: source(value) } });
    };

    send({ id: 1, method: "initialize", params: { capabilities: { window: { workDoneProgress: true } } } });
    send({ method: "textDocument/didOpen", params: {
      textDocument: { uri, languageId: "z", version: 1, text: source('"no"') },
    } });
    await running(1);
    assert.deepEqual(progress()[0].value, { kind: "begin", title: "Checking main.zs" });
    // Two saves while the first check runs queue a single check of the last.
    save(2, "1");
    save(3, "2");
    const first = await next("textDocument/publishDiagnostics");
    assert.equal(first.version, 1);
    assert.equal(first.diagnostics[0]?.message, "expected i32, found String");
    const second = await next("textDocument/publishDiagnostics");
    assert.equal(second.version, 3);
    assert.deepEqual(second.diagnostics, []);
    assert.deepEqual(runs(), ['start return "no"', "end", "start return 2", "end"]);

    // Saving unchanged text reuses the last result.
    send({ method: "textDocument/didSave", params: { textDocument: { uri }, text: source("2") } });
    assert.deepEqual((await next("textDocument/publishDiagnostics")).diagnostics, []);
    assert.equal(runs().length, 4);

    // Closing the document stops its running check.
    save(4, "3");
    await running(3);
    send({ method: "textDocument/didClose", params: { textDocument: { uri } } });
    assert.deepEqual((await next("textDocument/publishDiagnostics")).diagnostics, []);
    await new Promise((done) => setTimeout(done, 1_500));
    assert.deepEqual(runs().slice(4), ["start return 3"]);
    assert.equal(received.filter((message) => message.method === "textDocument/publishDiagnostics").length, 4);

    assert.deepEqual(progress().map((item) => item.value.kind), ["begin", "end", "begin", "end", "begin", "end"]);
    const created = received.filter((message) => message.method === "window/workDoneProgress/create");
    assert.deepEqual(progress().map((item) => item.token), created.flatMap((message) => [message.params.token, message.params.token]));

    send({ id: 2, method: "shutdown", params: null });
    send({ method: "exit", params: null });
    assert.equal(await new Promise((done) => server.on("exit", done)), 0);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("hovers thread and raw facts in their attribute spellings", () => {
  const source = `import { thread } from "std/thread";
class Resource {
  id: i32;
  @thread(any)
  deinit {}
}
@thread(main)
function show(callback: @thread(main) (value: i32) => void): void {}
@raw(c)
function answer(): i32 { return 42; }
function main(): i32 { return 0; }
`;
  const fileName = "attribute-hover.zs";
  assert.deepEqual(diagnostics(source, fileName), []);
  const at = (needle: string) => hover(source, fileName, source.indexOf(needle) + 1)?.contents.value ?? "";
  assert.match(at("deinit"), /```z\n@thread\(any\) deinit\n/);
  assert.match(at("show"), /```z\n@thread\(main\) function show\(callback: @thread\(main\) \(value: i32\) => void\): void\n/);
  assert.match(at("callback"), /callback: @thread\(main\) \(value: i32\) => void/);
  assert.match(at("raw(c)"), /@raw\(c\)  \/\/ the function body is C source/);
});

test("completes compiler attribute names and arguments", () => {
  const fileName = "attribute-completion.zs";
  const items = (source: string, needle: string) => completions(
    source,
    fileName,
    source.indexOf(needle) + needle.length,
  );
  const labels = (source: string, needle: string) => items(source, needle).map((item) => item.label);
  const declared = (attribute: string) => `${attribute}\nfunction show(): void {}\n`;

  assert.deepEqual(labels(declared("@"), "@"), ["thread", "abi", "raw", "if"]);
  assert.deepEqual(labels(declared("@th"), "@th"), ["thread"]);
  assert.match(items(declared("@"), "@")[0]?.detail ?? "", /the thread a declaration runs on/);
  assert.deepEqual(labels(declared("@thread()"), "@thread("), ["main", "any"]);
  assert.deepEqual(labels("type Refresh = @thread(m) () => void;\n", "@thread(m"), ["main"]);
  assert.equal(items(declared("@thread(a)"), "@thread(a")[0]?.kind, 10);
  assert.deepEqual(labels(declared("@abi()"), "@abi("), ["c"]);
  const name = items(declared("@abi(c, )"), "@abi(c, ");
  assert.deepEqual(name.map((item) => item.label), ["name"]);
  assert.equal(name[0]?.insertText, "name: ");
  assert.deepEqual(labels(declared("@raw()"), "@raw("), ["c", "cpp", "objc"]);
  assert.deepEqual(labels(declared("@if()"), "@if("), ["target", "true", "false"]);
  assert.deepEqual(labels(declared("@if(!target.)"), "target."), ["macos", "linux", "windows", "arm64", "x64"]);
  assert.deepEqual(labels(declared("@if(target.macos && )"), "&& "), ["target", "true", "false"]);
  // A closed attribute no longer completes its arguments.
  assert.equal(labels(declared("@thread(main) function f(a"), "f(a").includes("main"), false);
});

test("hovers and classifies compiler attributes by name and argument", () => {
  const source = `@thread(main)
function show(): void {}
@thread(any)
function anywhere(): i32 { return 0; }
@abi(c, name: "z_math_add")
export function add(left: i32, right: i32): i32 { return left + right; }
@raw(cpp)
function native(): i32 { return 42; }
@if(!target.windows)
const SEPARATOR: String = "/";
`;
  const fileName = "attribute-meaning.zs";
  const at = (needle: string) => hover(source, fileName, source.indexOf(needle) + 1)?.contents.value ?? "";
  const main = /```z\n@thread\(main\)  \/\/ callable only on the main thread; other threads `await` it and hop to main\n/;
  assert.match(at("thread(main)"), main);
  assert.match(at("main)"), main);
  const any = /@thread\(any\)  \/\/ may run on any thread; it does not schedule or hop/;
  assert.match(at("thread(any)"), any);
  assert.match(at("any)"), any);
  const abi = /@abi\(c\)  \/\/ C symbol and layout; `name:` sets the C name/;
  assert.match(at("abi("), abi);
  assert.match(at("name:"), abi);
  assert.match(at("raw(cpp)"), /@raw\(cpp\)  \/\/ the function body is C\+\+ source/);
  assert.match(at("cpp)"), /@raw\(cpp\)  \/\/ the function body is C\+\+ source/);
  assert.match(at("if("), /@if\(condition\)  \/\/ the declaration exists only when the condition holds/);
  assert.match(at("windows"), /target\.windows: boolean  \/\/ compiling for Windows/);

  const tokens = decodeSemanticTokens(semanticTokens(source, fileName).data);
  const tokenAt = (text: string, offset: number, type: (typeof semanticTokenTypes)[number], modifiers = 0) => {
    const position = positionForOffset(source, offset);
    assert.ok(tokens.some((token) => (
      token.line === position.line
      && token.character === position.character
      && token.length === text.length
      && semanticTokenTypes[token.type] === type
      && token.modifiers === modifiers
    )), `expected ${JSON.stringify(text)} at ${position.line + 1}:${position.character + 1} to be ${type}`);
  };
  tokenAt("@", source.indexOf("@thread(main)"), "modifier");
  tokenAt("thread", source.indexOf("thread(main)"), "modifier");
  tokenAt("main", source.indexOf("main)"), "property", 6);
  tokenAt("any", source.indexOf("any)"), "property", 6);
  tokenAt("abi", source.indexOf("abi("), "modifier");
  tokenAt("c", source.indexOf("c, name"), "keyword");
  tokenAt("name", source.indexOf("name:"), "parameter");
  tokenAt("raw", source.indexOf("raw(cpp)"), "modifier");
  tokenAt("cpp", source.indexOf("cpp)"), "keyword");
  tokenAt("if", source.indexOf("if("), "modifier");
  tokenAt("target", source.indexOf("target."), "namespace", 4);
  tokenAt("windows", source.indexOf("windows"), "property", 6);
});

test("completes, hovers, and classifies `@thread(main)` in declaration files", () => {
  const fileName = "vendor.h.zd";
  const source = `declare module "vendor.h" {
  @thread(main)
  export type NativeValue;

  @thread(main)
  export function vendor_show(): _;
}
`;
  const labels = (text: string, needle: string) => completions(text, fileName, text.indexOf(needle) + needle.length)
    .map((item) => item.label);
  // A declaration file takes only `@thread(main)`.
  assert.deepEqual(labels(source.replace("@thread(main)", "@"), "@"), ["thread"]);
  assert.deepEqual(labels(source.replace("@thread(main)", "@thread()"), "@thread("), ["main"]);
  assert.deepEqual(labels(source.replace("@thread(main)", "@abi()"), "@abi("), []);
  const callback = `declare module "vendor.h" {\n  export function vendor_visit(in operation: SEL, target: _): _ {\n    callback operation {\n      type @thread(m`;
  assert.deepEqual(labels(callback, "@thread(m"), ["main"]);

  const mainOffset = source.indexOf("main)");
  assert.match(
    hover(source, fileName, mainOffset + 1)?.contents.value ?? "",
    /@thread\(main\)  \/\/ callable only on the main thread/,
  );
  const tokens = decodeSemanticTokens(semanticTokens(source, fileName).data);
  for (const [offset, type] of [[mainOffset - "thread(".length, "modifier"], [mainOffset, "property"]] as const) {
    const position = positionForOffset(source, offset);
    assert.ok(tokens.some((token) => (
      token.line === position.line
      && token.character === position.character
      && semanticTokenTypes[token.type] === type
    )), `expected ${type} at ${position.line + 1}:${position.character + 1}`);
  }
});
