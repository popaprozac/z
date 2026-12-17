// Attribute misuses that both compilers reject with the same message.
export const attributeMisuse: readonly (readonly [string, RegExp])[] = [
  ["@thraed(main)\nfunction f(): void {}\n", /unknown attribute `@thraed`; the compiler attributes are `@thread`, /],
  ["@thread(main) @thread(any)\nfunction f(): void {}\n", /a declaration can have only one `@thread` attribute/],
  ["@thread(sideways)\nfunction f(): void {}\n", /`@thread` takes `main` or `any`/],
  [
    'import { thread } from "std/thread";\n@thread(main)\n@thread(main)\nfunction f(): void {}\n',
    /write the thread once: keep `@thread\(\.\.\.\)` and remove the `on thread\.\.\.` suffix/,
  ],
  [
    'import { thread } from "std/thread";\ntype R = @thread(main) @thread(any) () => void;\n',
    /write the thread once/,
  ],
  ["type R = @thread(main) i32;\n", /`@thread` in a type applies to a function type/],
  ["@thread(main)\ntype R = () => void;\n", /`@thread` cannot modify a type alias; put it on the function type/],
  ["@thread(main)\nenum E { a }\n", /`@thread` cannot modify an enum/],
  ['@thread(main)\nimport { thread } from "std/thread";\n', /`@thread` cannot modify an import/],
  [
    'import { thread } from "std/thread";\n@thread(main);\nfunction f(): void {}\n',
    /a file attribute such as `@thread\(main\);` goes once, at the top of the file/,
  ],
  ["@thread(any);\nfunction f(): void {}\n", /a file can only be marked `@thread\(main\);`/],
  ['@thread(any)\ntest "anywhere" {}\n', /a test can only run on the main thread: `@thread\(main\)`/],
  [
    "class C {\n  value: i32;\n  @thread(main)\n  constructor(value: i32) { this.value = value; }\n}\n",
    /`@thread` cannot modify a constructor/,
  ],
  [
    "class C {\n  value: i32;\n  @thread(main)\n  deinit {}\n}\n",
    /a deinit runs anywhere only as `@thread\(any\) deinit`/,
  ],
  ["@abi(c)\nc struct P { x: i32; }\n", /write the ABI once: keep `@abi\(c\)` and remove the `c` modifier/],
  ["@abi(c)\nclass C { x: i32; }\n", /`@abi\(c\)` applies to a function, struct, or enum declaration/],
  ["@abi(cpp)\nexport function f(): i32 { return 0; }\n", /`@abi` takes `c`/],
  ["type F = @abi(c) () => void;\n", /`@abi` cannot modify a type/],
  ["@raw(rust)\nfunction f(): i32 { return 0; }\n", /`@raw` takes `c`, `cpp`, or `objc`/],
  ["@raw(c)\nstruct S { x: i32; }\n", /`@raw` applies to a function declaration/],
  ["@raw(c)\n@raw(c)\nfunction f(): i32 { return 0; }\n", /write the language once: keep `@raw\(\.\.\.\)` and remove `= raw \.\.\.`/],
  ["@raw(c) @raw(cpp)\nfunction f(): i32 { return 0; }\n", /a declaration can have only one `@raw` attribute/],
  ["@raw(c);\nfunction f(): void {}\n", /`@raw` cannot modify a file; a file can only be marked `@thread\(main\);`/],
  [
    "class C {\n  x: i32;\n  @raw(c)\n  function f(): i32 { return 0; }\n}\n",
    /`@raw` cannot modify a class, struct, or trait member/,
  ],
  // An attribute sits directly on its declaration.
  ["@thread(main)\n\nfunction f(): void {}\n", /directly above its declaration; to mark the whole file, write `@thread\(main\);`/],
  [
    "function g(): void {}\n@thread(main)\n// note\nfunction f(): void {}\n",
    /directly above its declaration, with no blank line or comment between them/,
  ],
  [
    "@thread(main)\nclass C {\n  x: i32;\n  @thread(main)\n\n  function f(): i32 { return this.x; }\n}\n",
    /directly above its declaration, with no blank line or comment between them/,
  ],
];
