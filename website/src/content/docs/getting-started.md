---
title: Getting started
description: Build the Z compiler and run your first native Z program.
---

Z is built from its source repository. There is no versioned release or package
manager yet.

## Requirements

- [Bun](https://bun.sh/) 1.3.14 or newer, which builds the compiler and runs its
  tests
- Clang on `PATH`. On macOS, the Xcode Command Line Tools have it, with Apple's
  frameworks. On Windows, use
  [llvm-mingw](https://github.com/mstorsjo/llvm-mingw), as the project's own
  tests do.

## Build `z`

```sh
git clone https://github.com/popaprozac/z.git
cd z
bun run bootstrap
```

This takes a few minutes. The first compiler, written in TypeScript, compiles
the Z compiler, which then compiles itself. The result is
`.z-cache/bootstrap/z`, with the standard library beside it. Add that directory
to your `PATH`, or link `z` from one that is already there:

```sh
ln -s "$PWD/.z-cache/bootstrap/z" ~/.local/bin/z
z version
```

After you pull new changes, run `bun run bootstrap` again.

## Your first program

Create `hello.zs`:

```z
import console from "std/console";

function main(): i32 {
  const answer = 20 + 22;
  console.log(`answer=${answer}`);
  return 0;
}
```

Run it:

```sh
z run hello.zs
```

`main` is required for an executable entry point and returns the native process
exit code. Export-only `.zs` files are valid modules and do not require `main`.

Z uses `.zs` for source and `.zd` for foreign declaration contracts. It does
not claim `.z`, which Unix tooling commonly recognizes as a compressed archive.

## Useful commands

| Command | Purpose |
| --- | --- |
| `z check file.zs` | Check types, ownership, and everything else, without building |
| `z run file.zs` | Compile and run a program |
| `z run file.zs --release` | The same, optimized |
| `z test path` | Run the tests a file or project reaches |
| `z build path` | Build a project's program or library |
| `z emit file.zs` | Print the generated C |
| `z metadata path` | Print checked facts about public names, for tools and generators |

A path is a `.zs` file, or a directory with a `z.json`. `z build` takes a
project only.

Framework tools may add generated Z modules for one invocation without editing
`z.json` or authored source. They pass a versioned build product explicitly:

```sh
z build . --generated .zapp/generated/services.zbuild.json
```

The overlay uses exact module specifiers, cannot shadow project or standard
imports, and generated source is checked as ordinary Z. An overlay may also
adapt one exact call, which it names by the hash of its source. A generated
adapter can import an exported type declared beside
`main`: its compiler-created function link does not invent a source import
cycle. Ordinary imports in either authored or generated files still reject
cycles, and generated code keeps the normal type and visibility checks.

Native dependencies belong in `z.json`. Portable libraries use
`target.link.libraries`; Apple executables can use
`target.link.frameworks` for checked names such as `AppKit` and `WebKit`
without adding a Swift subtarget or raw linker flags. Reusable source packages
carry their required header paths, libraries, and frameworks transitively under
`library.native`, so applications do not duplicate package implementation
details.

## Editor support

The repository includes an extension for VS Code and Cursor. It isn't in a
marketplace, so install it from the repository:

```sh
./scripts/install-editor-extension.sh
```

It starts `z lsp`, the compiler's own language server, from the `z` on your
`PATH`. That gives errors as you type, hover, completion, definitions (into C
headers too), and colors that follow what the check found. `z.json` files get
completion and validation as well.

For the compiler's tests and internals, use the
[repository documentation](https://github.com/popaprozac/z/tree/main/docs).
