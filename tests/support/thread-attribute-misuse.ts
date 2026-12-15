// `@thread` misuses that both compilers reject with the same message.
export const threadAttributeMisuse: readonly (readonly [string, RegExp])[] = [
  ["@thraed(main)\nfunction f(): void {}\n", /unknown attribute `@thraed`; the compiler attributes are `@thread`/],
  ["@thread(main) @thread(any)\nfunction f(): void {}\n", /a declaration can have only one `@thread` attribute/],
  ["@thread(sideways)\nfunction f(): void {}\n", /`@thread` takes `main` or `any`/],
  [
    'import { thread } from "std/thread";\n@thread(main)\nfunction f(): void on thread.main {}\n',
    /write the thread once: keep `@thread\(\.\.\.\)` and remove the `on thread\.\.\.` suffix/,
  ],
  [
    'import { thread } from "std/thread";\ntype R = @thread(main) () => void on thread.any;\n',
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
];
