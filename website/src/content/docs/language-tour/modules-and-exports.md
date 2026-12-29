---
title: Modules and exports
description: Build explicit source graphs with namespace imports, selective imports, aliases, and immutable module constants.
sidebar:
  order: 9
---

Every `.zs` file is a module. Declarations are private unless marked `export`,
and an export-only module does not need `function main()`.

```z
// geometry.zs
export struct Point {
  x: i32;
  y: i32;
}

export function total(in point: Point): i32 {
  return point.x + point.y;
}

function internalAudit(in point: Point): void {
  // private to this module
}
```

## Package-internal APIs

`internal` exposes implementation declarations to sibling modules in the same
manifest-defined package without publishing them to consumers:

```zs
// src/window-state.zs
internal struct WindowRecord {
  id: String;
}

export class WindowManager {
  internal function publish(inout this, in record: WindowRecord): void {}
}
```

Sibling modules use ordinary relative imports. A dependent package cannot
import `WindowRecord` or call `publish`, and those names are omitted from its
completion and public metadata. The owning `z.json` must declare
`package.name`; directory proximity or presence in one linked graph does not
grant access. `internal` and `export` are mutually exclusive.

The same boundary applies to `internal constructor`: dependent packages may
name and receive the class, but only the owning package may construct it. The
inaccessible constructor signature is omitted from public metadata and editor
call surfaces.

`internal` is a Z package boundary, not a C visibility annotation or a
native-code security boundary. An internal function cannot also be `@abi(c)`;
only explicit `@abi(c)` function declarations become supported C entry points
and appear in generated consumer headers. Public C wrappers may call internal Z
operations, preserving a narrow external ABI. A C-layout type that appears in
that ABI must still be described in the header even when dependent Z packages
cannot import its source declaration.

Generated framework code follows the same package boundary. A versioned
`.zbuild.json` overlay may assign a generated module an existing package
identity, allowing that generated module to use the package's `internal` API.
A checked call adapter may carry the identity only to its synthetic replacement
member access. It does not make the member public, grant access to authored
application code, expose it through completion or metadata, or bypass
`private`; omitting the package identity makes the generated access external.

## Namespace imports

A namespace import keeps the source module visible at use sites:

```z
import geometry from "./geometry.zs";

const point = geometry.Point({ x: 20, y: 22 });
const answer = geometry.total(point);
```

This form is useful when a module exports several related names or when
qualification makes code easier to read.

## Selective imports and aliases

Import only the declarations a module needs:

```z
import { Point, total } from "./geometry.zs";
import { translate as movePoint } from "./geometry.zs";
```

Aliases are ordinary local module bindings. Hover and definition navigation
should show both the local alias and original exported declaration.

Z ownership words are contextual, so an imported declaration may still use a
name such as `move` when the surrounding grammar is unambiguous:

```z
import { translate as move } from "./geometry.zs";
const shifted = move(point, 1, -1);
```

## Module constants

Modules may publish immutable compile-time values:

```z
// app-config.zs
export const APP_NAME: String = "Z Notes";
export const DEFAULT_PORT: u16 = 34115;
export const ENABLE_METRICS: boolean = true;

const CONFIG_REVISION = 1;
```

An exported or internal constant requires an explicit type so its cross-module
contract cannot change when the initializer is edited. A module-private
constant may infer its type.

Module storage is immutable: there is module-level `const`, not module-level
`let`. Importing a Z module does not execute a hidden initializer. Runtime
application roots use explicit ownership mechanisms such as `Once<T>` rather
than depending on initialization order.

A constant can hold any plain data: literals, struct literals, enum cases,
fixed arrays, and other constants, in any order.

```z
struct Color {
  red: u8;
  green: u8;
  blue: u8;
}

struct Theme {
  name: String;
  accent: Color;
  shades: Color[2];
}

const INK = Color({ red: 20, green: 20, blue: 24 });

export const DARK: Theme = Theme({
  name: "Dark",
  accent: INK,
  shades: [INK, Color({ red: 60, green: 60, blue: 70 })],
});
```

It is part of the program file, so nothing runs before `main`. That is why
arithmetic, calls, `new`, and templates are refused here. Storing a constant, or
passing it on, gives a copy.

## Embedded files

Use `std/embed` when immutable file bytes should ship inside the native binary:

```z
import embed from "std/embed";

export const INDEX_HTML: embed.StaticBytes =
  embed.bytes("./assets/index.html");
```

The path must be a string literal and is resolved relative to its declaring
module. Missing files and directories are compile errors. `embed.StaticBytes`
is immutable process-lifetime storage with `.length`, checked indexing, and
implicit immutable `Slice<u8>` borrowing. It is cleanup-free, copyable, and
thread-shareable; runtime Arrays and Slices cannot be converted into it.

## One import surface, different producers

The same source shape names three kinds of module:

```z
import console from "std/console";       // standard library
import geometry from "./geometry.zs";   // Z source
import sqlite from "sqlite3.h";         // native header
```

Resolution is not the same behind the scenes:

- Relative `.zs` paths join the checked Z source graph.
- `std/...` resolves a standard-library module.
- Header imports ask Clang for native ABI declarations and layouts.

Source libraries declare their package identity and public entry points in
`z.json`:

```json
{
  "package": {
    "name": "zapp",
    "version": "0.1.0"
  },
  "library": {
    "entry": "src/zapp.zs",
    "exports": {
      "./window": "src/window.zs"
    }
  }
}
```

The consumer declares one dependency alongside its target:

```json
{
  "dependencies": {
    "zapp": { "path": "../zapp" }
  },
  "target": {
    "name": "notes",
    "entry": "main.zs"
  }
}
```

The compiler and editor then resolve `import { Application } from "zapp";`
without source rewriting. The library entry supplies the package root and only
exact exported subpaths are public. Local path dependencies work transitively.
There is no registry yet, so there are no versions to pick, downloads, or
lockfiles.

Systems packages can own their native implementation requirements alongside
their public source surface:

```json
{
  "package": { "name": "desktop", "version": "0.1.0" },
  "library": {
    "entry": "src/desktop.zs",
    "native": {
      "includeDirectories": ["include"],
      "link": {
        "directories": ["lib"],
        "libraries": ["desktop_native"],
        "frameworks": ["AppKit"]
      }
    }
  }
}
```

Those paths resolve from the package's own manifest and compose transitively
with the consumer target. Applications select deployment policy; they do not
repeat a dependency's headers, native libraries, or frameworks.

Put a requirement that differs by platform under `platforms`:

```json
{
  "library": {
    "entry": "src/host.zs",
    "native": {
      "platforms": {
        "macos": { "link": { "frameworks": ["AppKit", "WebKit"] } },
        "linux": { "pkgConfig": ["gtk4", "webkitgtk-6.0"] },
        "windows": { "link": { "libraries": ["ole32", "user32"] } }
      }
    }
  }
}
```

The entry for the platform being built is added to the common requirements.
`pkgConfig` names system packages, which `pkg-config` looks up. An application's
`target` accepts `platforms` too.

A native import does not introduce an automatic wrapper call. See
[Native interop](/interop/) for header and `.zd` behavior.

## Graph rules

Z resolves an acyclic source-module graph and reports missing modules,
duplicate bindings, unavailable exports, and cycles directly. It does not use a
separate `import type` syntax to paper over runtime module cycles: Z imports do
not execute JavaScript-style module initialization, and accepted source graphs
remain statically resolvable.

Project entry points, artifact kinds, native include paths, libraries,
frameworks, and target settings belong in `z.json`. Application-specific facts
live under `target`; reusable implementation requirements live under
`library.native`. Source modules stay focused on declarations and imports.

:::note[Cost model]
Source imports and aliases are compile-time graph relationships. They do not
create runtime namespace objects or wrapper calls. Literal module constants
and struct constants lower to static storage rather than runtime initialization
functions.
:::

See the complete runnable
[module example](https://github.com/popaprozac/z/tree/main/examples/language/modules).

Next: [Closures and function values](/language-tour/closures-and-function-values/).
