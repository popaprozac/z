# Z

[![CI](https://github.com/popaprozac/z/actions/workflows/ci.yml/badge.svg)](https://github.com/popaprozac/z/actions/workflows/ci.yml)

Z is an experimental native systems language with TypeScript-inspired syntax,
deterministic cleanup, typed errors, memory-safe ownership, and direct interop
with C-family platform APIs.

> Z is pre-alpha. Its compiler is written in Z and builds itself, but there are
> no releases yet, and source compatibility is not guaranteed.

```z
import stdio from "stdio.h";

function add(a: i32, b: i32): i32 {
  return a + b;
}

function main(): i32 {
  const answer = add(20, 22);
  stdio.printf("Z says %d\n", answer);
  return 0;
}
```

```sh
bun run bootstrap                             # builds z, in a few minutes
export PATH="$PWD/.z-cache/bootstrap:$PATH"
z run examples/language/basics/first.zs
```

The compiler emits C, C++, or Objective-C, which you can read with `z emit`, and
Clang turns that into a native binary:

```text
Z source -> parser and checker -> ownership/async lowering
         -> C-family source -> Clang -> native binary
```

`bun run bootstrap` starts from Stage 0, the first compiler, which is written in
TypeScript and runs on Bun. Stage 0 compiles the Z compiler, which then compiles
itself, and the build stops unless both results are the same C. New language
behavior lands only in the native compiler. The finished `z` needs neither Bun
nor TypeScript. Projects with a Swift target are the exception: only Stage 0
builds them, with `bun run z`.

Z source modules use `.zs` (Z source), while foreign declaration contracts use
`.zd` (Z declaration). The compiler intentionally does not claim `.z`, which is
already conventionally used for compressed archives on Unix systems.

## Why Z

Z is exploring a specific combination:

- TypeScript-shaped source syntax without JavaScript semantics;
- value-oriented structs and ARC-managed classes;
- inferred lexical borrows with explicit `in`, `inout`, `out`, and `move`
  capabilities;
- deterministic `deinit`, owned closures, and weak references;
- `return` for success, `throw` for typed failure, and `Result<T, E>` through
  `attempt`;
- exhaustive expression-oriented pattern matching;
- structured async tasks with hot `task`, lexical joins, cancellation,
  scheduler-aware delay and cooperative yield, plus explicit native threads;
- header-first C, Objective-C, and COM imports, with C++ and Swift for selected
  shapes.

The wager is not that familiar syntax makes systems semantics disappear. It is
that explicit ownership and native boundaries can be made readable without
requiring lifetime syntax throughout ordinary application code.

## Influences and acknowledgements

Z is deliberately a synthesis, not a claim to have invented ownership,
TypeScript-shaped native code, ARC, structured concurrency, or header-first
interop. Its most important influences include TypeScript and JavaScript for
surface familiarity; BorrowScript and Rust for readable ownership and borrowing;
Hylo for mutable value semantics, access capabilities, and projections; Swift
and Objective-C for the value/reference split, ARC, `Weak<T>`, `deinit`, typed
errors, and executor isolation; Nim for C-family interop and ARC/ORC experience;
and Zig for explicit-cost systems design, inline tests, and compile-time
experimentation.

[BorrowScript](https://github.com/alshdavid-public/BorrowScript) deserves
particular credit as clear prior art for combining TypeScript-inspired syntax
with a borrow checker. Its public design includes readable ownership operators
such as `move` and `copy`. Z has a different type system, capability vocabulary,
memory model, interop architecture, and concurrency model, but the shared thesis
and overlapping surface should be acknowledged directly.

Z also draws on the broader ML-family lineage of algebraic data types and
pattern matching, C++ RAII, structured-concurrency work across several
ecosystems, Clang/Swift API metadata, and Zen-C's exploration of direct header
imports and raw native escape hatches. Ante's work on blending borrowing with
reference counting and shape-stable mutation informs bounded Z experiments.
Known local ARC aliases, explicit direct class fields in local value structs,
and direct fixed-layout field projections are now implemented without new
syntax or runtime checks; broader stable-reference semantics remain research
rather than a general Z guarantee.

See [Influences and lineage](docs/influences.md) for a feature-by-feature account,
deliberate divergences, links to upstream work, and the distinction between
design influence and source-code provenance.

## Current shape

| Area | What works |
| --- | --- |
| Values | Structs, classes, enums, generics, fixed arrays, `Array<T>`, slices, owned strings, and constants of plain data |
| Traits | Bounds that compile to direct calls, and trait values that keep different types together |
| Functions | Closures, `overload`, generators, async generators, `inline`, and `cold` |
| Ownership | `in`, `inout`, `out`, `move`, and `copy`, views, deterministic cleanup, shared classes, `Weak<T>`, `readonly`, and arenas |
| Errors | Typed `throws`, `try`, `attempt`, and `Result<T, E>` |
| Control flow | Checked arithmetic, value-producing `if`, `match`, and loops, and custom iterators |
| Async and threads | Tasks, scopes, cancellation, timers, bounded channels, `Mutex<T>`, `Once<T>`, `thread.spawn`, and `@thread(main)` / `@thread(any)` isolation |
| Standard library | `std/console`, `text`, `json`, `collections`, `iteration`, `memory`, `hash`, `math`, `time`, `fs`, `process`, `io`, `async`, `channel`, `sync`, `thread`, `test`, `embed`, `build`, `target`, and `objc` |
| Tests | `test "name" {}` beside the code, run by `z test` and left out of production builds |
| Modules | Exports, re-exports, package-wide `internal`, local packages, and checked metadata for tools |
| C | Functions, structs, unions, enums, macros, callbacks, reference-counted handles, and byte buffers, with a `.zd` for what a header can't say |
| Objective-C | ARC objects, blocks, protocols, native subclasses, target/action, and `NSError` methods that throw |
| Windows | COM objects, results, errors, and event handlers from C headers; `HSTRING` and `BSTR` text; UTF-16 paths |
| C++ | Selected functions, overloads, records, constructors, methods, and copyable or move-only values |
| Swift | Generated Objective-C and C++ interfaces, `@MainActor`, and completion callbacks as tasks (Stage 0 only) |
| Escape hatches | `unsafe { ... }`, and `@raw(c)` / `@raw(cpp)` / `@raw(objc)` functions |
| Editor | `z lsp` for VS Code and Cursor: diagnostics, hover, completion, definitions, and highlighting |

Every change is tested on macOS, on Linux (x64 and arm64), and on Windows (x64
and arm64, with llvm-mingw). The last two run a smaller set of tests, and macOS
has had the most use.

This table is a summary. The exact limits of each feature are in
[the bootstrap status](docs/bootstrap-status.md).

## Interop as ordinary source

Native declarations come from their real headers rather than handwritten Z
FFI declarations:

```z
import sqlite from "sqlite3.h";
import { sqlite3_libversion_number as sqliteVersion } from "sqlite3.h";
import AppKit from "AppKit/AppKit.h";

const rowStatus: i32 = sqlite.SQLITE_ROW;
```

A call lowers to the native call. Z adds ownership, pointer, callback, and
threading facts only where the header can't express them. Copies, ARC traffic,
closure environments, and dynamic dispatch still cost what they cost in C or
Objective-C.

This example listens to AppKit notifications with closures that hold Z objects
weakly, and removes its observers when it is done:

```sh
z run examples/interop/objc/appkit-events.zs
```

See [the interop model](docs/interop-model.md) for the cost model and
[the Foreign Interface IR](docs/foreign-interface-ir.md) for how native facts
are normalized.

The other direction works too. An `@abi(c)` function gets an exact C symbol and a
generated header, and `@abi(c)` structs and enums cross by value. C programs link
against the static or shared library:

```sh
z build examples/interop/c/z-export
z build examples/interop/c/z-shared-export
```

Each build puts its header beside the library. See
[the static example](examples/interop/c/z-export),
[the shared example](examples/interop/c/z-shared-export), and
[the C export design](docs/c-exports.md) for what can cross the boundary.

A library that keeps state can name one object in `z.json` that its generated
init and shutdown functions create and destroy. See
[`z-runtime-export`](examples/interop/c/z-runtime-export).

Z Notes is a small Mac app that puts these together:

```sh
z run examples/applications/z-notes
z run examples/applications/z-notes/smoke.zs
z run examples/applications/z-notes/persistence-smoke.zs
```

It uses AppKit for its window and `sqlite3.h` for storage, both imported
directly, with a `.zd` that says how SQLite's databases and statements are freed.
Notes are saved in `.z-cache/z-notes.sqlite3`. The two smoke programs run without
opening a window. Its deployment target is macOS 14, because it uses
`NSApplication.activate()`; a lower target gets an error at that line.

## Try the compiler

Building from source needs Bun 1.3.14 or newer, and Clang. On macOS, the Xcode Command Line
Tools have Clang and Apple's frameworks. On Windows, use llvm-mingw.

```sh
bun run bootstrap
export PATH="$PWD/.z-cache/bootstrap:$PATH"

z check examples/language/basics/first.zs
z run examples/language/basics/first.zs
z emit examples/language/basics/first.zs
z run examples/applications/source-stager/main.zs -- examples/language/basics/first.zs

z check path/to/project
z build path/to/project
z run path/to/project
z test path/to/module.test.zs
z metadata path/to/project
```

`z metadata` emits versioned JSON containing checked public symbols and
resolved calls to public Z APIs. Literal arguments remain literal evidence;
other arguments expose only their checked type. Frameworks and generators can
consume that artifact without scanning Z source or adding framework concepts
to the language.

`bun run test` runs the repository's own tests, which are split into tiers that
run on their own. See [`docs/testing.md`](docs/testing.md) for the commands. The
`.test.zs` suffix above is only a convention: a test may live beside the code it
covers.

Install the development editor extension for VS Code and Cursor:

```sh
./scripts/install-editor-extension.sh
```

Then reload the editor window and open a `.zs` source or `.zd` declaration file.
The extension starts `z lsp`, from the `z` on `PATH` or the one
`bun run bootstrap` built, and provides schema-backed completion and validation
in project `z.json` files.

Continue with [Getting started](docs/getting-started.md), then use the
[examples guide](docs/examples.md) to explore the implemented language in small
runnable slices.

## Documentation

Each document has one job:

| Document | Purpose |
| --- | --- |
| [Getting started](docs/getting-started.md) | Toolchain, CLI, first program, editor setup |
| [Examples](docs/examples.md) | Curated runnable programs by language area |
| [Language reference](docs/language-reference.md) | Accepted source semantics |
| [Design charter](DESIGN.md) | Rationale, tradeoffs, intended direction, open questions |
| [Influences and lineage](docs/influences.md) | Feature ancestry, explicit acknowledgements, and deliberate divergences |
| [Bootstrap status](docs/bootstrap-status.md) | The limits of each feature, and what only the native compiler has |
| [Async model](docs/async-model.md) | Structured concurrency semantics and lowering phases |
| [Interop model](docs/interop-model.md) | Native boundary contracts and cost model |
| [C export design](docs/c-exports.md) | Implemented scalar functions, C-layout value structs, generated headers, and the native-consumer growth path |
| [Z declaration files](docs/z-declarations.md) | `.zd` grammar, capability dictionary, and C/C++/Objective-C mapping |
| [Foreign Interface IR](docs/foreign-interface-ir.md) | Backend-neutral foreign declaration model |
| [Diagnostics](docs/diagnostics.md) | Diagnostic structure and authoring conventions |
| [Performance](docs/performance.md) | Repeatable release benchmarks and methodology |

Read the language reference for accepted semantics, then consult bootstrap
status for the exact executable boundary. The design charter may describe
accepted direction that has not landed yet, while dated checkpoints and
performance reports preserve historical evidence rather than silently
rewriting it as the compiler changes.

Temporary compiler limitations belong in bootstrap status, not the language
contract. New language decisions should update the reference and design charter;
new implementation slices should update status and a runnable example.

## Repository layout

```text
compiler/src/      Stage 0, the TypeScript compiler that starts the build (frozen)
compiler/frontend/ the Z compiler: parser, checker, lowering, and emitter
compiler/driver/   the z command and its language server
editors/vscode/    VS Code/Cursor extension
examples/          categorized language, async, and interop probes
benchmarks/        repeatable release-mode performance probes
tests/fixtures/    deterministic native integration fixtures
docs/              focused reference, model, and status documents
```

Before a change lands, run `bun run test`, and look at the generated code with
`z emit <file.zs | project>`: it should stay readable.

Browse the categorized runnable index in [`examples/README.md`](examples/README.md).

## License

Copyright 2026 Zach Botterman. Z is licensed under the
[Apache License 2.0 with LLVM Exceptions](LICENSE). The exception lets you ship
programs built with Z without carrying Z's license or notices, although they
contain Z's runtime code.
