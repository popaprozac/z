---
title: Project status
description: What works in Z today, what doesn't yet, and what comes next.
---

Z is pre-alpha. You can write real programs with it, but there are no releases
yet, and source code may need changes as the language settles. Don't use it in
production.

The compiler is written in Z and builds itself. It emits C, C++, or Objective-C
and lets Clang turn that into a program.

## What works

| Area | What you can use |
| --- | --- |
| Language | Structs, classes, enums, exhaustive `match`, generics, traits, trait values, overloads, closures, generators, and plain-data constants |
| Memory | Ownership checked at compile time, `in`/`inout`/`out`/`move`, views, deterministic `deinit`, shared classes, and `Weak<T>` |
| Errors | Typed `throws`, `try`, `attempt`, and `Result<T, E>` |
| Async and threads | Tasks, scopes, cancellation, timers, channels, `Mutex`, `Once`, threads, and `@thread(main)` isolation |
| Standard library | Text, collections, JSON, files, processes, environment variables, byte streams, hashing, vectors, time, and tests |
| C | Functions, structs, enums, macros, callbacks, and byte buffers straight from a header; ownership and errors from a `.zd` |
| Objective-C | Objects, blocks, protocols, native subclasses, and `NSError` methods as throwing functions |
| Windows | COM objects, asked for by interface, and event handlers from their C headers, `HSTRING`, `BSTR`, and UTF-16 text and paths |
| Linux | GTK's objects, widget types, and signals from its C headers and a `.zd` |
| C++ and Swift | Selected C++ values, methods, and move-only resources; Swift through the headers it generates |
| Tools | `check`, `run`, `build`, `test`, `emit`, and `metadata`, and a language server for VS Code and Cursor |

## Platforms

Every change is built and tested on macOS, on Linux (x64 and arm64), and on
Windows (x64 and arm64, with llvm-mingw). macOS has had the most use by far. The
other two run a smaller set of tests, and Microsoft's own compiler is untested.

A program is built on the platform it runs on. Z can't build for another one
yet.

## What doesn't work yet

- **Releases.** You build `z` from its repository. There is no installer, no
  package registry, and no promise that old source keeps compiling.
- **Building `z` without TypeScript.** The build starts from the first compiler,
  which is written in TypeScript and runs on Bun. The finished `z` needs neither.
- **Swift projects.** The native `z` refuses a project with a `swift` target. Use
  the first compiler for those: `bun run z run path/to/project`, from the
  repository.
- **Some `.zd` lines.** The native `z` refuses typed arguments of a C variadic
  function, such as `curl_easy_setopt`, and `async completion`, which turns a
  completion handler into a task.
- **Some combinations of features.** Each works on its own, but a few don't work
  together yet, mostly in async functions. The compiler reports those with
  `Z0700` or `Z1000`.
- **Cycles.** Two objects that hold each other are never freed. Break the cycle
  with `Weak<T>`.
- **Large C++ libraries.** Templates, exceptions, and most of the C++ standard
  library aren't available from Z.

## What comes next

1. A macOS release that installs without Bun or TypeScript.
2. The gaps in the native compiler and the standard library.
3. iOS, then releases for Linux and Windows.

There are no dates for these.

## More detail

The [bootstrap status](https://github.com/popaprozac/z/blob/main/docs/bootstrap-status.md)
lists the limits of each feature, and the
[language reference](https://github.com/popaprozac/z/blob/main/docs/language-reference.md)
has the exact rules.
