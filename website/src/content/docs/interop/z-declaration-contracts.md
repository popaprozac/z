---
title: Z declaration contracts
description: Add ownership, cleanup, status, callback, and lifetime semantics to a native header without restating its ABI.
sidebar:
  order: 3
---

An adjacent `.zd` file augments a native header with facts the header cannot
express. It does not replace the header or declare a second ABI.

```z
declare module "vendor.h" {
  export function vendor_open(): _ | null {
    deinit vendor_close;
  }
}
```

The `_` means “use the type Clang derived for this position.” The compiler
checks the declaration against the real `vendor_open` symbol and gives Z an
owned nullable handle whose cleanup is `vendor_close`.

The source file remains simple:

```z
import native from "vendor.h";

function inspect(): i32 {
  const handle = native.vendor_open();
  if (handle == null) return 1;

  return native.vendor_read(handle);
} // vendor_close runs exactly once
```

## The authoring model

Name the exact header in `declare module`, then describe only declarations that
need additional semantics:

```z
declare module "sqlite3.h" {
  export function sqlite3_open(
    in filename: _,
    out database: _ | null {
      deinit sqlite3_close;
    }
  ): void throws _ {
    success 0;
  }

  export function sqlite3_close(move database: _): _;
}
```

This contract contributes four facts:

1. `filename` is borrowed for the call.
2. `database` is an output initialized by the call.
3. A non-null result owns one handle cleaned up by `sqlite3_close`.
4. Native status `0` becomes successful `void`; every other status is the typed
   error used by `try` and `attempt`.

There is no import statement inside the `.zd`. The `declare module` header is
already the authoring scope, and editor completion can use its Clang symbols.

The same capability vocabulary applies when a free C function accepts a
concrete Objective-C object:

```z
declare module "desktop_host.h" {
  export function observe_window(in window: _, in title: _): _;
}
```

Clang remains authoritative for the `NSWindow *` or `NSString *` identities;
`in` states that the function borrows those ARC references for the call. The
generated call passes the original objects directly, without a wrapper or raw
pointer type.

## Core vocabulary

| Fact | Meaning at the Z boundary |
| --- | --- |
| `in value: _` | Read-only call-scoped borrow |
| `inout value: _` | Exclusive readable/writable borrow |
| `out value: _` | Must be initialized on every successful path |
| `move value: _` | Native call consumes the Z owner |
| `deinit release;` | Name deterministic cleanup for returned or output storage |
| `owned;` | Returned C value resource is a new unique owner |
| `borrowed;` | Returned native resource is a non-escaping view; for a shared handle, Z takes a reference of its own |
| `share retain;` | Copies of this handle share one object through its reference count |
| `project input: Slice<u8> { … }` | A pointer and its length become one slice |
| `size field;`, `zero;` | Z fills in the struct's own size; a literal may leave fields out |
| `success VALUE;` | Map one native status to successful typed completion |
| `fixed CONSTANT;` | Hide a policy argument and always pass the header constant |
| `borrowed from owner;` | Tie a returned view to one borrowed input owner |
| `invalidates owner;` | Reject the call while derived views remain live |
| `target receiver;` | Pair a native `SEL` callback with an object parameter; checked inline `objc.selector(Type.method)` references preserve method/target evidence |
| `type @thread(main) (in value: NativeObject) => void;` | Assert the signature erased by `SEL`; main is a callback requirement, not an automatic hop |

`owned` and `borrowed` have no implicit default for resource-classified return
values. A generated contract should fail closed and require a person to supply
the behavioral fact rather than guess ownership.

## Selector callback contracts

This contract describes a method that calls a selector back:

```z
declare module "AppKit/AppKit.h" {
  export function NSWindow.displayLinkWithTarget(target: _, selector: _): _ {
    callback selector {
      target target;
      type @thread(main) (in link: CADisplayLink) => void;
      invoked repeatedly;
    }
  }
}
```

The outer function and target/selector parameter types must match the header.
The callback signature is different: `SEL` erases it, so this fact must come
from reviewed native documentation. The first tier accepts scalar/native-enum
values and borrowed imported Objective-C object parameters, with scalar/enum
or `void` returns. `target target;` reads as the fact followed by the native
parameter's name.

Callers use `objc.selector(Type.method)` inline in the selector argument.
The compiler checks method visibility, concrete signature and capabilities,
the non-null native subclass target, and main-executor context. Known
constructing/dying receiver aliases are rejected; a direct Ready check also
protects registrations reached indirectly through helper functions.
Bare/stored `SEL` values cannot substitute for this evidence. No closure
environment, automatic hop, or implicit invalidation is introduced.
Display links still need explicit main-run-loop registration
and invalidation during shutdown.

## Returned resources

By-value C resources can receive move-only RAII semantics:

```z
declare module "raylib.h" {
  export type Image {
    move;
    deinit UnloadImage;
  }

  export function GenImageColor(width: _, height: _, color: _): _ {
    owned;
  }

  export function UnloadImage(move image: _): _;
}
```

The original C layout and calls remain unchanged. Z now prevents accidental
copy, double unload, and use after consuming cleanup.

A `borrowed;` resource return is conservatively non-escaping in the current
tier. It cannot be stored in a field or collection, captured, returned, or
passed to a consuming operation. Future named lifetime contracts may safely
relax that boundary; the compiler does not accept an unproven dangling shape
today.

## Reference-counted handles

Many C objects count their references. Name the functions that do it, and the
handle becomes an ordinary Z value that you can copy and store:

```z
declare module "vendor.h" {
  export type Widget {
    share widget_ref;     // takes another reference
    deinit widget_unref;  // gives one back
  }

  export function button_new(): _ {
    owned;
  }

  export function button_parent(in button: _): _ | null {
    borrowed;
  }
}
```

Each copy takes a reference, and each owner gives its own back. Every result
says whether the caller owns it (`owned;`) or only gets to look at it
(`borrowed;`), in which case Z takes a reference. A library such as GTK also
returns new objects that no one owns yet: mark those `unclaimed;` and name the
function that takes them with `claim`.

When one kind of handle is also another, say so, and say how to ask:

```z
export type Button extends Widget {
  when widget_kind(this) == KIND_BUTTON;
}
```

A `Button` now goes wherever a `Widget` is expected. The other way,
`if (widget instanceof vendor.Button)` asks the object itself.

## A pointer and its length

C passes bytes as two arguments. A contract makes them one slice:

```z
export function vendor_hash(in data: _, length: _): _ {
  project input: Slice<u8> {
    data data;
    length length;
  }
}
```

The call is `vendor.vendor_hash(bytes)`, and nothing is copied. For a buffer that
C writes into, use `inout data: _` and `project inout`.

## Structs with a size field

Some libraries want a struct's own size in one of its fields, and zero in every
field you don't use:

```z
export type Options {
  size size;
  zero;
}
```

Z then writes the size itself, and a literal names only what it needs:
`vendor.Options({ width: 4, height: 5 })`.

## Hide native policy parameters

Some C APIs require a sentinel or ownership-policy argument callers should not
choose independently:

```z
export function sqlite3_bind_text(
  in statement: _,
  index: _,
  in text: _,
  byteCount: _,
  destructor: _ { fixed SQLITE_TRANSIENT; }
): void throws _ {
  success 0;
}
```

The Z call omits `destructor`; generated native code inserts the verified header
constant. This is particularly useful when one C argument determines how long
another argument's bytes remain valid.

`fixed` also supports header sentinels written as an explicitly typedef-cast
integer expression, including SQLite's `SQLITE_TRANSIENT`. Clang canonicalizes
the cast type and Z requires it to match the hidden native parameter; the
function-pointer-shaped sentinel does not become a general Z value.

## Contract callbacks as one relationship

A C library that keeps a callback usually takes three things: the function, a
context pointer to pass back to it, and a function that releases the context.

```c
typedef void (*watch_fn)(void *context, const char *path, int32_t kind);
typedef void (*release_fn)(void *context);

Watcher *watcher_start(watch_fn on_change, void *context, release_fn release);
```

A `callback` block says how they belong together:

```z
declare module "./watch.h" {
  export function watcher_start(move on_change: _, context: _, release: _): _ | null {
    deinit watcher_stop;

    callback on_change {
      context context;
      deinit release;
      thread caller;
      invoked repeatedly;
    }
  }

  export function watcher_stop(move w: _): _;
  export function watcher_poll(in w: _): _;
}
```

The caller passes one closure. Z fills in the context and the release function:

```z
import watch from "./watch.h";

function main(): i32 {
  let changes = 0;
  const watcher = watch.watcher_start(move (path, kind) => {
    changes = changes + 1;
    console.log(`${String.from(path)} changed (${changes})`);
  });
  if (watcher == null) return 1;
  watch.watcher_poll(watcher);
  watch.watcher_poll(watcher);
  return 0;
}
```

`move` on the parameter says that C keeps the callback after the call returns. Z
frees the closure, and everything it captured, when C calls `release`. A callback
that C only uses during the call takes neither `move` nor a release function.

Callback facts include:

| Fact | Purpose |
| --- | --- |
| `context context;` | Name the parameter that carries the closure to C and back |
| `deinit release;` | Name the parameter that takes the function C calls when it is done |
| `invoked once;` | C calls it exactly once |
| `invoked repeatedly;` | C calls it any number of times, or never |
| `thread caller;` | C calls and releases it on the thread that passed it |
| `thread any;` | C may call it on any thread, so its captures must be safe to share |
| `type (in item: Item, data: _) => _;` | Say which handle a `void *` argument is |

## Borrowed native fields and invalidation

Named foreign lifetimes describe runtime-owned storage without exposing raw
pointers or adding general lifetime parameters to Z:

```z
declare module "events.h" {
  lifetime eventMemory;

  export type TextEvent {
    project text: view cstring | null {
      borrowed from eventMemory;
    }
  }

  export function poll(out event: _): _ {
    invalidates eventMemory;
  }
}
```

The projected text can be read while valid. Calling `poll` while such a view is
still live is rejected. Copy with `String.from(text)` when the bytes must
survive the next native event operation.

## What the compiler can prove

`.zd` validation has two layers:

- **ABI-checkable facts:** symbol existence, parameter position, native type,
  callback typedef shape, constant compatibility, record field, and calling
  convention are checked against Clang data.
- **Behavioral facts:** ownership, invocation cardinality, callback thread,
  cleanup behavior, and runtime lifetime relationships may not exist in the
  header. The contract author owns their accuracy.

This is why `.zd` is safer than an `unsafe` block but is not magical proof of
undocumented vendor behavior. It centralizes the assertion, checks everything
that can be checked, exposes it to tooling, and makes every call site obey the
resulting contract.

:::note[Cost model]
`.zd` facts normally compile away into direct native calls plus work required by
their stated semantics: cleanup, retains/releases, callback environments,
status checks, or bounds descriptors. The declaration file itself is not a
runtime wrapper layer.
:::

For the complete current grammar, including discriminated C unions, async
completion synthesis, Objective-C executor facts, and every diagnostic rule,
use the authoritative
[`.zd` reference](https://github.com/popaprozac/z/blob/main/docs/z-declarations.md).

Next: [Unsafe native calls](/interop/unsafe-native-calls/).
