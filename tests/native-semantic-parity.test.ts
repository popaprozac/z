import {
  assert, check, cli, compileToC, mkdtempSync, projectRoot, readFileSync,
  resolve, rmSync, spawnSync, test, writeFileSync,
} from "./support/bootstrap.ts";

function native(command: "self-host-resolve" | "self-host-emit", input: string) {
  return spawnSync(process.execPath, [cli, command, input], {
    encoding: "utf8", timeout: 180_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
}

function execute(source: string, expected: string, flags: readonly string[] = []): void {
  const directory = mkdtempSync("/tmp/z-native-semantic-execute-");
  try {
    for (const optimization of ["-O0", "-O2"]) {
      const executable = resolve(directory, "program");
      const compiled = spawnSync("clang", ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror",
        optimization, "-fsanitize=undefined", "-fno-sanitize-recover=all", ...flags, "-", "-o", executable], {
        input: source, encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL",
      });
      assert.equal(compiled.status, 0, compiled.stderr || String(compiled.error));
      const result = spawnSync(executable, [], { encoding: "utf8", timeout: 5_000, killSignal: "SIGKILL" });
      assert.equal(result.status, 0, result.stderr || String(result.error));
      assert.equal(result.stdout, expected);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}

for (const [fixture, expected] of [
  ["slice-length-expressions", "ok\n"],
  ["disjoint-indexed-call", "ok\n"],
  ["distinct-class-call", "ok\n"],
  ["deinit-mutable-field", "3\n0\n2\n0\n1\n0\ndone\n"],
  ["generic-element-equality", "ok\n"],
  ["generic-imported-equality", "ok\n"],
  ["generic-literal-arguments", "ok\n"],
  ["private-aggregate-reachability", "right 300\nleft 42\ndone\n"],
  ["named-callable-arguments", "released\nok\n"],
  ["callable-receiver-borrows", "ok\n"],
  ["rebound-unused-locals", "1\n2\nok\n"],
  ["generic-plain-instances", "ok\n"],
  ["optimization-marks", "counter 20\n"],
  ["constant-field-default", "poll 4096 1024 7 1024 true\n"],
  ["call-field-default", "7 2 3 1\n"],
  ["dispatch-loop", "acc 55\nsteps 35 shown 1\nresult 55\nsteps 7 shown 0\nlimited -2\nsum 55 2\n"],
  ["generic-instance-shapes", "ok\n"],
  ["borrowed-argument-storage", "67\n"],
  ["channel-local-class-payload", "3\n"],
  ["view-field-borrows", "8\n"],
  ["thread-block-captures", "16\n"],
  ["executor-capture-snapshots", "sum 3 7 5 14\ntotal 29\n"],
  ["lock-callback-function-value", "11\n"],
  ["array-capacity-field", "true 1 true true\n"],
  ["console-closure-argument", "3\nheld 4 after 6\n"],
  ["console-formatting", "4\n-12 2.5 0.125 true 9\nname: zjs box 18446744073709551615\n5 -24 false -128 64\ntemplate 4 and zjs\ntemplate 4 4\nno newline 4 zjs\n1e+21 0.1 -0 100 0.333333\nfirst first\nsecond second\nsecond\n3 4 7\nround 0 0\nround 1 10\nround 2 20\nshown 7\n"],
]) {
  test(`executes ${fixture} with Stage 0 and native semantics`, () => {
    const input = resolve(projectRoot, `tests/fixtures/native-semantic-parity/${fixture}.zs`);
    const source = readFileSync(input, "utf8");
    execute(compileToC(source, input), expected);
    const emitted = native("self-host-emit", input);
    assert.equal(emitted.status, 0, emitted.stderr || String(emitted.error));
    execute(emitted.stdout, expected);
  }, 240_000);
}

function rejects(source: string, stage0Message: RegExp, nativeMessage = stage0Message,
  commands: ("self-host-resolve" | "self-host-emit")[] = ["self-host-resolve", "self-host-emit"],
  files: Record<string, string> = {}): void {
  const directory = mkdtempSync("/tmp/z-native-semantic-reject-");
  try {
    const input = resolve(directory, "main.zs");
    for (const [name, text] of Object.entries(files)) writeFileSync(resolve(directory, name), text);
    writeFileSync(input, source);
    assert.throws(() => check(source, input), stage0Message);
    for (const command of commands) {
      const result = native(command, input);
      assert.equal(result.status, 1, result.stderr || String(result.error));
      assert.equal(result.stdout, "", "Invalid native semantics must not publish generated output");
      assert.match(result.stderr, nativeMessage);
      assert.doesNotMatch(result.stderr, /internal compiler error/);
      assert.ok(result.stderr.includes(directory), result.stderr);
      assert.match(result.stderr, /\.zs:\d+:\d+:/);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}

test("checks thread.spawn captures and results in both compilers", () => {
  const program = (declarations: string, body: string) => `
    import { thread } from "std/thread";
    ${declarations}
    async function main(): i32 {
      ${body}
    }
  `;
  // A worker owns a snapshot of every capture, so it cannot borrow one.
  for (const operation of ["(): void => { readings[0] = readings[0] + 1; }", "(): i32 => readings[0]",
    "async (): i32 => readings[0]"]) {
    rejects(program("", `
      let readings = Array<i32>(20, 22);
      const worker = thread.spawn(${operation});
      await worker;
      return 0;
    `), /thread\.spawn requires `move` for a capturing closure/);
  }
  rejects(program(`
    readonly class Managed { readonly value: i32; deinit {} }
  `, `
    const snapshot = new Managed({ value: 1 });
    const worker = thread.spawn(move (): i32 => snapshot.value);
    return await worker;
  `), /capture "snapshot" of type Managed cannot cross a native thread boundary: Managed has a custom deinit whose thread affinity is unknown/,
    undefined, ["self-host-resolve"]);
  rejects(program(`
    class Counter { total: i32; function increment(inout this): void { this.total = this.total + 1; } }
  `, `
    const counter = new Counter({ total: 1 });
    const worker = thread.spawn(move (): i32 => counter.total);
    return await worker;
  `), /capture "counter" of type Counter cannot cross a native thread boundary: Counter exposes mutable method "increment"/,
    undefined, ["self-host-resolve"]);
  rejects(program(`
    class Resource { value: i32; }
  `, `
    const worker = thread.spawn(move (): Resource => new Resource({ value: 1 }));
    const resource = await worker;
    return resource.value;
  `), /thread\.spawn result type "Resource" cannot cross a native thread boundary yet/,
    undefined, ["self-host-resolve"]);
  // A callable not `@thread(any)` keeps its captures on its executor.
  rejects(program(`
    class Counter { value: i32; }
    function make(counter: Counter): () => i32 {
      return move (): i32 => {
        counter.value = counter.value + 1;
        return counter.value;
      };
    }
  `, `
    const f = make(new Counter({ value: 0 }));
    const worker = thread.spawn(move (): i32 => f());
    return await worker;
  `), /capture "f" of type \S+ cannot cross a native thread boundary yet/,
    /capture "f" of type \(\) => i32 cannot cross a native thread boundary yet/, ["self-host-resolve"]);
  rejects(program(`
    function two(): i32 { return 2; }
    readonly class Box { readonly run: () => i32; }
  `, `
    const box = new Box({ run: two });
    const worker = thread.spawn(move (): i32 => {
      const run = box.run;
      return run();
    });
    return await worker;
  `), /capture "box" of type Box cannot cross a native thread boundary: Box\.run contains an executor-local function value/,
    undefined, ["self-host-resolve"]);
  // A captured value is held to the same rule in a synchronous or an async
  // worker: no custom deinit of unknown thread affinity and no unshareable
  // class identity anywhere in its storage.
  const managed = "struct Managed { label: String; deinit {} }";
  for (const [declarations, setup, use, type] of [
    [managed, 'const held = Managed({ label: "m" });', "held.label.byteLength", "Managed"],
    [managed, 'let held = Array<Managed>(); held.push(Managed({ label: "m" }));', "held.length", "Array<Managed>"],
    [`${managed}\n    struct Holder { inner: Managed; }`, 'const held = Holder({ inner: Managed({ label: "m" }) });',
      "held.inner.label.byteLength", "Holder"],
    ["class Mutable { value: i32; }\n    struct WithMutable { target: Mutable; }",
      "const held = WithMutable({ target: new Mutable({ value: 1 }) });", "usize(held.target.value)", "WithMutable"],
    ["function two(): usize { return 2; }\n    struct Calls { run: () => usize; }",
      "const held = Calls({ run: two });", "held.run()", "Calls"],
  ]) {
    for (const [modifier, pause] of [["", ""], ["async ", "await delay(1);"]]) {
      rejects(program(`
        import { delay } from "std/time";
        ${declarations}
      `, `
        ${setup}
        const worker = thread.spawn(${modifier}move (): usize => { ${pause} return ${use}; });
        const result = await worker;
        return 0;
      `), new RegExp(`capture "held" of type ${type} cannot cross a native thread boundary yet`));
    }
  }
}, 240_000);

test("requires `move this` on async struct methods, as Stage 0 does", () => {
  rejects(`
    struct Counter {
      value: i32;
      async function read(): i32 { return this.value; }
    }
    async function main(): i32 { return 0; }
  `, /an async struct method must take ownership with `move this` in the first async tier/,
    /error\[Z0704\]: an async struct method must take ownership with `move this` in the first async tier/,
    ["self-host-resolve"]);
}, 240_000);

test("requires named storage for async borrows a task frame cannot hold, as Stage 0 does", () => {
  const program = (body: string) => `
    struct Report { value: i32; }
    async function inspect(in report: Report): i32 { return report.value; }
    async function make(): Report { return Report({ value: 1 }); }
    async function main(): i32 {
      ${body}
    }
  `;
  const message = /an async immutable borrow requires named storage in this task-frame tier/;
  const nativeMessage = /error\[Z0704\]: an async immutable borrow requires named storage in this task-frame tier/;
  // A spawned child outlives the statement, so a fresh value has no owner.
  rejects(program(`
    const pending = task inspect(Report({ value: 1 }));
    return await pending;
  `), message, nativeMessage, ["self-host-resolve"]);
  // A call result is not a fresh aggregate the awaiting frame materializes.
  rejects(program(`
    return await inspect(await make());
  `), message, nativeMessage, ["self-host-resolve"]);
}, 240_000);

test("checks view results and numeric constant conversions in both compilers", () => {
  const prelude = `
    struct Doc { id: i32; title: String; }
    struct Lib { docs: Array<Doc>; METHOD }
  `;
  const viewCases: [string, string, RegExp][] = [
    ["function first(inout this): view Doc { return this.docs[0]; }", "",
      /a view return requires a synchronous, non-throwing borrowed instance method/],
    ["static function first(in lib: Lib): view Doc { return lib.docs[0]; }", "",
      /a view return requires a synchronous, non-throwing borrowed instance method/],
    ["", "async function pick(in lib: Lib): view Doc { return lib.docs[0]; }",
      /a parameter-provenanced view result requires a synchronous, non-throwing Z function/],
  ];
  for (const [method, declaration, message] of viewCases) {
    rejects(`${prelude.replace("METHOD", method)}
      ${declaration}
      function main(): i32 { return 0; }
    `, message, message, ["self-host-resolve"]);
  }
  // A literal takes the conversion's target type; a signed constant must fit it.
  const conversionCases: [string, RegExp][] = [
    ["u8(300)", /integer literal 300 does not fit u8/],
    ["u64(-1)", /constant integer value -1 cannot convert to u64/],
    ["i8(-200)", /constant integer value -200 cannot convert to i8/],
  ];
  for (const [conversion, message] of conversionCases) {
    rejects(`function main(): i32 {
      const value = ${conversion};
      return 0;
    }`, message, message, ["self-host-resolve"]);
  }
}, 240_000);

test("keeps named callable signatures and executor contracts checked", () => {
  rejects(`
    function wrong(value: String): i32 { return 0; }
    function apply(handler: (value: i32) => i32): i32 { return handler(1); }
    function main(): i32 { return apply(wrong); }
  `, /expected|assign|function type/, /expected|assign|function type/);
  rejects(`
    import { thread } from "std/thread";

    @thread(main)
    function mainOnly(value: i32): i32 { return value; }
    function apply(handler: @thread(any) (value: i32) => i32): i32 { return handler(1); }
    function main(): i32 { return apply(mainOnly); }
  `, /thread|executor|expected/, /thread|executor|expected/);
}, 240_000);

test("evaluates an awaited hop's arguments on the calling thread in both compilers", () => {
  // Only the call hops to thread.main: an argument that needs thread.main
  // hops on its own, as in `await show(await window.currentTitle())`.
  const source = `
    import { thread } from "std/thread";
    @thread(main)
    class Window {
      title: String;
      constructor(title: String) { this.title = title; }
      function currentTitle(): String { return copy this.title; }
    }
    @thread(main)
    function show(title: String): usize { return title.byteLength; }
    @thread(main)
    async function main(): i32 {
      const window = new Window("main");
      const worker = thread.spawn(async move (): usize => {
        return await show(window.currentTitle());
      });
      return i32(await worker);
    }
  `;
  rejects(source, /method "Window"\."currentTitle" requires thread\.main executor context/,
    /error\[Z0711\]: method "Window\.currentTitle" requires thread\.main executor context/);
  assert.throws(() => check(source, "hop-argument.zs"), (error: unknown) => (error as { code?: string }).code === "Z0711");
}, 240_000);

test("does not permit mutable callable arguments from immutable receivers", () => {
  rejects(`
    struct Counter {
      value: i32;
      function invalid(handler: (inout counter: Counter) => i32): i32 {
        return handler(inout this);
      }
    }
    function main(): i32 { return 0; }
  `, /mutable|inout|immutable/, /mutable|inout|immutable/);
}, 240_000);

test("requires deinitializers to complete without nonlocal control flow", () => {
  for (const body of [
    "return;",
    "if (true) { return; }",
    "while (false) { return; }",
    "unsafe { return; }",
    "const selected = if (true) { return; select 1; } else { select 2; };",
    "match (Option<i32>.some(1)) { some(value) => { return; } none => {} }",
  ]) {
    for (const declaration of ["struct", "class"]) {
      rejects(`${declaration} Owner { deinit { ${body} } }
        function main(): i32 { return 0; }`, /deinit cannot contain/, /deinit cannot contain/);
    }
  }
}, 240_000);

test("checks dependent literal ranges and concrete parameter types at specialization", () => {
  for (const [type, literal, message] of [
    ["u8", "300", /literal 300.*u8.*specialization/],
    ["u8", "-1", /literal -1.*u8.*specialization/],
    ["String", "36", /(numeric type.*String|expected String, found i32).*specialization/],
  ] as const) {
    for (const body of [
      `let values = Array<T>(); values.push(${literal});`,
      `const value = accept<T>(${literal});`,
    ]) {
      rejects(`
        function accept<T>(value: T): T { return value; }
        function fill<T>(): void { ${body} }
        function main(): i32 { fill<${type}>(); return 0; }
      `, /does not fit|expected String|expected .*String|numeric/, message, ["self-host-emit"]);
    }
  }
}, 240_000);

test("keeps reachable implementation type names unimportable", () => {
  rejects(`
    import { Hidden } from "./implementation.zs";
    function main(): i32 { return 0; }
  `, /no export|not export/, /no export|not export/, undefined, {
    "implementation.zs": `struct Hidden { value: i32; }
      export struct Holder { items: Array<Hidden>; }`,
  });
}, 240_000);

test("keeps private and package-internal members restricted through hidden elements", () => {
  for (const visibility of ["private", "internal"]) {
    for (const use of ["holder.items[0].secret", "holder.items[0].hiddenMethod()"] ) {
      rejects(`
        import { createHolder } from "./implementation.zs";
        function main(): i32 { const holder = createHolder(); return ${use}; }
      `, /private|internal/, /private|internal/, undefined, {
        "implementation.zs": `
          struct Hidden {
            ${visibility} secret: i32;
            ${visibility} function hiddenMethod(): i32 { return this.secret; }
            static function create(): Hidden { return Hidden({ secret: 42 }); }
          }
          export struct Holder { items: Array<Hidden>; }
          export function createHolder(): Holder {
            let items = Array<Hidden>(); items.push(Hidden.create());
            return Holder({ items });
          }
        `,
      });
    }
  }
}, 240_000);

test("validates concrete generic equality operands before C emission", () => {
  for (const operator of ["==", "!="]) {
    for (const [declaration, type, value] of [
      ["struct Item { value: i32; }", "Item", "Item({ value: 1 })"],
      ["enum Item { some i32, none, }", "Item", "Item.some(1)"],
      ["", "Array<i32>", "Array<i32>(1)"],
    ]) {
      rejects(`
        ${declaration}
        function compare<T>(in a: Array<T>, in b: Array<T>): boolean { return a[0] ${operator} b[0]; }
        function main(): i32 {
          const a = Array<${type}>(${value});
          if (compare<${type}>(a, a)) return 1;
          return 0;
        }
      `, /requires matching .*operands/, /comparable operands/, ["self-host-emit"]);
    }
  }
}, 240_000);

test("validates imported and transitively demanded generic comparisons", () => {
  const library = resolve(projectRoot, "tests/fixtures/native-semantic-parity/generic-equality-library.zs");
  for (const [call, setup] of [
    ["forwarded<Item>(a, a)", ""],
    ["checker.same(a, a)", "const checker = Checker<Item>();"],
    ["method.different<Item>(a, a)", "const method = MethodChecker();"],
  ]) {
    rejects(`
      import { forwarded, Checker, MethodChecker } from "./generic-equality-library.zs";
      struct Item { value: i32; }
      function main(): i32 {
        const a = Array<Item>(Item({ value: 1 }));
        ${setup}
        if (${call}) return 1;
        return 0;
      }
    `, /requires matching .*operands/, /comparable operands/, ["self-host-emit"], {
      "generic-equality-library.zs": readFileSync(library, "utf8"),
    });
  }
}, 240_000);

test("keeps overlapping indexed call loans exclusive", () => {
  rejects(`
    function append(inout values: Array<i32>, in value: i32): void { values.push(value); }
    struct Lists {
      next: Array<i32>;
      function invalid(inout this): void { append(inout this.next, this.next[0]); }
    }
    function main(): i32 { return 0; }
  `, /overlapping/);
}, 240_000);

test("does not infer disjoint storage through potentially aliased ARC fields", () => {
  rejects(`
    class Counter { value: i32; }
    class Holder {
      counter: Counter;
      function inspect(inout this, in observed: Counter): void { this.counter.value = observed.value; }
    }
    function main(): i32 {
      let holder = new Holder({ counter: new Counter({ value: 7 }) });
      holder.inspect(in holder.counter);
      return 0;
    }
  `, /overlapping/);
  rejects(`
    class Counter {
      value: i32;
      function combine(inout this, in observed: Counter): void { this.value = observed.value; }
    }
    struct Pair { left: Counter; right: Counter; }
    function inspect(inout pair: Pair): void { pair.left.combine(pair.right); }
    function main(): i32 {
      const shared = new Counter({ value: 7 });
      let pair = Pair({ left: shared, right: shared });
      inspect(inout pair);
      return 0;
    }
  `, /overlapping/);
  rejects(`
    import { Counter as Left } from "./counter.zs";
    import { Counter as Right } from "./counter.zs";
    struct Pair { left: Left; right: Right; }
    function inspect(inout pair: Pair): void { pair.left.combine(pair.right); }
    function main(): i32 {
      const shared = new Left({ value: 7 });
      let pair = Pair({ left: shared, right: shared });
      inspect(inout pair);
      return 0;
    }
  `, /overlapping/, /overlapping/, ["self-host-resolve", "self-host-emit"], {
    "counter.zs": `export class Counter {
      value: i32;
      function combine(inout this, in observed: Counter): void { this.value = observed.value; }
    }`,
  });
}, 240_000);

test("does not permit main-only cleanup inside a thread-any deinitializer", () => {
  rejects(`
    import { thread } from "std/thread";
    struct Backend {
      handle: i32;

      @thread(main)
      function release(inout this): void { this.handle = 0; }
    }
    struct Owner {
      backend: Backend;

      @thread(any)
      deinit { this.backend.release(); }
    }
    function main(): i32 { return 0; }
  `, /thread.main/);
}, 240_000);

test("reports an unresolved capacity argument without an empty found type", () => {
  rejects(`
    function capacity(value: Slice<u8>): void {
      const bytes = Array<u8>.withCapacity(value.capacity);
    }
    function main(): i32 { return 0; }
  `, /capacity/, /type Slice<u8> has no field capacity/);
}, 240_000);

test("does not give ordinary immutable receivers teardown privileges", () => {
  rejects(`
    struct Backend {
      handle: i32;
      function release(inout this): void { this.handle = 0; }
    }
    struct Owner {
      backend: Backend;
      function inspect(): void { this.backend.release(); }
    }
    function main(): i32 { return 0; }
  `, /immutable/);
}, 240_000);

test("does not consume the borrowed deinitializer receiver", () => {
  rejects(`
    struct Owner {
      value: String;
      function consume(move this): void {}
      deinit { this.consume(); }
    }
    function main(): i32 { const owner = Owner({ value: "owned" }); return 0; }
  `, /borrowed/);
}, 240_000);

test("keeps a view live through nested blocks when it is used after them", () => {
  const prefix = "function inspect(in value: i32): i32 { return value; }\nfunction main(): i32 {\n  let values = Array<i32>(1, 2);\n  let flag = true;\n  const first = view values[0];\n";
  for (const block of [
    "{ values.push(3); }",
    "unsafe { values.uncheckedSet(1, 3); }",
    "if (flag) { values.push(3); }",
    "while (flag) { values.push(3); flag = false; }",
  ]) {
    rejects(`${prefix}  ${block}\n  const seen = inspect(first);\n  return 0;\n}`,
      /cannot mutate "values" while view "first" is live/, undefined, ["self-host-resolve"]);
  }
  // A view whose last use comes first, or lies inside the block, is released.
  const directory = mkdtempSync("/tmp/z-native-nested-views-");
  try {
    for (const body of [
      "const seen = inspect(first); { values.push(3); }",
      "{ const seen = inspect(first); } values.push(3);",
      "if (flag) { const seen = inspect(first); } values.push(3);",
    ]) {
      const source = `${prefix}  ${body}\n  return 0;\n}`;
      const input = resolve(directory, "main.zs");
      writeFileSync(input, source);
      check(source, input);
      const result = native("self-host-resolve", input);
      assert.equal(result.status, 0, `${body}\n${result.stderr}`);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
});

test("native console writes Z values and marks other values as its tier boundary", () => {
  const directory = mkdtempSync("/tmp/z-native-console-");
  try {
    const input = resolve(directory, "main.zs");
    // A struct is written; a Map is not yet.
    const source = `import console from "std/console";
      import { Map } from "std/collections";
      struct Point { x: i32; y: i32; }
      function main(): i32 {
        const point = Point({ x: 1, y: 2 });
        console.log("point", point);
        let counts = Map<String, i32>();
        counts.set("one", 1);
        console.log("counts", counts);
        return 0;
      }`;
    writeFileSync(input, source);
    check(source, input);
    const resolved = native("self-host-resolve", input);
    assert.equal(resolved.status, 1, resolved.stdout);
    assert.match(resolved.stderr, /main\.zs:9:31: error\[Z1000\]: console formatting of "Map<String, i32>" is not executable in the native compiler yet; numbers, booleans, Strings, and Z structs, enums, classes, Arrays, and Slices of them are supported/);
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("native console borrows Strings only from storage or literals, like Stage 0", () => {
  const prefix = `import console from "std/console";
    struct Holder { text: String; }
    function make(): String { return "x"; }
    function main(): i32 {
      const name = make();
      const holder = Holder({ text: make() });
      const flag = true;
      `;
  const program = (argument: string) => `${prefix}console.log(${argument});\n      return 0;\n    }`;
  // Native used to accept these and emit C that takes the address of an rvalue.
  for (const argument of ["make()", "name, make()", "flag ? name : name"]) {
    rejects(program(argument),
      /console formatting of a cleanup-bearing temporary requires stored ownership/,
      /error\[Z0402\]: console formatting of a cleanup-bearing temporary requires stored ownership/);
  }
  const directory = mkdtempSync("/tmp/z-native-console-storage-");
  try {
    for (const argument of ["name", "holder.text", '"literal"', "`${name}!`", "`${make()}`"]) {
      const source = program(argument);
      const input = resolve(directory, "main.zs");
      writeFileSync(input, source);
      check(source, input);
      const result = native("self-host-resolve", input);
      assert.equal(result.status, 0, `${argument}\n${result.stderr}`);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("checks each generic instance with its concrete types in both compilers", () => {
  // A by-value T used twice moves it twice once T has cleanup.
  rejects(`
    function twice<T>(value: T): Array<T> {
      let items = Array<T>();
      items.push(value);
      items.push(value);
      return items;
    }
    function main(): i32 {
      const numbers = twice(7);
      const text: String = "owned";
      const texts = twice(text);
      return numbers.length == texts.length ? 0 : 1;
    }
  `, /use of moved value "value"/, /use of moved value "value" \(in specialization twice<T = String>\)/, ["self-host-emit"]);
  // A block copy needs cleanup-free elements.
  rejects(`
    function appendAll<T>(inout target: Array<T>, items: Slice<T>): void { target.append(items); }
    function main(): i32 {
      let names = Array<String>("a");
      const more = Array<String>("b");
      appendAll(inout names, more);
      return 0;
    }
  `, /Array\.append requires a cleanup-free element type, found String/,
    /Array\.append requires a cleanup-free element type, found String \(in specialization appendAll<T = String>\)/, ["self-host-emit"]);
  // A method of a generic aggregate is checked with its receiver's arguments.
  rejects(`
    struct Pair<T> {
      left: T;
      right: T;
      function both(): Array<T> {
        let items = Array<T>();
        items.push(this.left);
        return items;
      }
    }
    function main(): i32 {
      const pair = Pair<String>({ left: "a", right: "b" });
      return pair.both().length == 1 ? 0 : 1;
    }
  `, /cannot move an ownership-bearing field or element out of its owner/,
    /cannot move an ownership-bearing field or element out of its owner \(in specialization (both|Pair)<T = String>\)/, ["self-host-emit"]);
  // A generic class constructor and a generic deinit are checked per instance too.
  rejects(`
    class Keeper<T> {
      first: T;
      second: T;
      constructor(value: T) {
        this.first = value;
        this.second = value;
      }
    }
    function main(): i32 {
      const numbers = new Keeper<u32>(7);
      const text: String = "owned";
      const texts = new Keeper<String>(text);
      return numbers.first + numbers.second == 14 ? 0 : 1;
    }
  `, /use of moved value "value"/, /use of moved value "value" \(in specialization Keeper<T = String>\)/, ["self-host-emit"]);
  rejects(`
    struct Holder<T> {
      item: T;
      log: Array<T>;
      deinit {
        this.log.push(this.item);
      }
    }
    function main(): i32 {
      const numbers = Holder<u32>({ item: 1, log: Array<u32>() });
      const texts = Holder<String>({ item: "owned", log: Array<String>() });
      return 0;
    }
  `, /cannot move an ownership-bearing field or element out of its owner/,
    /cannot move an ownership-bearing field or element out of its owner \(in specialization Holder<T = String>\)/, ["self-host-emit"]);
}, 240_000);

test("lowers a dispatch loop into tail-called handlers and rejects loops it cannot lower", () => {
  const input = resolve(projectRoot, "tests/fixtures/native-semantic-parity/dispatch-loop.zs");
  const stage0 = compileToC(readFileSync(input, "utf8"), input);
  assert.match(stage0, /__attribute__\(\(musttail\)\) return _z_dispatch_Z_Machine_run_\d+_table\[/);
  assert.match(stage0, /#if Z_DISPATCH_THREADED\n/);
  // A C compiler without the attributes gets the ordinary loop, same output.
  const expected = "acc 55\nsteps 35 shown 1\nresult 55\nsteps 7 shown 0\nlimited -2\nsum 55 2\n";
  execute(stage0, expected, ["-DZ_DISPATCH_THREADED=0"]);
  const emitted = native("self-host-emit", input);
  assert.equal(emitted.status, 0, emitted.stderr || String(emitted.error));
  assert.match(emitted.stdout, /__attribute__\(\(musttail\)\) return _z_dispatch_Z_Machine_run_\d+_table\[/);
  execute(emitted.stdout, expected, ["-DZ_DISPATCH_THREADED=0"]);
  const machine = (loop: string, enumeration = "enum Op { a, b }", before = "", extra = ""): string => `
    ${enumeration}
    struct M {
      ops: Array<Op>;
      function run(inout this): i32 {
        let i: usize = 0;
        ${before}
        ${loop}
        return 0;
      }
    }
    ${extra}
    function main(): i32 { let m = M({ ops: Array<Op>() }); m.ops.push(Op.b); return m.run(); }`;
  const ordinary = (arms: string, prefix = "const op = this.ops[i];\ni = i + 1;"): string => `dispatch while (true) {
    ${prefix}
    match (op) {
      ${arms}
    }
  }`;
  for (const [source, message] of [
    [machine(`dispatch while (i < 3) { const op = this.ops[i]; match (op) { a => { continue; } b => { break; } } }`),
      /dispatch loop: the condition must be `true`/],
    [machine(ordinary("a => { continue; }\nb => { return 1; }")), /dispatch loop: `return` cannot leave a dispatch loop/],
    [machine(`dispatch while (true) { i = i + 1; if (i > 3) { break; } }`),
      /dispatch loop: the body needs a `match`, whose arms become the handlers/],
    [machine(ordinary("a => { continue; }\nb => { break; }", "const op = this.ops[i];\nif (i > 3) { break; }")),
      /dispatch loop: only declarations, assignments, and expressions may come before the `match`/],
    [machine(ordinary("a => { const f = (): i32 => 1; continue; }\nb => { break; }")),
      /dispatch loop: a closure cannot be created in a dispatch loop/],
    [machine(ordinary("a(value) => { continue; }\nb => { break; }"), "enum Op { a i32, b }"),
      /dispatch loop: the `match` subject must be an enum without payloads/],
    [machine(ordinary("a => { const n = name.byteLength; continue; }\nb => { break; }"), undefined, `let name: String = "z";`),
      /dispatch loop: "name" is carried through the loop and must be plain data, not String/],
    [machine(ordinary(`a => { dispatch while (true) { const inner = this.ops[0]; match (inner) { a => { break; } b => { break; } } } continue; }
      b => { break; }`)), /dispatch loop: dispatch loops cannot nest/],
  ] as const) {
    rejects(source, message);
  }
}, 240_000);

test("places inline and cold functions in both compilers and rejects marks with nothing to place", () => {
  const input = resolve(projectRoot, "tests/fixtures/native-semantic-parity/optimization-marks.zs");
  const stage0 = compileToC(readFileSync(input, "utf8"), input);
  assert.match(stage0, /static Z_INLINE_ALWAYS int32_t _z_function_add\(/);
  assert.match(stage0, /static Z_COLD_FUNCTION int32_t _z_function_fail\(/);
  assert.match(stage0, /#define Z_COLD_FUNCTION __attribute__\(\(cold, noinline, minsize\)\)/);
  const emitted = native("self-host-emit", input);
  assert.equal(emitted.status, 0, emitted.stderr);
  assert.match(emitted.stdout, /inline __attribute__\(\(always_inline\)\) int32_t _z_function_\d+_add\(/);
  assert.match(emitted.stdout, /Z_COLD_FUNCTION int32_t _z_function_\d+_fail\(/);
  for (const [source, message] of [
    [`inline function fact(n: i32): i32 { return n <= 1 ? 1 : n * fact(n - 1); }
      function main(): i32 { return fact(3) == 6 ? 0 : 1; }`, /inline function "fact" cannot call itself/],
    [`struct Walker { depth: i32; inline function walk(n: i32): i32 { return n == 0 ? 0 : this.walk(n - 1); } }
      function main(): i32 { const walker = Walker({ depth: 0 }); return walker.walk(2); }`, /inline function "walk" cannot call itself/],
    [`inline async function later(): i32 { return 1; }
      function main(): i32 { return 0; }`, /`inline` cannot modify an async function/],
    [`inline cold function both(): i32 { return 1; }
      function main(): i32 { return both() - 1; }`, /a function cannot be both `inline` and `cold`/],
    ["inline function main(): i32 { return 0; }", /`main` cannot be inline/],
    [`@abi(c)
      export inline function answer(): i32 { return 42; }
      function main(): i32 { return 0; }`, /a C-exported function cannot be inline; C calls it by its symbol/],
  ] as const) {
    rejects(source, message);
  }
}, 240_000);

test("holds each generic instance's explicit copies to what native lowering copies", () => {
  const directory = mkdtempSync("/tmp/z-native-instance-copy-");
  try {
    const input = resolve(directory, "main.zs");
    const source = `import { Map } from "std/collections";
      function twin<T>(value: T): Array<T> {
        let items = Array<T>();
        items.push(copy value);
        items.push(value);
        return items;
      }
      function main(): i32 {
        const numbers = twin(u32(1));
        let table = Map<u32, u32>();
        table.set(1, 2);
        const tables = twin(table);
        return numbers.length + tables.length == 4 ? 0 : 1;
      }`;
    writeFileSync(input, source);
    check(source, input);
    const emitted = native("self-host-emit", input);
    assert.equal(emitted.status, 1, emitted.stdout);
    assert.match(emitted.stderr, /error\[Z1000\]: explicit copy of "Map<u32, u32>" is not executable in the native compiler yet \(in specialization twin<T = Map<u32, u32>>\)/);
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("holds in arguments to stored values and the temporaries a call can lend", () => {
  const prelude = `
    struct Named { name: String; }
    class Holder { readonly value: u32; constructor(in value: u32) { this.value = value; } }
    struct Counter { total: u32; function add(in amount: u32): u32 { return this.total + amount; } }
    function four(): u32 { return 4; }
    function show<T>(in value: T): void {}
    function take(in value: u32): u32 { return value; }
    function takeNamed(in value: Named): usize { return value.name.byteLength; }
  `;
  const stored = (name: string) => new RegExp(`borrowed argument to "${name}" must be stored or a struct literal`);
  const cases: [string, RegExp, RegExp?][] = [
    ["const result = take(x + 1);", stored("take")],
    ["const result = take(four());", stored("take")],
    ["const result = counter.add(2);", stored("add")],
    ["const holder = new Holder(3);", stored("constructor")],
    ["show(x + 1);", stored("show")],
  ];
  const program = (statement: string) => `${prelude}
    function main(): i32 {
      const x: u32 = 4;
      const counter = Counter({ total: 1 });
      ${statement}
      return 0;
    }
  `;
  // A literal lent to a call once reached C as the address of an rvalue.
  rejects(program("const result = take(7);"), stored("take"));
  for (const [statement, stage0Message, nativeMessage] of cases) {
    rejects(program(statement), stage0Message, nativeMessage ?? stage0Message, ["self-host-resolve"]);
  }
  rejects(`${prelude}
    function apply(handler: (in value: u32) => u32): u32 { return handler(7); }
    function main(): i32 { return 0; }
  `, stored("handler"), stored("handler"), ["self-host-resolve"]);
  // A std function's `in` parameter lends storage too; these once reached C
  // as the address of an rvalue.
  const stdProgram = (statement: string) => `import fs from "std/fs";
    function name(): String { return "made"; }
    function main(): i32 {
      const folder = "made";
      ${statement}
      return 0;
    }
  `;
  rejects(stdProgram("const made = attempt fs.createDirectories(copy folder);"), stored("createDirectories"),
    stored("createDirectories"), ["self-host-resolve"]);
  rejects(stdProgram("const found = fs.exists(name());"), stored("exists"), stored("exists"), ["self-host-resolve"]);
}, 240_000);

test("rejects calling a local value that shadows a function", () => {
  for (const signature of ["(value: u32): u32", "<T>(value: T): T"]) {
    rejects(`
      struct Pair { left: u32; right: u32; }
      function pair${signature} { return value; }
      function main(): i32 {
        const pair = Pair({ left: 3, right: 4 });
        const next = pair(u32(5));
        return 0;
      }
    `, /"pair" is not callable/, /"pair" is not callable/, ["self-host-resolve"]);
  }
}, 240_000);

test("names the parameter when an inout argument has no binding to name", () => {
  // An indexed element is not a mutable binding; there is no name to quote.
  rejects(`
    struct Entity { name: String; hp: i32; }
    function heal(inout entity: Entity): void { entity.hp = entity.hp + 1; }
    function main(): i32 {
      let values = Array<Entity>(Entity({ name: "a", hp: 1 }));
      heal(inout values[0]);
      return 0;
    }
  `, /"heal" requires inout <mutable binding> for parameter 1/, /"heal" requires inout <mutable binding> for parameter 1/,
    ["self-host-resolve"]);
}, 240_000);

test("reads a view of a number as its value without loosening operand types", () => {
  // The view is read as an i32, so it still does not mix with an i64.
  rejects(`
    function wide(in values: Array<i32>): i64 {
      const first = view values[0];
      const other: i64 = 2;
      return first * other;
    }
    function main(): i32 { return 0; }
  `, /operator "\*" requires matching numeric operands/, /main\.zs:5:\d+: (error: )?operator \* requires matching numeric operands/);
}, 240_000);

test("keeps optional chaining an immutable borrow of its receiver in both compilers", () => {
  const program = (body: string) => `
    struct Display { name: String; }
    struct Session {
      userId: i32;
      displayName: String;
      screen: Display;
      function shown(): view Display { return this.screen; }
      function add(extra: i32): i32 { return this.userId + extra; }
      function bump(inout this): void { this.userId = this.userId + 1; }
    }
    function pick(): Option<Session> {
      return Option.some(Session({ userId: 1, displayName: "a", screen: Display({ name: "b" }) }));
    }
    async function next(value: i32): i32 { return value + 1; }
    ${body}
  `;
  // Never an assignment target, at any depth of the path.
  rejects(program(`
    function main(): i32 {
      let session = pick();
      session?.userId = 4;
      return 0;
    }
  `), /optional chaining is never an assignment target/,
    /main\.zs:18:16: error(\[Z0206\])?: optional chaining is never an assignment target/);
  // A method that mutates its receiver needs an explicit match.
  rejects(program(`
    function main(): i32 {
      let session = pick();
      session?.bump();
      return 0;
    }
  `), /mutable method "bump" cannot be called through optional chaining/,
    /main\.zs:18:16: (error: )?optional call cannot invoke inout receiver method "bump"; use an explicit match/);
  // A view of a receiver the expression made would outlive it.
  rejects(program(`
    function main(): i32 {
      const name = pick()?.displayName;
      return 0;
    }
  `), /a cleanup-bearing optional field projection requires a named owner binding/,
    /main\.zs:17:\d+: (error: )?a cleanup-bearing optional field projection requires a named owner binding/);
  rejects(program(`
    function main(): i32 {
      const screen = pick()?.shown();
      return 0;
    }
  `), /a view-returning optional method requires a named owner binding/,
    /main\.zs:17:\d+: (error: )?a view-returning optional method requires a named owner binding/);
  // The receiver stays borrowed while a call's arguments run.
  rejects(program(`
    async function main(): i32 {
      const session = pick();
      const sum = session?.add(await next(1));
      return 0;
    }
  `), /cannot await while borrowed storage/,
    /main\.zs:18:\d+: error\[Z0704\]: cannot await in the arguments of a call through `\?\.`: its receiver is borrowed until the call returns; bind the awaited value first/,
    ["self-host-emit"]);
}, 240_000);

test("rejects a select with no value to give in both compilers", () => {
  const message = /\.zs:\d+:\d+: (error: )?select requires an enclosing value-producing block/;
  rejects(`
    function main(): i32 {
      select 42;
      return 0;
    }
  `, message, message, ["self-host-resolve"]);
  // Stage 0 takes only an arm block's final `select`. Native gives an
  // earlier one to the arm as well; an async function's frame cannot run
  // that yet, which native names.
  rejects(`
    import { delay } from "std/time";
    enum Kind { one, two }
    async function pick(kind: Kind): i32 {
      await delay(1);
      const value = match (kind) {
        one => 1;
        two => {
          if (kind == Kind.two) {
            select 7;
          }
          select 2;
        }
      };
      return value;
    }
    async function main(): i32 { return await pick(Kind.two); }
  `, message, /main\.zs:10:\d+: error\[Z1000\]: a `select` before the end of a match arm's block is not executable in an async function in the native compiler yet; make it the block's last statement/,
    ["self-host-emit"]);
  // A statement-form scope has no value.
  rejects(`
    async function main(): i32 {
      async scope {
        select 3;
      }
      return 0;
    }
  `, message, message, ["self-host-resolve"]);
}, 240_000);

test("requires copy or move to destructure a named owner in both compilers", () => {
  const message = /destructuring owned Named requires explicit copy or move/;
  rejects(`
    struct Named { name: String; count: i32; }
    function main(): i32 {
      const whole = Named({ name: "owned", count: 1 });
      const { name, count } = whole;
      return name.byteLength == 5 ? count : 0;
    }
  `, message, message, ["self-host-resolve"]);
  // A field of a named owner is named storage too.
  rejects(`
    struct Named { name: String; count: i32; }
    struct Outer { inner: Named; }
    function main(): i32 {
      const outer = Outer({ inner: Named({ name: "owned", count: 1 }) });
      const { name, count } = outer.inner;
      return name.byteLength == 5 ? count : 0;
    }
  `, message, message, ["self-host-resolve"]);
}, 240_000);

test("reports a match value native cannot place as Z1000", () => {
  // Native runs a match value anywhere an expression may be, except where
  // nothing can run ahead of it. Stage 0 rejects the first and third of
  // these with its direct-value rule, and async closures outside
  // thread.spawn. A synchronous closure's expression body is a statement of
  // its own, so a match runs there (native-closure-match-body.zs).
  const value = "match (kind) { one => 1; two => 2; }";
  const bodies = [
    `let n = 0; while (n < ${value}) { n = n + 1; } return n;`,
    `const pick = async (kind: Kind): i32 => ${value}; return 0;`,
    `const outer = match (kind) { one => id(${value}); two => 5; }; return outer;`,
  ];
  const directory = mkdtempSync("/tmp/z-native-match-position-");
  try {
    const input = resolve(directory, "main.zs");
    for (const body of bodies) {
      writeFileSync(input, `
        enum Kind { one, two }
        function id(value: i32): i32 { return value; }
        function run(kind: Kind): i32 { ${body} }
        function main(): i32 { return run(Kind.two); }
      `);
      const emitted = native("self-host-emit", input);
      assert.equal(emitted.status, 1, `${body}: ${emitted.stdout}`);
      assert.match(emitted.stderr, /main\.zs:\d+:\d+: error\[Z1000\]: a match value is not executable here in the native compiler yet; bind it with `const` or `let` first/, body);
      assert.doesNotMatch(emitted.stderr, /internal compiler error/, body);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("keeps a loop value's rules and names where native cannot run one", () => {
  const loop = (body: string) => `while (n < 3) { n = n + 1; ${body} } else { select 1; }`;
  // The loop is left only with a value.
  rejects(`function main(): i32 { let n = 0; const v = ${loop("if (n == 2) break;")}; return v; }`,
    /break cannot exit a value-producing loop without a value/);
  // An async function's frame does not run one: the same rule as Stage 0.
  rejects(`import { delay } from "std/time";
    async function pick(): i32 { let n = 0; await delay(1); const v = ${loop("if (n == 2) { select 7; }")}; return v; }
    async function main(): i32 { return await pick(); }`,
    /value-producing while expressions are not executable in async functions yet/,
    /main\.zs:2:\d+: error\[Z0700\]: value-producing while expressions are not executable in async functions yet/,
    ["self-host-emit"]);
  // Native runs a loop value as the whole value of a binding. Stage 0 also
  // takes one as an assignment's value or a call's direct statement value.
  const directory = mkdtempSync("/tmp/z-native-loop-position-");
  try {
    const input = resolve(directory, "main.zs");
    const value = loop("if (n == 2) { select 7; }");
    for (const body of [`return ${value};`, `let v = 0; v = ${value}; return v;`, `return id(${value});`]) {
      writeFileSync(input, `
        function id(value: i32): i32 { return value; }
        function main(): i32 { let n = 0; ${body} }
      `);
      const emitted = native("self-host-emit", input);
      assert.equal(emitted.status, 1, `${body}: ${emitted.stdout}`);
      assert.match(emitted.stderr, /main\.zs:\d+:\d+: error\[Z1000\]: a value-producing while loop is not executable here in the native compiler yet; bind it with `const` or `let` first/, body);
      assert.doesNotMatch(emitted.stderr, /internal compiler error/, body);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("keeps an if value's rules and names where native cannot run one", () => {
  // No branch gives the binding a value: the same rule as Stage 0.
  rejects(`function main(): i32 { const flag = false; const v = if (flag) { return 4; } else { return 0; }; return v; }`,
    /cannot bind a value from an expression that never produces one/);
  // Nor does a loop that never selects and whose `else` block only returns.
  rejects(`function main(): i32 { let n = 0; const v = while (n < 1) { n = n + 1; } else { return 0; }; return v; }`,
    /cannot bind a value from an expression that never produces one/);
  const directory = mkdtempSync("/tmp/z-native-if-position-");
  try {
    const input = resolve(directory, "main.zs");
    // An `else` block that only leaves gives no value: the loop's type is
    // the one its `select` statements give. Stage 0 checks this program and
    // then emits C that does not compile, so the native output is recorded.
    const searched = `import console from "std/console";
      function label(in names: Array<String>): String {
        const picked = for (const name of names) {
          if (name.byteLength > 2) { select \`<\${name}>\`; }
        } else {
          return "none";
        };
        return picked;
      }
      function main(): i32 {
        let names = Array<String>(); names.push("al"); names.push("carol");
        let short = Array<String>(); short.push("x");
        const picked = label(names);
        const none = label(short);
        console.log(\`\${picked} \${none}\`);
        return 0;
      }`;
    writeFileSync(input, searched);
    check(searched, input);
    const searchedEmit = native("self-host-emit", input);
    assert.equal(searchedEmit.status, 0, searchedEmit.stderr);
    execute(searchedEmit.stdout, "<carol> none\n");
    const cases: [string, RegExp][] = [
      // Its selects must agree with each other.
      [`function main(): i32 { let n = 0; const v = while (n < 3) { n = n + 1; if (n == 1) { select 1; } if (n == 2) { select "two"; } } else { return 0; }; return 0; }`,
        /main\.zs:\d+:\d+: (error: )?expected i32, found String/],
      // Stage 0 runs these two. Native runs an if value as the whole
      // value of a binding or a return.
      [`function main(): i32 { let v = 0; v = if (v == 0) { select 1; } else { select 2; }; return v - 1; }`,
        /error\[Z1000\]: a value-producing if is not executable here in the native compiler yet; bind it with `const` or `let` first/],
      [`function main(): i32 { const v = if (true) { select if (true) { select 1; } else { select 3; }; } else { select 2; }; return v - 1; }`,
        /error\[Z1000\]: a value-producing if is not executable here in the native compiler yet; bind it with `const` or `let` first/],
      // In a function that suspends, each branch gives its value last.
      [`import { delay } from "std/time";
        async function pick(flag: boolean): i32 { await delay(1); const v = if (flag) { if (flag) { select 1; } select 3; } else { select 2; }; return v; }
        async function main(): i32 { const v = await pick(true); return v - 1; }`,
        /main\.zs:2:\d+: error\[Z1000\]: a `select` before the end of a value-producing if's branch is not executable in a generator or a suspending async function in the native compiler yet; make it the branch's last statement/],
    ];
    for (const [source, message] of cases) {
      writeFileSync(input, source);
      const emitted = native("self-host-emit", input);
      assert.equal(emitted.status, 1, `${source}: ${emitted.stdout}`);
      assert.match(emitted.stderr, message, source);
      assert.doesNotMatch(emitted.stderr, /internal compiler error/, source);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("gives a select to the nearest value construct and keeps a value block's rules", () => {
  const directory = mkdtempSync("/tmp/z-native-select-nearest-");
  try {
    const input = resolve(directory, "main.zs");
    // An arm of a `match` statement is not a value: its `select` answers
    // the loop around it, in both compilers.
    const searched = `import console from "std/console";
      enum Kind { one, two, three }
      function pick(in kinds: Array<Kind>): i32 {
        const found = for (const kind of kinds) {
          match (kind) {
            one => { continue; }
            two => { select 2; }
            three => { select 3; }
          }
        } else {
          select 0;
        };
        return found;
      }
      function main(): i32 {
        let kinds = Array<Kind>(); kinds.push(Kind.one); kinds.push(Kind.three); kinds.push(Kind.two);
        const found = pick(kinds);
        console.log(\`found \${found}\`);
        return 0;
      }`;
    writeFileSync(input, searched);
    execute(compileToC(searched, input), "found 3\n");
    const searchedEmit = native("self-host-emit", input);
    assert.equal(searchedEmit.status, 0, searchedEmit.stderr);
    execute(searchedEmit.stdout, "found 3\n");
    // An `unsafe` block that runs statements before its last `select` gives
    // the same value in both compilers.
    const unchecked = `import console from "std/console";
      function ends(in values: Array<i32>): i32 {
        const total = unsafe {
          const first = values.uncheckedAt(0);
          const last = values.uncheckedAt(values.length - 1);
          select first + last;
        };
        return total;
      }
      function guarded(in values: Array<i32>): i32 {
        return unsafe {
          if (values.length == 0) return -1;
          const first = values.uncheckedAt(0);
          select first * 2;
        };
      }
      function main(): i32 {
        let values = Array<i32>(); values.push(4); values.push(7); values.push(9);
        const none = Array<i32>();
        const total = ends(values);
        const doubled = guarded(values);
        const missing = guarded(none);
        console.log(\`unsafe \${total} \${doubled} \${missing}\`);
        return 0;
      }`;
    writeFileSync(input, unchecked);
    execute(compileToC(unchecked, input), "unsafe 13 8 -1\n");
    const uncheckedEmit = native("self-host-emit", input);
    assert.equal(uncheckedEmit.status, 0, uncheckedEmit.stderr);
    execute(uncheckedEmit.stdout, "unsafe 13 8 -1\n");
    const loop = (rest: string) => `let n = 0; const v = while (n < 3) { n = n + 1; if (n == 2) { select 5; } } else { ${rest} };`;
    const cases: [string, RegExp][] = [
      // `select` leaves its block, so nothing in the block runs after it.
      [`const v = if (flag) { select 1; const x = 2; } else { select 2; };`,
        /main\.zs:\d+:\d+: (error: )?nothing may follow `select` in its block: it leaves the block/],
      [loop("select 1; n = 2;"),
        /main\.zs:\d+:\d+: (error: )?nothing may follow `select` in its block: it leaves the block/],
      // A guard's `select` does not cover the path that falls past it.
      [`const v = if (flag) { if (flag) { select 1; } } else { select 2; };`,
        /main\.zs:\d+:\d+: (error: )?a value-producing block must `select` a value on every path/],
      [loop("if (n > 5) { select 1; }"),
        /main\.zs:\d+:\d+: (error: )?a value-producing block must `select` a value on every path/],
      // At any depth, and in a `match` statement's arm.
      [`const v = if (flag) { if (flag) { select 1; return 3; } select 4; } else { select 2; };`,
        /main\.zs:\d+:\d+: (error: )?nothing may follow `select` in its block: it leaves the block/],
      [loop("select 1;").replace("select 5;", "select 5; n = 9;"),
        /main\.zs:\d+:\d+: (error: )?nothing may follow `select` in its block: it leaves the block/],
      [loop("select 1;").replace("if (n == 2) { select 5; }", "match (kind) { one => { select 5; n = 9; } two => {} }"),
        /main\.zs:\d+:\d+: (error: )?nothing may follow `select` in its block: it leaves the block/],
      // Every `select` of a construct gives the construct's type.
      [`const v: String = if (flag) { if (flag) { select 1; } select "x"; } else { select "y"; };`,
        /main\.zs:\d+:\d+: (error: )?expected String, found i32/],
      // A value match's arm block is held to the same rules.
      [`const v = match (kind) { one => { select 1; const x = 2; } two => 2; };`,
        /main\.zs:\d+:\d+: (error: )?nothing may follow `select` in its block: it leaves the block/],
      [`const v = match (kind) { one => { if (flag) { select 1; } } two => 2; };`,
        /main\.zs:\d+:\d+: (error: )?a value-producing block must `select` a value on every path/],
      [`const v = match (kind) { one => { if (flag) { select "x"; } select 1; } two => 2; };`,
        /main\.zs:\d+:\d+: (error: )?expected i32, found String/],
      // So is an `unsafe` block.
      [`const v = unsafe { select 1; const x = 2; };`,
        /main\.zs:\d+:\d+: (error: )?nothing may follow `select` in its block: it leaves the block/],
      [`const v = unsafe { if (flag) { select 1; } };`,
        /main\.zs:\d+:\d+: (error: )?a value-producing block must `select` a value on every path/],
      [`const v: i32 = unsafe { };`,
        /main\.zs:\d+:\d+: (error: )?a value-producing block must `select` a value on every path/],
      [`const v = unsafe { const x = 2; x + 1; };`,
        /main\.zs:\d+:\d+: (error: )?a block gives its value with `select`; write `select` before this expression/],
    ];
    for (const [body, message] of cases) {
      writeFileSync(input, `enum Kind { one, two }
        function main(): i32 { const flag = true; const kind = Kind.one; ${body} return 0; }`);
      for (const command of ["self-host-resolve", "self-host-emit"] as const) {
        const result = native(command, input);
        assert.equal(result.status, 1, `${body}: ${result.stdout}`);
        assert.match(result.stderr, message, body);
        assert.doesNotMatch(result.stderr, /internal compiler error/, body);
      }
    }
    // Native runs an `unsafe` block with statements as the whole value of a
    // binding or a `return`, in a synchronous function, and names the rest.
    const positions: [string, RegExp][] = [
      [`function main(): i32 { let v = 0; v = unsafe { const x = 2; select x + 1; }; return v - 3; }`,
        /main\.zs:1:\d+: error\[Z1000\]: an unsafe block that runs statements before its `select` is not executable here in the native compiler yet; bind it with `const` or `let` first/],
      [`import { delay } from "std/time";
        async function pick(): i32 { await delay(1); const v = unsafe { const x = 2; select x + 1; }; return v; }
        async function main(): i32 { const v = await pick(); return v - 3; }`,
        /main\.zs:2:\d+: error\[Z1000\]: an unsafe block that runs statements before its `select` is not executable in an async function in the native compiler yet; move the statements into a synchronous function/],
    ];
    for (const [source, message] of positions) {
      writeFileSync(input, source);
      const emitted = native("self-host-emit", input);
      assert.equal(emitted.status, 1, `${source}: ${emitted.stdout}`);
      assert.match(emitted.stderr, message, source);
      assert.doesNotMatch(emitted.stderr, /internal compiler error/, source);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("keeps the rules for loops over generators in the native compiler", () => {
  const plain = (returns: string, body: string, loop: string) => `import { Generator } from "std/iteration";
    function sizes(): ${returns} { yield 1; ${body} }
    function main(): i32 { let t = 0; ${loop} return t; }`;
  const all = "for (const v of sizes()) { t = t + v; }";
  rejects(plain("Generator<i32, i32>", "return 2;", all),
    /for\.\.\.of cannot discard the terminal i32 value from Generator<i32, i32>/);
  rejects(plain("Generator<i32, i32>", "return 2;", "let s = sizes(); for (const v of inout s) { t = t + v; }"),
    /for\.\.\.of cannot discard the terminal i32 value from Generator<i32, i32>/);
  rejects(plain("Generator<i32> throws String", 'throw "late";', all),
    /for\.\.\.of cannot implicitly propagate String from a throwing generator/);
  const stream = (returns: string, body: string, head: string, loop: string) => `import { AsyncGenerator } from "std/iteration";
    async function sizes(): ${returns} { yield 1; ${body} }
    ${head} { let t = 0; ${loop} return t; }
    async function main(): i32 { return 0; }`;
  const read = "async function read(): i32";
  const each = "for await (const v of sizes()) { t = t + v; }";
  rejects(stream("AsyncGenerator<i32>", "", read, all), /AsyncGenerator<T> requires asynchronous iteration/);
  rejects(stream("AsyncGenerator<i32>", "", "function read(): i32", each), /for await requires an enclosing async function/);
  rejects(stream("AsyncGenerator<i32, i32>", "return 2;", read, each),
    /for await\.\.\.of cannot discard the terminal i32 value from AsyncGenerator<i32, i32>/);
  rejects(stream("AsyncGenerator<i32> throws String", 'throw "late";', read, each),
    /for await\.\.\.of cannot implicitly propagate String from a throwing async generator/);
  rejects(stream("AsyncGenerator<i32>", "", `${read} throws String`, `try ${each}`), /try for await requires a throwing async generator/);
  rejects(stream("AsyncGenerator<i32> throws String", 'throw "late";', read, `try ${each}`),
    /try for await requires an enclosing throwing function/);
  rejects(stream("AsyncGenerator<i32> throws String", 'throw "late";', `${read} throws i32`, `try ${each}`),
    /cannot propagate String from a function throwing i32/);
  rejects(stream("AsyncGenerator<i32>", "", read, "let s = sizes(); for await (const v of inout s) { t = t + v; }"),
    /for await advances its stream handle internally and does not accept inout/);
  rejects(stream("AsyncGenerator<i32>", "", read, "let s = Array<i32>(1); for await (const v of s) { t = t + v; }"),
    /for await requires AsyncGenerator<T>, found Array<i32>/);
});

test("keeps Iterator loop rules and names where native cannot run one", () => {
  const countdown = `import { Iterator } from "std/iteration";
    struct Countdown implements Iterator<i32> {
      current: i32;
      function next(inout this): Option<i32> {
        if (this.current == 0) { return Option.none; }
        this.current = this.current - 1;
        return Option.some(this.current + 1);
      }
    }`;
  const loop = (storage: string, iterable: string) => `${countdown}
    function main(): i32 { ${storage} let t = 0; for (const v of ${iterable}) { t = t + v; } return t; }`;
  // Stage 0's rules for stepping an iterator, in its words.
  rejects(loop("let c = Countdown({ current: 3 });", "c"),
    /stored iterator "c" requires explicit inout iteration/);
  rejects(loop("const c = Countdown({ current: 3 });", "inout c"),
    /iterator "c" requires mutable let storage/);
  rejects(loop("", "inout Countdown({ current: 3 })"),
    /inout iteration requires named iterator storage/);
  rejects(loop("let xs = Array<i32>(); xs.push(1);", "inout xs"),
    /for\.\.\.of inout requires an Iterator<T>, found/);
  // A collection is borrowed for the loop, so it has to be in storage.
  rejects(`function numbers(): Array<i32> { let values = Array<i32>(); values.push(6); return values; }
    function main(): i32 { let t = 0; for (const v of numbers()) { t = t + v; } return t; }`,
    /for\.\.\.of requires stored collection storage in the initial iteration tier/);
  // Stage 0 runs these three. Native steps a struct iterator in a statement
  // loop.
  const directory = mkdtempSync("/tmp/z-native-iterator-loop-");
  try {
    const input = resolve(directory, "main.zs");
    // A propagated call runs ahead of the loop into a local, so native reads
    // storage. Stage 0 has no place for it and reports the storage rule.
    const propagated = `enum Failure { broken }
      function numbers(): Array<i32> throws Failure { let values = Array<i32>(); values.push(6); return values; }
      function sum(): i32 throws Failure { let t = 0; for (const v of try numbers()) { t = t + v; } return t; }
      function main(): i32 { const total = attempt sum(); return match (total) { success(value) => value - 6; failure(_) => 1; }; }`;
    writeFileSync(input, propagated);
    assert.throws(() => check(propagated, input), /for\.\.\.of requires stored collection storage/);
    const propagatedEmit = native("self-host-emit", input);
    assert.equal(propagatedEmit.status, 0, propagatedEmit.stderr);
    execute(propagatedEmit.stdout, "");
    const implementor = (head: string, element: string, state: string, value: string) => `import { Iterator } from "std/iteration";
      ${head} implements Iterator<${element}> {
        ${state} left: i32;
        function next(inout this): Option<${element}> {
          if (this.left == 0) { return Option.none; }
          this.left = this.left - 1;
          return Option.some(${value});
        }
      }`;
    // A class is stepped through its handle, and a generic type as the
    // instance it is.
    const runs = [
      `${implementor("class Counter", "i32", "", "this.left")}
        function main(): i32 { const c = new Counter({ left: 3 }); let t = 0; for (const v of inout c) { t = t + v; } return t - 3; }`,
      `${implementor("struct Repeat<T>", "T", "value: T;", "this.value")}
        function main(): i32 { let t = 0; for (const v of Repeat<i32>({ value: 7, left: 3 })) { t = t + v; } return t - 21; }`,
    ];
    for (const source of runs) {
      writeFileSync(input, source);
      const emitted = native("self-host-emit", input);
      assert.equal(emitted.status, 0, `${source}: ${emitted.stderr}`);
      execute(emitted.stdout, "");
    }
    // A bound is met by what declares the trait at the same element type.
    const bounded = (declarations: string, argument: string) => `import { Generator, Iterator } from "std/iteration";
      struct Countdown implements Iterator<i32> {
        current: i32;
        function next(inout this): Option<i32> { return Option.none; }
      }
      struct Plain { current: i32; function next(inout this): Option<i32> { return Option.none; } }
      ${declarations}
      function sum<I: Iterator<i32>>(inout source: I): i32 { let t = 0; for (const v of inout source) { t = t + v; } return t; }
      function main(): i32 { let source = ${argument}; return sum(inout source); }`;
    const cases: [string, RegExp][] = [
      [bounded("", "Plain({ current: 1 })"), /Plain does not satisfy Iterator<i32> for I in "sum"/],
      [bounded("function names(): Generator<String> { yield \"a\"; }", "names()"),
        /Generator<String> does not satisfy Iterator<i32> for I in "sum"/],
      [bounded("function steps(): Generator<i32, i32> { yield 1; return 2; }", "steps()"),
        /Generator<i32, i32> does not satisfy Iterator<i32> for I in "sum"/],
      // The trait's requirement is checked where the type declares it.
      [bounded("struct Empty implements Iterator<i32> { current: i32; }", "Countdown({ current: 1 })"),
        /struct "Empty" does not implement Iterator<i32>\.next/],
      [bounded("struct Wrong implements Iterator<i32> { current: i32; function next(inout this): i32 { return 1; } }", "Countdown({ current: 1 })"),
        /method Wrong\.next does not match trait requirement Iterator\.next/],
      // The module's import shape and names are what they were.
      [`import { Iterator, Stream } from "std/iteration"; function main(): i32 { return 0; }`,
        /std\/iteration has no export "Stream"; it exports `Iterator`, `Generator`, and `AsyncGenerator`/],
      // A type parameter may stand for a type that owns storage.
      [`${countdown}
        function drain<I: Iterator<i32>>(make: () => I): i32 { let t = 0; for (const v of make()) { t = t + v; } return t; }
        function main(): i32 { return drain(() => Countdown({ current: 0 })); }`,
        /error\[Z1000\]: a for loop over a temporary Iterator<T> that owns storage is not executable in the native compiler yet/],
      [`${countdown}
        function main(): i32 { const found = for (const v of Countdown({ current: 5 })) { if (v == 2) { select v; } } else { select 0; }; return found - 2; }`,
        /error\[Z1000\]: a value-producing for loop over an Iterator<T> is not executable in the native compiler yet; use a statement loop/],
      // Where a loop cannot find the one iterator again at each pass.
      [`${countdown}
        function main(): i32 { let items = Array<Countdown>(Countdown({ current: 2 })); for (const v of inout items[0]) { return v; } return 0; }`,
        /error\[Z1000\]: a for loop over an iterator inside a collection element is not executable in the native compiler yet; step it with next\(\)/],
      [`import { Generator } from "std/iteration";
        function steps(): Generator<i32> { yield 1; }
        function main(): i32 { let items = Array<Generator<i32>>(); items.push(steps()); for (const v of items[0]) { return v; } return 0; }`,
        /error\[Z1000\]: a for loop over an iterator inside a collection element is not executable in the native compiler yet; step it with next\(\)/],
      [`import { Generator } from "std/iteration";
        function steps(): Generator<i32> { yield 1; }
        class Holder { made: Generator<i32>; }
        function hold(): Holder { return new Holder({ made: steps() }); }
        function main(): i32 { for (const v of hold().made) { return v; } return 0; }`,
        /error\[Z1000\]: a for loop over a field of a temporary iterator owner is not executable in the native compiler yet; bind the owner first/],
      // Stage 0 has this rule too, in these words.
      [`import { delay } from "std/time";
        ${countdown}
        async function sum(): i32 { await delay(1); let t = 0; for (const v of Countdown({ current: 3 })) { t = t + v; } return t; }
        async function main(): i32 { const t = await sum(); return t - 6; }`,
        /error\[Z0700\]: persistent async for\.\.\.of currently requires Array, fixed array, Slice, Map, or Set storage/],
    ];
    for (const [source, message] of cases) {
      writeFileSync(input, source);
      const emitted = native("self-host-emit", input);
      assert.equal(emitted.status, 1, `${source}: ${emitted.stdout}`);
      assert.match(emitted.stderr, message, source);
      assert.doesNotMatch(emitted.stderr, /internal compiler error/, source);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("moves a generator instead of copying it in both compilers", () => {
  const program = (body: string, main = "function") => `import { AsyncGenerator, Generator } from "std/iteration";
    struct Source { items: Generator<i32>; }
    function numbers(): Generator<i32> { yield 1; }
    async function ticks(): AsyncGenerator<i32> { yield 1; }
    function drain(source: Generator<i32>): void { for (const value of source) {} }
    async function drainAsync(source: AsyncGenerator<i32>): void { for await (const value of source) {} }
    ${main} main(): i32 { ${body} return 0; }`;
  for (const body of [
    "const items = numbers(); drain(items); drain(items);",
    "const items = numbers(); const same = items; drain(same); drain(items);",
    "const items = numbers(); const source = Source({ items }); drain(items);",
  ]) {
    rejects(program(body), /use of moved value "items"/);
  }
  rejects(program("const items = ticks(); await drainAsync(items); await drainAsync(items);", "async function"),
    /use of moved value "items"/);
  rejects(program("numbers();"), /an ownership-bearing value must be bound or transferred/);
  // Stage 0 has no `move` of a value a closure captured.
  rejects(program("const items = numbers(); const run: () => void = move (): void => drain(move items); run(); run();"),
    /./, /error\[Z0203\]: cannot move captured value "items" out of a closure that can run again/);
}, 240_000);

test("lends an array to a Slice parameter without giving it away", () => {
  const helpers = `function sum(values: Slice<i32>): i32 {
      let index: usize = 0; let total = 0;
      while (index < values.length) { total = total + values[index]; index = index + 1; }
      return total;
    }
    function fill(inout values: Slice<i32>, value: i32): void {
      let index: usize = 0;
      while (index < values.length) { values[index] = value; index = index + 1; }
    }`;
  const directory = mkdtempSync("/tmp/z-native-slice-lend-");
  try {
    const input = resolve(directory, "main.zs");
    // The caller still owns the array after either call: it is released at
    // the end of main. An earlier native compiler counted it as moved and
    // never released it.
    const source = `${helpers}
      function main(): i32 {
        let grown = Array<i32>(); grown.push(1); grown.push(2);
        fill(inout grown, 4);
        const total = sum(grown);
        grown.push(total);
        return sum(grown) - 16;
      }`;
    writeFileSync(input, source);
    check(source, input);
    const emitted = native("self-host-emit", input);
    assert.equal(emitted.status, 0, emitted.stderr);
    assert.match(emitted.stdout, /Z___z_Array_i32_deinit\(&grown_\)/);
    execute(emitted.stdout, "");
    // An async callee outlives the statement that lends: the caller's
    // frame holds the Slice until the callee is joined.
    const lent = `import { delay } from "std/time";
      async function later(inout values: Slice<i32>, value: i32): void { await delay(1); values[0] = value; }
      async function main(): i32 {
        let readings = [1, 2, 3];
        async scope {
          const pending = task later(inout readings, 7);
          await pending;
        }
        return readings[0] - 7;
      }`;
    writeFileSync(input, lent);
    check(lent, input);
    const lentEmit = native("self-host-emit", input);
    assert.equal(lentEmit.status, 0, lentEmit.stderr);
    execute(lentEmit.stdout, "");
    // A caller that takes no frame of its own has no place for it yet.
    const relayed = `import { delay } from "std/time";
      async function later(inout values: Slice<i32>, value: i32): i32 { await delay(1); values[0] = value; return value; }
      async function relay(): i32 { let readings = [1, 2, 3]; return await later(inout readings, 7); }
      async function main(): i32 { const value = await relay(); return value - 7; }`;
    writeFileSync(input, relayed);
    check(relayed, input);
    const rejected = native("self-host-emit", input);
    assert.equal(rejected.status, 1, rejected.stdout);
    assert.match(rejected.stderr, /main\.zs:3:\d+: error\[Z0700\]: an array lent as an `inout` Slice to an async call is not executable in the native compiler yet/);
    assert.doesNotMatch(rejected.stderr, /internal compiler error/);
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("names an object pattern native cannot run in an async function", () => {
  // Stage 0 runs this. Native holds the payload in a local of the arm, and
  // a frame has no such local for the pattern's names yet.
  const directory = mkdtempSync("/tmp/z-native-object-pattern-");
  try {
    const input = resolve(directory, "main.zs");
    const source = `import { delay } from "std/time";
      struct Point { x: i32; y: i32; }
      async function pick(point: Option<Point>): i32 {
        await delay(1);
        return match (point) { some({ x, y }) => x + y; none => 0; };
      }
      async function main(): i32 { const total = await pick(Option.some(Point({ x: 2, y: 3 }))); return total - 5; }`;
    writeFileSync(input, source);
    check(source, input);
    const emitted = native("self-host-emit", input);
    assert.equal(emitted.status, 1, emitted.stdout);
    assert.match(emitted.stderr, /main\.zs:5:\d+: error\[Z1000\]: an object pattern in a match arm is not executable in an async function in the native compiler yet; bind the payload and read its fields/);
    assert.doesNotMatch(emitted.stderr, /internal compiler error/);
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("requires select for the value of a block", () => {
  // Braces hold statements, and a statement gives a block its value only
  // through `select`. Stage 0 also takes a bare last expression; the native
  // compiler does not. The concise forms need none: a ternary, and a match
  // arm without braces.
  const message = /main\.zs:\d+:\d+: (error: )?a block gives its value with `select`; write `select` before this expression/;
  const directory = mkdtempSync("/tmp/z-native-block-value-");
  try {
    const input = resolve(directory, "main.zs");
    for (const body of [
      `const flag = true; const v = if (flag) { 1; } else { 2; }; return v - 1;`,
      `const k = K.a; const v = match (k) { a => { const base = 1; base + 0; } b => 2; }; return v - 1;`,
      `let n = 0; const v = while (n < 1) { n = n + 1; } else { 7; }; return v - 7;`,
    ]) {
      const source = `enum K { a, b }\nfunction main(): i32 { ${body} }`;
      writeFileSync(input, source);
      check(source, input);
      const emitted = native("self-host-emit", input);
      assert.equal(emitted.status, 1, `${body}: ${emitted.stdout}`);
      assert.match(emitted.stderr, message, body);
    }
    // A match statement's arms are statements: a last call there is a call.
    const statement = `enum K { a, b }
      function bump(value: i32): i32 { return value + 1; }
      function main(): i32 {
        const k = K.a; let n = 0;
        match (k) { a => { n = n + 1; bump(n); } b => {} }
        const v = match (k) { a => 1; b => k == K.b ? 2 : 3; };
        return n + v - 2;
      }`;
    writeFileSync(input, statement);
    check(statement, input);
    const accepted = native("self-host-emit", input);
    assert.equal(accepted.status, 0, accepted.stderr);
    execute(accepted.stdout, "");
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("reports an explicit Map copy native cannot lower as Z1000", () => {
  const directory = mkdtempSync("/tmp/z-native-map-copy-");
  try {
    const input = resolve(directory, "main.zs");
    const source = `import { Map } from "std/collections";
      function main(): i32 {
        let table = Map<u32, u32>();
        table.set(1, 2);
        const copied = copy table;
        return copied.length == 1 ? 0 : 1;
      }`;
    writeFileSync(input, source);
    check(source, input);
    const emitted = native("self-host-emit", input);
    assert.equal(emitted.status, 1, emitted.stdout);
    assert.match(emitted.stderr, /error\[Z1000\]: explicit copy of "Map<u32, u32>" is not executable in the native compiler yet/);
    assert.doesNotMatch(emitted.stderr, /internal compiler error/);
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("checks a channel's message type where an endpoint crosses threads", () => {
  rejects(`
    import { Channel } from "std/channel";
    import { thread } from "std/thread";
    class Node { weight: u32; }
    async function main(): i32 {
      const { sender, receiver } = Channel<Node>.bounded(4);
      const syncSender = sender.sync();
      const worker = thread.spawn(move (): i32 => {
        const outcome = attempt syncSender.send(new Node({ weight: 3 }));
        return 0;
      });
      const syncReceiver = receiver.sync();
      const next = syncReceiver.receive();
      const joined = await worker;
      return 0;
    }
  `, /capture "syncSender" of type SyncSender<Node> cannot cross a native thread boundary/);
  rejects(`
    import { Channel, SyncSender } from "std/channel";
    import { thread } from "std/thread";
    class Node { weight: u32; }
    struct Holder { sender: SyncSender<Node>; }
    async function main(): i32 {
      const { sender, receiver } = Channel<Node>.bounded(4);
      const holder = Holder({ sender: sender.sync() });
      const worker = thread.spawn(move (): i32 => { const held = move holder; return 0; });
      const joined = await worker;
      return 0;
    }
  `, /capture "holder" of type Holder cannot cross a native thread boundary/);
}, 240_000);

test("holds scheduled TaskScope operations to their capture rules in both compilers", () => {
  // Accepted work may run after its submitter returns, on the scope's
  // executor: it owns its captures, and they must be shareable.
  const program = (setup: string, operation: string) => `
    import { TaskScope } from "std/async";
    import { thread } from "std/thread";
    function submit(jobs: TaskScope, value: i32): boolean {
      ${setup}
      const control = jobs.schedule(thread.main, ${operation});
      return control.accepted;
    }
    async function work(value: i32): void { }
    async function main(): i32 {
      const jobs = new TaskScope();
      const accepted = submit(jobs, 1);
      await jobs.close();
      return accepted ? 0 : 1;
    }
  `;
  rejects(program("", "(): void => { const seen = value; }"),
    /a borrowed capturing closure cannot become a function value/);
  rejects(program("", "async (): void => await work(value)"),
    /TaskScope\.schedule requires `move` for a capturing closure/);
  for (const operation of ["move (): void => { const seen = names.length; }", "async move (): void => await work(i32(names.length))"]) {
    rejects(program("let names = Array<String>(); names.push(\"one\");", operation),
      /capture "names" of type .* cannot cross to the scope executor/);
  }
}, 240_000);

test("rejects a named async scope that repeats a binding in view in both compilers", () => {
  // The handle is a binding of the function's: a frame stores one per name.
  const program = (outer: string) => `
    import { TaskScope } from "std/async";
    function touch(jobs: TaskScope): void { }
    async function main(): i32 {
      ${outer}
        async scope updates { touch(updates); }
      ${outer.startsWith("async") ? "}" : ""}
      return 0;
    }
  `;
  rejects(program("async scope updates {"), /duplicate local "updates"/);
  rejects(program("const updates = 1;"), /duplicate local "updates"/);
}, 240_000);

test("moves aggregates holding endpoints into block-bodied thread workers", () => {
  const directory = mkdtempSync("/tmp/z-native-thread-block-");
  try {
    const input = resolve(directory, "main.zs");
    for (const declaration of [
      "const held = Holder({ sender: sender.sync() });",
      "let held = Array<SyncSender<u32>>(); held.push(sender.sync());",
      "const held: Option<SyncSender<u32>> = Option.some(sender.sync());",
    ]) {
      const source = `import { Channel, SyncSender } from "std/channel";
        import { thread } from "std/thread";
        struct Holder { sender: SyncSender<u32>; }
        async function main(): i32 {
          const { sender, receiver } = Channel<u32>.bounded(4);
          ${declaration}
          const worker = thread.spawn(move (): i32 => {
            const moved = move held;
            return 0;
          });
          const joined = await worker;
          return 0;
        }`;
      writeFileSync(input, source);
      check(source, input);
      // The worker context owns the moved aggregate and releases it there.
      const emitted = native("self-host-emit", input);
      assert.equal(emitted.status, 0, emitted.stderr || String(emitted.error));
      execute(emitted.stdout, "", ["-pthread"]);
    }
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 240_000);

test("names imported and generic call targets by their source names", () => {
  const library = `
    export function take(in value: u32): u32 { return value; }
    export function show<T>(in value: T): void {}
    export function pairUp(out first: u32, out second: u32): void { first = 1; second = 2; }
  `;
  const cases: [string, string, RegExp][] = [
    ["take", "const value = take(7);", /borrowed argument to "take" must be stored or a struct literal/],
    ["show", "const x: u32 = 4; show(x + 1);", /borrowed argument to "show" must be stored or a struct literal/],
    ["take", "const value = take(7, 8);", /(?:"take"|: take) expects 1 argument\(s\), received 2/],
    ["pairUp", "let a: u32 = 0; let b: u32 = 0; pairUp(a, out b);",
      /"pairUp" requires out <mutable binding> for parameter 1/],
  ];
  for (const [name, body, message] of cases) {
    rejects(`import { ${name} } from "./lib.zs";
      function main(): i32 { ${body} return 0; }`, message, message, ["self-host-resolve"], { "lib.zs": library });
  }
}, 240_000);
