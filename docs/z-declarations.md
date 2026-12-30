# Z declaration files (`.zd`)

Z imports ABI declarations from the real C, Objective-C, C++, or generated Swift
header. An adjacent `.zd` file adds semantic facts that the header and Clang AST
cannot prove: ownership, borrowing, cleanup, hidden sentinel arguments, status
errors, callback lifetime, and thread transfer.

An empty `.zd` is never required. Header-derived types, constants, records,
plain value-ABI functions, and Objective-C declarations remain available
directly from the header when Z can represent them safely. A C function that
needs pointer ownership, borrowing, cleanup, status projection, or another
semantic contract stays unavailable until a `.zd` describes it; using that
function produces a focused "no checked function" diagnostic at the call site.
This keeps header-only imports convenient without inventing safety facts.

A `.zd` file is not a duplicate header and cannot invent a native declaration.
Every named native function, type, outer parameter, context, release operation,
and constant is checked against the imported header before it reaches semantic
analysis. C callback typedefs carry their signatures in the header; Objective-C
`SEL` does not. An inline selector callback signature is a trusted behavioral
assertion, not a signature Clang can recover from `SEL`.

For:

```z
import sqlite from "sqlite3.h";
```

the project-local contract is `sqlite3.h.zd` next to the importing source:

```z
declare module "sqlite3.h" {
  // semantic additions only
}
```

Qualified includes may use either a mirrored path or the adjacent header
basename. For `import curl from "curl/curl.h"`, Z first checks
`curl/curl.h.zd` and then the much more convenient adjacent `curl.h.zd`.
The `declare module "curl/curl.h"` string still identifies the exact header and
prevents a same-basename contract from attaching to the wrong import.

The enclosing `declare module` is already the authoring scope. No import is
required inside the `.zd` file; the editor loads that header for completion,
hover, and validation. The compiler checks a contract against the real header
whenever a `.zs` file imports that header, so to check a `.zd`, run `z check` on
a module that imports it. A `.zd` can't be the path given to `z check`.

## Complete current shape

```z
declare module "vendor.h" {
  lifetime eventMemory;

  export type VendorTextEvent {
    project text: view cstring | null {
      borrowed from eventMemory;
    }
  }

  export type VendorEvent {
    discriminant type {
      variant textInput {
        member text;
        when VENDOR_EVENT_TEXT_INPUT;
      }
      fallback other;
    }
  }

  export function vendor_poll(out event: _): _ {
    invalidates eventMemory;
  }

  @thread(main)
  export type NativeValue {
    move;
    deinit;
    thread {
      transfer;
      deinit;
    }
  }

  export function vendor_open(
    out handle: _ | null { deinit vendor_close; },
    flags: _,
    sentinel: _ { fixed VENDOR_DEFAULT; }
  ): void throws _ {
    success VENDOR_OK;
  }

  export function vendor_close(move handle: _): _;

  export function vendor_position(
    out x: _,
    out y: _
  ): _;

  export function vendor_setopt(
    in handle: _,
    option: VENDOR_OPTION_TEXT,
    in text: cstring
  ): void throws _ {
    success VENDOR_OK;
  }

  @thread(main)
  export function vendor_visit(
    in operation: _,
    context: _
  ): _ {
    callback operation {
      context context;
      invoked repeatedly;
    }
  }

  export function vendor_observe(
    move operation: _,
    context: _,
    release: _
  ): _ {
    callback operation {
      context context;
      deinit release;
      thread caller;
      invoked repeatedly;
    }
  }

  export function vendor_hash(
    in data: _,
    length: _
  ): _ {
    project input: Slice<u8> {
      data data;
      length length;
    }
  }

  export type VendorImage {
    move;
    deinit vendor_image_destroy;
  }

  export function vendor_image_load(in path: cstring): _ {
    owned;
  }

  export function vendor_default_image(): _ {
    borrowed;
  }

  export function vendor_image_metadata(in image: _): _ | null {
    borrowed from image;
  }

  export function vendor_image_advance(in image: _): _ {
    invalidates image;
  }

  export function vendor_setopt(
    in owner: _,
    option: VENDOR_WRITE,
    move write: _
  ): connection throws _ {
    success VENDOR_OK;

    callback write {
      type VendorWriteCallback;
      context option VENDOR_CONTEXT;
      owner owner;
      project bytes: Slice<u8> {
        data buffer;
        length size * count;
      }
      failure VENDOR_WRITE_ERROR;
      thread caller;
      invoked repeatedly;
    }
  }

  export function ZVendorWorker.calculate(
    value: _,
    move completion: _
  ): _ {
    callback completion {
      thread any;
      invoked once;
    }
  }
}
```

For a native signature such as `uint32_t vendor_position(float *x, float *y)`,
the two `_` placeholders are inferred as `f32` from Clang. `out` is the added
semantic fact: each pointer initializes exactly one caller-owned scalar during
the call. Z therefore accepts uninitialized mutable bindings, passes their
addresses directly, and makes both `f32` values readable only after the call.
Use `inout` when native code may read the previous scalar value and replace it;
use `in` for a const pointer that borrows one stored scalar.

Only facts supported by the current compiler are accepted. Undesigned future
spelling does not silently pass through.

### What the native compiler refuses

These forms still need Stage 0:

- a typed argument of a C variadic function (`option: CURLOPT_URL`,
  `in url: cstring`, `value: clong`), and what goes with it for a callback:
  `connection throws _`, `context option`, and `owner`;
- `failure` and `project` in a callback's body;
- a `discriminant` whose tag is an integer in the header while its `when` lines
  name enum constants, as SDL's `SDL_Event` has;
- `async completion`, which turns a completion handler into a `Task`.

Selective aliases and namespace calls use the same signature/effect
checker as ordinary Z functions. An adjacent `.zd` augments the safe
header-inferred surface rather than replacing it: functions whose ABI is
already representable remain available without being restated, while a symbol
that is neither safely inferred nor described by the checked contract is
rejected. A fixed `const char *` parameter written with
inferred `_` becomes an intrinsically borrowed `cstring`; an owned Z `String`
may supply that argument for one call without being moved or copied. Native
lowering passes its existing NUL-terminated storage and keeps ordinary Z cleanup
on the owner. Infallible calls and borrowed text views remain direct. Scalar
capability calls take the stored value's address, and `out`
participates in ordinary definite initialization. Null-only positions require
a literal `null` and lower to `NULL`; fixed
positions disappear from the Z signature and are reinserted in their original
ABI order. Status calls use a generated C11 adapter that invokes the native
function once with that same argument plan and constructs `Result<void, E>`.
The standalone native driver
discovers the adjacent contract and reads the header itself, with `clang`.

## Declaration dictionary

| Form | Meaning in Z | Native evidence or lowering |
| --- | --- | --- |
| `declare module "header"` | Bind this contract to one imported header | Specifier and resolved header must match |
| `lifetime name;` | Name runtime-owned native storage whose validity can span several values or calls | Compile-time-only `.zd` identity. It emits no storage and is not ordinary Z lifetime syntax |
| `export function name(...)` | Refine an existing native function | Name, parameter count/order, and native types come from Clang. Native names keep their header spelling even when it is a Z keyword, such as `scope: _` or `in in: _` |
| `export function Type.method(...)` | Refine an existing Objective-C method | The class, selector base name, parameter names, and types must match Clang; static and instance methods share this declaration shape |
| `export function Interface.method(...)` | Say what a C header can't about a COM method | See [COM objects](interop-model.md#what-the-header-cant-say). The parameter names come from the header's table |
| `export type Name { ... }` | Refine an existing C record resource, shared handle, or C++/generated value type | C resources use `move; deinit release;`; shared handles use `share retain; deinit release;` (see Shared handles); Clang proves C++ lifecycle operations |
| `size field;` in a C struct type | Z sets this field to the struct's own size | The field must be an integer in the header. A program can read it, but not name it in a literal or assign it |
| `zero;` in a C struct type | A literal may leave fields out; they are zero | Fields that Z has no type for, such as a pointer, are zero too and stay hidden. Refused where the header marks a pointer `_Nonnull`, also in a struct inside this one |
| `discriminant tag { ... }` in a C union type | Define the native tag member used for checked borrowed matching | The target must be an imported union and `tag` must be an integer scalar or nominal enum member |
| `variant name { member payload; when CONSTANT; }` | Map one or more native tag constants to one Z match variant and active union member | Constants and the cleanup-free struct member are verified against the header. A pointer-bearing member is exposed only as a view-only record: safe fields remain readable, raw pointers remain hidden, and only contracted projections are added |
| `variant name { when CONSTANT; }` | Map a tag-only native event to a payloadless Z match variant | No union member becomes readable in that arm |
| `fallback other;` | Preserve every unlisted native tag | The fallback arm binds the raw discriminator scalar, so a contract may remain intentionally partial |
| `@thread(main)` above `export type Name;` | Isolate an existing native type to the main executor | The type must exist in the imported header; values, construction, member access, destruction, and containing Z aggregates retain the affinity |
| `@thread(main)` above `export type Name { ... }` | Combine executor isolation with native value lifecycle facts | Affinity is independent from copy/move/deinit capability |
| `@thread(main)` above `export function name(...): _` | Isolate a native function or Objective-C method | Calls require proven main-executor context; async code on another thread calls it with `await`, which runs it on main; the native ABI is unchanged |
| `_` | Infer the ABI type from the header | Never means dynamic or untyped |
| `_` matching fixed C `const char *` | Infer an intrinsically borrowed `cstring` input | A `cstring` or owned Z `String` may be passed for the call; owned `String` storage is lent without a copy or ownership transfer. A typedef of `char`, such as GLib's `gchar`, counts as `char` |
| `_ \| null` | Expose a header pointer/reference as nullable | Requires a compatible native pointer/reference representation |
| `null` parameter type | Caller must supply literal `null`; no other value inhabits the parameter type | Requires a native pointer and emits `NULL` without introducing a raw pointer type |
| `in name: _` | Read-only, call-scoped borrow | Typically `const T *`, `const T &`, or a call-only callback |
| `inout name: _` | Exclusive mutable borrow | Typically `T *` or `T &`, also through a name for the pointer to a struct, such as Windows' `LPRECT`; caller spells `inout value` |
| `out name: _` | Callee initializes caller storage | Typically an output pointer such as `T *`/`T **`, or a name for the pointer to a struct; unreadable until initialized |
| `move name: _` | Transfer ownership into the native call | C by-value resource, C++ rvalue/owned parameter, or escaping callback, when the full contract proves it. A shared handle passed without `move` gives the call a reference of its own, and the caller keeps its one |
| `view cstring` | Borrowed native text tied to the supported input owner | Copies explicitly when converted to owned Z `String` |
| `deinit release;` | Associate owned storage with its exact cleanup operation | Meaning depends on whether it appears on a result, output, callback, or type |
| `owned;` in a function result block | Return a new unique C value-resource owner, or a shared handle reference the caller owns | The return must be a record classified by `export type`, or a shared handle; Z schedules its named cleanup |
| `borrowed;` in a function result block | Return runtime-owned C resource storage without cleanup | C value resources and exact header-derived opaque pointer identities become lexical non-escaping views: no fields, collections, enum payloads, captures, returns, consuming calls, or owned `Option` lifting. A shared handle instead becomes an owned value that takes its own reference |
| `borrowed from owner;` in a function result block | Return a non-owning C pointer whose lifetime is tied to one input handle | `owner` must name a non-null immutable `in` pointer parameter. Z may preserve the result as `view T` or `Option<view T>` while preventing the owner from moving or dying first |
| `share retain;` in an `export type` block | Make `T *` a reference-counted handle that a copy shares by taking a reference | `retain` takes one pointer, typed or `void *`; the type also names its release with `deinit` |
| `claim take;` in an `export type` block | Take a new object that no one owns yet when an `unclaimed;` result arrives | Requires `share`; `take` has the pointer rules of `share` |
| `export type Child extends Parent;` | Say that every `Child *` is also a `Parent *` | Both are handles. The child is freed, shared, and claimed as the parent is, so its block names none of these; C has no way to state this, so it is reviewed metadata |
| `when test(this);` in an `export type Child extends Parent` block | Say how to ask an object whether it is a `Child` | A call of the header's functions, or two compared with `==`; `this` is the object. Clang's types are checked |
| `Child` as a function's result type | Name a narrower type than C does, as GTK's constructors return `GtkWidget *` | `Child` must extend the header's type and have a `when` test; Z asks each object that arrives and stops the program if it is not one |
| `project field: view cstring { borrowed from lifetime; }` in an `export type` block | Expose one otherwise-hidden `const char *` record field as a non-null borrowed text view | Clang proves the field and pointer shape; the declaration names the native lifetime that keeps its bytes valid |
| `project field: view cstring \| null { borrowed from lifetime; }` in an `export type` block | Expose one otherwise-hidden nullable `const char *` field | Access produces `view cstring | null`; null must be narrowed and persistence requires `String.from(view)` |
| `invalidates owner;` in a function contract block | Declare that the native call may invalidate outstanding views derived from one input handle | `owner` must name a non-null immutable `in` pointer parameter. The call is rejected while any such view is live; the native ABI remains the original `T *`, not `T **` |
| `invalidates lifetime;` in a function contract block | Declare that the call may replace runtime-owned storage represented by a declared foreign lifetime | The name must come from `lifetime name;`; the call is rejected while any projected view carrying that lifetime remains live, with no runtime check or ABI change |
| `fixed CONSTANT;` or `fixed 0;` | Hide one native ABI parameter and always pass a header constant or a decimal number | Z call omits that argument; generated native code inserts the value in place. A number must fit the C integer |
| `void throws _` | Project an integer or integer-backed native enum status into Z's error channel | Native return type remains ABI-exact and allocation-free; enum errors retain their imported enum type |
| `void throws _;` without a block | Throw a negative `HRESULT` of a COM call | The C function returns `HRESULT`; every other code is dropped |
| `success N;` | Treat numeric status `N` as successful `void` completion | Every other integer or enum status becomes the typed error value |
| `success CONSTANT;` | Treat a header-defined integer or enum constant as successful completion | The constant must exist and match the native return type; generated C preserves its symbolic spelling |
| `option: ENUM_MEMBER` | Restrict this argument to one exact header constant | Selects a safe overload of a native variadic function |
| `in value: cstring` after the fixed native parameters | Give a C variadic argument an explicit safe type | The native function must be variadic; the Z call remains a direct native call |
| `value: clong` after the fixed native parameters | Require the exact C `long` variadic ABI | Projects to the target-width fixed Z integer and emits an explicit `(long)` cast |
| `connection throws _` | Turn a native status-returning callback registration into a move-only connection | Success returns `native.Connection`; failure preserves the native integer or enum status |
| `callback operation { ... }` | Classify a named native callback or Objective-C block parameter | The parameter must exist and have a compatible native callable type |
| `invoked once;` | Assert exactly one native callback invocation | Required before an exactly-once callback may synthesize a Z `Task`; generated async adapters trap a duplicate invocation before touching completed task storage |
| `invoked repeatedly;` | Assert zero or more native callback invocations | Required for owner-tied callback connections; also valid for call-scoped APIs such as sorting and visitation |
| `context context;` | Pair a C callback with its opaque native context parameter | Generated trampoline recovers the exact Z closure environment; ARC-owned Objective-C blocks omit this |
| `type NativeCallback;` | Name the exact callback typedef used by an option-selected native callback | The typedef and its full function-pointer signature must exist in the header |
| `target receiver;` inside `callback selector` | Pair an Objective-C `SEL` parameter with its object receiver parameter | Both outer parameters must match the header. Callers pass inline `objc.selector(Type.method)`; Z checks the method, paired target, and Ready lifecycle boundary without a closure environment |
| `type @thread(main) (in value: NativeObject) => void;` | Assert the callback signature erased by `SEL` | Concrete types and passing capabilities are checked; the callback signature itself comes from native documentation. `@thread(main)` is a requirement, not scheduling or a delivery guarantee |
| `context option CONSTANT;` | Name the separate native option used to install the opaque callback context | Constant must exist, match the native option type, and differ from the callback option |
| `owner handle;` | Tie a callback connection to one borrowed native owner parameter | Z prevents the owner from moving or deinitializing while the connection is live |
| `project input: Slice<u8> { data data; length length; }` in a function body | Replace a native byte pointer plus its length with one named borrowed `Slice<u8>` argument | `in` on the pointer says C only reads the bytes; `project inout` requires a pointer that isn't `const`, and explicit `inout` at the Z call site. A length narrower than 64 bits is checked at each call. With `out len: _`, C reads the length through a pointer and writes a number back |
| `project bytes: Slice<u8> { data buffer; length size * count; }` in a callback body | Project native callback byte parameters into one named borrowed `Slice<u8>` callback argument | Every named callback parameter and its native type are checked against the typedef |
| `failure N;` in a callback body | Return numeric native value `N` if the Z callback throws | Checked against the nested callback's native return type, not the enclosing foreign function return |
| `failure CONSTANT;` in a callback body | Return a header-defined native failure value if the Z callback throws | The constant must exist and be compatible with the callback return type; the thrown Z payload is destroyed at the boundary |
| `thread caller;` | Callback invocation and release remain on the registering thread. A C callback without a `thread` line means the same; for an Objective-C block without one, Z decides from what the closure holds | Escaping closure environment uses ordinary thread-local ownership; a closure written in a call made from `@thread(main)` code may use main-thread state. Native code checks the thread each time C calls or releases the closure, and stops the program on another one; a block made on main cleans up there instead |
| `thread any;` | Callback invocation and release may occur on arbitrary threads, including overlapping invocations | Escaping closure environment uses atomic ownership, every capture must satisfy Z's conservative concurrent-shareability rules, and C/Objective-C adapters enter the active Z runtime for bounded invocation and release |
| `copy;` | Native value has usable copy construction | Enables `copy value` and copying aggregate storage that contains it |
| `move;` | Native value has usable move construction | Enables ownership transfer and `std::move` lowering |
| `thread { transfer; }` | One unique owner may cross to another native thread | Separate trusted fact from ordinary move construction |
| `thread { share; }` | Native identity may be shared across native threads | Stronger than transfer and therefore cannot be combined with it. On an Objective-C class, which needs no other fact, a `thread any` block may hold its objects, as when the header marks it `NS_SWIFT_SENDABLE` |
| `thread { ... deinit; }` | Destruction is permitted on the receiving thread | Required by the first unique native-owner `thread.spawn` tier |

## Discriminated native unions

C unions preserve layout but do not intrinsically record which member is
active. When a library carries a separate integer tag in the union, `.zd` can
turn that documented relationship into a checked, reusable match contract:

```z
declare module "SDL3/SDL_events.h" {
  export type SDL_Event {
    discriminant type {
      variant quit {
        when SDL_EVENT_QUIT;
      }

      variant windowClose {
        member window;
        when SDL_EVENT_WINDOW_CLOSE_REQUESTED;
      }

      fallback other;
    }
  }

  export function SDL_PollEvent(out event: _): _;
}
```

The Z side must borrow stored union storage:

```z
let event;
while (events.SDL_PollEvent(out event)) {
  match (in event) {
    quit => running = false;
    windowClose(windowEvent) => {
      console.log(`closing ${windowEvent.windowID}`);
      running = false;
    }
    other(type) => {}
  }
}
```

Z emits a direct C switch over `event.type`. `windowEvent` is a lexical
`view SDL_WindowEvent` implemented as a pointer to `event.window`; matching
does not allocate or copy the payload. Calling another `out event` while that
view is live is rejected. A payloadless variant exposes no member, and the
fallback carries the raw tag so the contract does not need to enumerate a
library's entire open-ended event space.

Pointer-bearing, cleanup-free payload structs are retained as **view-only
native records**. Their scalar, enum, and recursively safe record fields remain
readable through the borrowed match binding. Raw pointer fields are hidden:
they cannot be constructed, copied, stored, returned, passed by value, or read
in safe Z merely because Clang reported their layout.

An adjacent declaration may expose the first supported pointer field shape—a
native `const char *`—as a lifetime-bound text projection:

```z
declare module "SDL3/SDL_events.h" {
  lifetime eventMemory;

  export type SDL_TextInputEvent {
    project text: view cstring | null {
      borrowed from eventMemory;
    }
  }

  export type SDL_Event {
    discriminant type {
      variant textInput {
        member text;
        when SDL_EVENT_TEXT_INPUT;
      }
      fallback other;
    }
  }

  export function SDL_PollEvent(out event: _): _ {
    invalidates eventMemory;
  }

  export function SDL_PumpEvents(): _ {
    invalidates eventMemory;
  }
}
```

```z
match (in event) {
  textInput(input) => {
    const text = input.text;
    if (text != null) {
      console.log(text);          // allocation-free borrowed read
      const saved = String.from(text); // explicit owned copy for persistence
    }
  }
  other(type) => {}
}
```

`eventMemory` is a declaration-only identity for storage owned by SDL. It does
not allocate memory, add a runtime token, or introduce lifetime parameters into
ordinary Z. The compiler attaches that identity to `input.text` and rejects
`SDL_PollEvent`, `SDL_PumpEvents`, storage, capture, return, or suspension while
the projected view remains live. Once `String.from(text)` makes an owned copy,
the original view may end and later invalidation cannot affect the copy.

This field projection is distinct from the function/callback form
`project bytes: Slice<u8> { data ...; length ...; }`. Both deliberately use
`project` because they replace a lower-level native representation with one
checked Z view, but the surrounding `export type`, function, or `callback`
block determines which grammar applies.

Object destructuring in union patterns remains deferred: bind the payload view
and read its checked fields inside the arm. Diagnostics, hover,
completion, and semantic highlighting use the same contracted variant,
projection, and lifetime vocabulary.

## `deinit` by location

The repeated word describes the same fact—how an owned native resource is
released—but its owner is determined by location:

| Location | Owner created or retained | Example |
| --- | --- | --- |
| Function result block | Returned native handle | `(): _ \| null { deinit vendor_close; }` |
| `out` parameter block | Handle written into caller storage | `out handle: _ \| null { deinit vendor_close; }`; for one of [Apple's C objects](#apples-c-objects), `owned;` or `borrowed;` instead |
| `export type` block | C++/generated value storage, or every reference to a shared handle | `export type Lease { move; deinit; }` |
| C `callback` block | Escaping callback environment | `deinit release;` names the native destroy-callback parameter; ARC-owned Objective-C blocks omit it |
| `thread` block | Cross-thread destruction permission | `deinit;` has no name because the ordinary owner already carries its destructor |

`deinit` does not guess ownership. The surrounding result, output, native value,
or escaping callback contract must establish an owner first.

A handle's release takes the handle's own C type or an untyped pointer, and may
take more after it when its declaration fixes every one, since Z calls it with
no caller to ask:

```zs
declare module "bcrypt.h" {
  export function BCryptOpenAlgorithmProvider(
    out phAlgorithm: _ | null { deinit BCryptCloseAlgorithmProvider; },
    in pszAlgId: _,
    pszImplementation: null,
    dwFlags: _
  ): void throws _ { success 0; }
  export function BCryptCloseAlgorithmProvider(move hAlgorithm: _, dwFlags: _ { fixed 0; }): _;
}
```

A typedef of `void *`, as `BCRYPT_ALG_HANDLE` is, becomes a handle when a
function returns or fills one and names its release. The typedef's name is then
the type, so Z refuses one such handle where a function takes another, which C
accepts. One type has one release: declare a second close function for the same
typedef in a C wrapper. Z only knows null as a failure, so a function that
returns another value for one, as `CreateFileW` returns `INVALID_HANDLE_VALUE`,
gives a handle that looks valid; compare it in C.

A typed release is declared with its parameter `move`
(`export function vendor_close(move handle: _): _;`): that states it consumes
the handle, which its C signature alone cannot, since a reader such as
`int vendor_read(Vendor *handle)` has the same shape. `deinit` naming a typed
function not declared that way is an error.
A release that takes `const void *` takes any handle; one that takes `void *`, as
`free` does, accepts only a handle whose pointee is not `const`. Such a release
is named by `deinit` only and is not itself declared, because no single
Z type fits its parameter:

```zs
declare module "./vendor.h" {
  export function vendor_report(in vendor: _): _ | null {
    deinit free;
  }
}
```

## Apple's C objects

A C type that Apple's headers mark as an object, such as `CFStringRef` or
`CGColorRef`, is an Objective-C object in Z. ARC retains and releases it, so its
type, `CFRelease`, and most functions need no declaration at all. See
[Native interop](language-reference.md#native-interop) for the types.

Some headers don't say who releases an object. Calling such a function is
an error that names it, even where `Create` or `Copy` in its name suggests the
answer. Its declaration then says:

```zs
declare module "CFNetwork/CFNetwork.h" {
  export function CFNetworkCopySystemProxySettings(): _ | null {
    owned;
  }
}
```

An object that comes back through a pointer says it in the output's own block:

```zs
declare module "CoreFoundation/CoreFoundation.h" {
  export function CFStreamCreateBoundPair(
    alloc: null,
    out readStream: _ | null { owned; },
    out writeStream: _ | null { owned; },
    transferBufferSize: _
  ): _;
}
```

- `owned;` takes over a reference that the caller has to release.
- `borrowed;` takes a new one, and leaves the object's owner alone.

Write what the function's documentation says: `owned;` on a borrowed object
releases it twice. Where the header does say, a line that disagrees is an error.
So are `deinit CFRelease`, `share`, and `extends` for these types.

## Shared handles

A reference-counted C object, such as a GObject, is declared once by its type.
Its values are ordinary owned Z values: they can be copied, stored in fields
and collections, and passed on. Each copy takes a reference, and each owner
releases its own:

```zs
declare module "gtk/gtk.h" {
  export type GtkWidget {
    share g_object_ref;
    claim g_object_ref_sink;
    deinit g_object_unref;
  }
  export function gtk_label_new(str: _): _ {
    unclaimed;
  }
  export function gtk_widget_get_parent(in widget: _): _ | null {
    borrowed;
  }
  export function gtk_widget_set_visible(in widget: _, visible: _): _;
}
```

- `share` names the function that takes another reference. Z calls it for
  each copy.
- `deinit` names the release. Z calls it when an owner is dropped.
- `claim` is optional. It names the function that takes a new object no one
  owns yet, as `g_object_ref_sink` does. GTK calls such an object floating.
- Each takes one pointer, either the handle's own C type or an untyped
  `void *` such as GLib's `gpointer`. A result is ignored.

C does not say whether a result carries a reference for the caller, so every
result of a shared type declares it:

| Result fact | C convention | Z behavior |
| --- | --- | --- |
| `owned;` | The caller owns a reference ("transfer full") | Z adopts it |
| `borrowed;` | Another owner holds the reference ("transfer none"), as a getter's result does | Z takes its own with `share` |
| `unclaimed;` | A new object whose one reference is for whoever takes it first, as a GTK widget constructor's result is ("transfer none" and floating) | Z takes it with the type's `claim`, which the type must name |

A getter can return an object that is still unclaimed. That object is for its
container to take, so the getter's result is `borrowed;`.

A shared result without one of them is an error, and so is `deinit` on the
result, since the type names the release. An `in` parameter borrows the
handle for the call without taking a reference. A C struct that holds a shared
type by value, as an object holds its parent, hides that field.

A shared type accepts only `share`, `claim`, `deinit`, and `@thread(main)`. A
shared handle cannot yet be produced through an `out` parameter or held in an
async function's frame.

## Handles that extend another

Many C libraries have one kind of object inside another: every `GtkButton` is
a `GtkWidget`, every `uv_tcp_t` a `uv_handle_t`. C has only casts for this. A declaration states it, and says
how to ask an object what it is:

```zs
declare module "gtk/gtk.h" {
  export type GtkWidget {
    share g_object_ref;
    claim g_object_ref_sink;
    deinit g_object_unref;
  }
  export type GtkButton extends GtkWidget {
    when g_type_check_instance_is_a(this, gtk_button_get_type());
  }
  export function gtk_button_new(): GtkButton {
    unclaimed;
  }
}
```

A `GtkButton` then goes wherever a `GtkWidget` is wanted. The other way is
always a question to the object, asked with `instanceof`:

```zs
if (child instanceof gtk.GtkButton) {
  gtk.gtk_button_set_label(child, "Save");
}
```

- The parent is a handle: a type with `share`, or one whose functions declare
  how it is freed. A typedef of an untyped pointer, such as
  `typedef const void *VendorObject;`, can be one too. The child is freed,
  shared, and claimed the same way, and runs on the same thread, so its block
  states none of that.
- The test after `when` is a call of the header's functions, or two values
  compared with `==`. It may use `this`, the header's integer and enum
  constants, and nothing else. `uv_handle_get_type(this) == UV_TCP` is a test.
- Null is never any type, so `instanceof` also proves that a nullable handle
  is there.
- A type with no `when` can still go up to its parent. Nothing can go down to
  it, because Z has no way to ask.
- When C shows a type's struct and it starts with a different struct than the
  parent's, the declaration is an error.

A function's result may name a type that extends the one in the header, as
`gtk_button_new` does above. So may a callback's `type` line. Z asks each
object that arrives, and stops the program with the function's name when the
answer is no. A result's type must have a `when` test. A callback's may leave
it out, and is then trusted.

## Ordinary byte buffers

A native pointer and its adjacent length are one logical value in safe Z:

```c
int vendor_hash(const unsigned char *data, size_t length);
```

```z
declare module "vendor.h" {
  export function vendor_hash(in data: _, length: _): _ {
    project input: Slice<u8> {
      data data;
      length length;
    }
  }
}
```

The resulting Z signature is:

```z
vendor_hash(input: Slice<u8>): i32
```

`input` is the Z-visible projected parameter name. The inner `data` and
`length` facts name ABI parameters from the header. A spelling such as
`data data;` is therefore intentional: the first word is the `.zd` fact and the
second is the C parameter. Naming the projection keeps multiple ordinary
projections distinct and gives callback adapters an unambiguous value such as
`bytes.length`.

The current callback tier is narrower: one callback may declare one named byte
projection, although its length expression may multiply several native
`size_t` factors. Multiple named projections and other element types remain
future contract extensions.

Callers pass stored fixed arrays, `Array<u8>`, or existing `Slice<u8>` values
without spelling `in`; a slice is intrinsically borrowed. The declaration's
`in data` describes the native pointer contract. The length disappears from the
safe call and is derived from the slice, which is made once. Nothing is copied:

```c
vendor_hash(input.data, input.length);
```

Writable native buffers reuse Z's ordinary capability vocabulary:

```z
export function vendor_fill(inout data: _, length: _): _ {
  project inout destination: Slice<u8> {
    data data;
    length length;
  }
}
```

The resulting `vendor_fill(inout destination: Slice<u8>)` requires mutable
stored Z storage and explicit `inout destination` at the call site. The pointer
may be to `char`, `signed char`, `unsigned char`, or `void`; a mutable
projection requires one that isn't `const`.

`in data: _` is a promise when the header leaves out `const`, as Windows'
`BCryptHashData(BCRYPT_HASH_HANDLE, PUCHAR, ULONG, ULONG)` does: it says that C
only reads the bytes. Z can't check it, and a wrong one lets C change bytes that
Z lent as read-only.

The length may be any C integer. Z checks a type narrower than 64 bits, such as
`int` or `DWORD`, at each call, and a slice with more bytes than the type can
say stops the program:

```text
Z runtime error: "input" given to vendor_hash has more bytes than its C length can say
```

Some functions take the length through a pointer: the caller puts the room in,
and C writes another number back. Write `out` for that parameter:

```z
declare module "sys/sysctl.h" {
  export function sysctlbyname(in name: _, inout old: _, out oldlenp: _, newp: null, newlen: _ { fixed 0; }): _ {
    project inout old: Slice<u8> { data old; length oldlenp; }
  }
}
```

```z
let bytes = Array<u8>();
let size;
sys.sysctlbyname("hw.model", inout bytes, out size, null);
bytes.appendRepeated(0, size);
const status = sys.sysctlbyname("hw.model", inout bytes, out size, null);
```

Z always gives C the slice's own length, and the caller gets the number that C
left there. What it means is up to the function: the bytes written, the bytes
needed, or the same length again. It may say more than the slice holds, so take
the used part with `bytes.slice(0, size)`, which checks it. The slice must be
`inout`. This is native-only.

An empty slice may give C a null pointer with a length of zero. Retained
pointers, other element types, multi-factor ordinary lengths, Objective-C
methods, and functions that also take a callback or variadic arguments remain
separate reviewed contracts.
Stage 0 accepts only `size_t` lengths, and requires `const` on what C reads.

## Why `fixed SQLITE_TRANSIENT` exists

SQLite declares:

```c
int sqlite3_bind_text(
  sqlite3_stmt *,
  int,
  const char *,
  int,
  void (*)(void *)
);
```

The fifth parameter controls the lifetime of the text bytes. Passing
`SQLITE_TRANSIENT` tells SQLite to copy them before the call returns. Z's
contract keeps the real five-parameter ABI while removing that unsafe policy
choice from every application call:

```z
declare module "sqlite3.h" {
  export function sqlite3_bind_text(
    in statement: _,
    index: _,
    in text: _,
    length: _,
    destructor: _ { fixed SQLITE_TRANSIENT; }
  ): void throws _ {
    success 0;
  }
}
```

`SQLITE_TRANSIENT` is not a plain integer macro; the header defines it as
`((sqlite3_destructor_type)-1)`. The foreign producer preserves that explicit
typedef cast, asks Clang for its canonical function-pointer type, and accepts
the `fixed` fact only when it matches the hidden parameter. The macro is used
verbatim in generated native code, but its function-pointer representation is
not introduced as a general safe Z value.

Z code supplies four arguments; this SQLite example uses `-1` for its
NUL-terminated `String` storage:

```z
try sqlite.sqlite3_bind_text(statement, 1, title, -1);
```

Generated native code still calls the exact C ABI:

```c
sqlite3_bind_text(statement, 1, title.data, -1, SQLITE_TRANSIENT);
```

`fixed` is therefore not a default Z value. It is a compiler-verified ABI
argument that disappears from the safe source surface. A decimal number does the
same for an argument the header gives no name, such as flags that must be 0:
`dwFlags: _ { fixed 0; }`.

## Native-language mapping

These are semantic mappings, not textual rewrites:

| Native shape | Typical `.zd` fact | Z surface |
| --- | --- | --- |
| C `const T *` input | `in value: _` | Read-only call borrow |
| C mutable `T *` input | `inout value: _` | Exclusive mutable call borrow |
| C `T **` output, or a typedef of one (Windows' `PHANDLE` shape) | `out value: _` plus optional `deinit` | Definitely initialized owned result |
| C number output (`int *`, `unsigned long *`, or a typedef of one) | `out value: _` | The integer type as wide as C's; a call that leaves a `long` or `long long` unwritten gives 0 |
| C opaque returned handle | Return `_ \| null { deinit close; }` | Nullable owned handle with deterministic cleanup |
| C reference-counted object (GObject) | `export type T { share ref; claim ref_sink; deinit unref; }` plus `owned;`, `borrowed;`, or `unclaimed;` results | Copyable owned handle: each copy takes a reference, each owner releases one |
| C object that starts with another (GTK widgets, libuv handles) | `export type Child extends Parent { when is_child(this); }` | The child goes where the parent is wanted; `value instanceof Child` asks the object |
| C type that Apple's headers mark as an object (`CFStringRef`, `CGColorRef`) | None; `owned;` or `borrowed;` on a result whose owner the header doesn't state | The Objective-C class it is bridged to, or a type of its own; ARC keeps it |
| C pointer typedef handle (`EventHotKeyRef`) | Return `_ \| null { deinit vendor_close; }` | The typedef names the Z handle; other spellings of the same C pointer type, including `T *` outputs, are the same handle |
| C borrowed opaque handle | Return `_ \| null { borrowed; }` | Exact header-derived pointer identity as a nullable local view; null-check and pass to `in`, but do not store, capture, return, consume, or lift into owned `Option` storage |
| C child pointer borrowed from a handle | Return `_ \| null { borrowed from owner; }` | Owner-provenanced nullable view; it may be forwarded as `Option<view T>`, while the owner remains immovable and live for every use |
| Pointer-bearing discriminated-union payload | `lifetime storage;`, an `export type` field `project ... { borrowed from storage; }`, and `invalidates storage;` on replacing calls | View-only native payload: safe fields plus the contracted borrowed text projection are readable without allocation; raw pointers and by-value use remain unavailable |
| C record carrying resource identity | `export type T { move; deinit release; }` plus `owned;`/`borrowed;` producer results and `in`/`inout`/`move` parameters | Exact native by-value ABI, unique-owner checking, reverse-order cleanup, and conservative borrowed non-escape |
| C integer or integer-backed enum status, or a typedef of one | `void throws _ { success N; }` or `success CONSTANT;` | `try`/`attempt` and `Result<void, E>`; enum failures preserve their native enum type |
| C variadic function selected by an enum option | Repeated contracts with `option: ENUM_MEMBER` and explicit trailing types | Closed, type-checked Z overloads that still lower to the original C call |
| C variadic `long` | Declaration-only `clong` | Target-width integer checking at the Z surface plus exact `long` ABI lowering |
| C sentinel/policy argument, or one that is always the same number | Parameter `{ fixed CONSTANT; }` or `{ fixed 0; }` | Argument omitted from the Z call |
| C handle that is a named `void *` (Windows' `HINTERNET`, `BCRYPT_ALG_HANDLE`) | Return `_ \| null { deinit close; }`, or `out handle: _ \| null { deinit close; }` | An owned handle named by the typedef. C takes any of them for any other; Z doesn't |
| UTF-16 text a C function reads (`LPCWSTR`, `PCWSTR`) | None needed, or `in text: _` | A `String` or `cstring`, converted for the length of the call |
| The same under a name that doesn't promise a zero at the end (`const wchar_t *`, `LPCWCH`) | `text: _`, which promises it | As above. Without a line, Z leaves the function out |
| C call-only callback | `in operation: _` plus callback/context pairing when needed | Nonescaping borrowed closure |
| C callback parameter that points to an opaque struct | Inferred from the callback's C signature; no `.zd` entry | Borrowed handle view for one invocation: `view T \| null`, or `view T` when Clang marks it `_Nonnull` (checked on entry) |
| C callback handle nullability | `type (in item: _, data: _) => _;` in the callback block: `_` non-null, `_ \| null` nullable | Native only: the header's arity and types, refined for nullability, or for a handle type that extends the header's (checked on entry when it has a `when` test) |
| C callback type erased to `void (*)(void)` (GLib's `GCallback`) | `type (in button: GtkButton, data: _) => gboolean;`, with the context named as in `context` | Native only: the stated signature, unchecked against the header, except that a handle type with a `when` test is checked on entry; the adapter is passed cast to the header's type |
| C release callback with more than the context (`GClosureNotify`) | `deinit destroy_data;` as usual | Extra parameters are accepted and ignored |
| C pointer to an opaque struct that takes NULL | `in context: _ \| null` | Native only: a borrowed handle or `null` |
| C function whose types depend on a string argument (`g_signal_connect_data`'s signal name) | One declaration per string, with the string as the parameter's type: `detailed_signal: "clicked"` | Native only: the call's string literal chooses the declaration it is checked against |
| C `void *` parameter that takes a known handle (`gpointer instance`) | `in instance: GtkButton`, or `GtkButton \| null` | Native only: a borrowed view of that handle, unchecked against the header |
| C escaping callback | `move operation: _` plus context and release, and `thread any` when C may use it from another thread | ARC-owned escaping Z closure, checked to stay on its thread; `thread any` instead adds atomic environment ownership, capture checking, and bounded active-runtime entry |
| C callback/context installed by separate options | `connection throws _` plus callback `type`, `context option`, `owner`, byte projection, and `thread caller` | `try` returns a move-only `native.Connection`; cleanup unregisters the callback before releasing its owner-tied closure |
| C++ `const T &` | `in value: _` | Borrowed value |
| C++ `T &` | `inout value: _` | Mutable borrowed value |
| C++ `T &&` | `move value: _` with value lifecycle contract | Consumed unique owner |
| C++ RAII value | `export type` with `copy` or `move`, and `deinit` | Deterministic Z-owned native storage |
| Objective-C object/method/property/protocol | Usually no `.zd` entry; use `in value: _` when a method's object parameter must explicitly borrow caller-owned Z storage | Clang supplies ARC identity, nullability, selectors, blocks, and protocol metadata directly; the contract can add a checked call-scoped object borrow |
| Concrete Objective-C object in a free C function | `in object: _` | Clang supplies the exact class and nullability; `.zd` supplies the explicit call-scoped borrow, with direct ARC-reference ABI lowering |
| Clang `swift_attr("@UIActor")` / `swift_attr("@MainActor")` | Imported automatically | Z treats the declaration as `@thread(main)` and enforces the same executor boundary |
| Swift `@MainActor` in a `z.json`-declared Swift target | Imported automatically from the emitted symbol graph | Generated Objective-C headers erase actor isolation; Z merges the toolchain graph with the header-derived declaration |
| Legacy native UI type or method without actor metadata | `.zd` `@thread(main)` fallback or reviewed shipped API notes | The affinity enters the same FIIR field as a compiler-derived fact |
| Objective-C/Swift static method with an escaping block | `export function Type.method(..., move completion: _)` plus `callback completion { thread ...; }` | Native block owns the Z closure under ARC; `.zd` supplies the thread guarantee absent from the header; without one, a closure that isn't safe to share is checked to stay on its thread |
| Objective-C/Swift exactly-once completion method | The escaping-block contract with `invoked once;` plus `async completion;` | Keeps the raw overload and synthesizes an infallible `async method(...): T`; zero callback values produce `void`, one scalar or non-null Objective-C object produces `T` |
| Objective-C/Swift value/error completion method | `async completion(value, error) { return value; throw error; }` | Names callback positions and synthesizes `async method(...): T throws E`, surfaced as `Task<T, E>` |

The current Objective-C method contract tier names an existing method by class
and base name; it does not redeclare or rename selectors. Parameter names
disambiguate the imported selector. An `in` object parameter supplies a checked
call-scoped borrow, which is useful when an owned Z `String` or Objective-C
reference must remain available after the native call. `out`, `inout`, and
non-object method parameters remain outside this tier. Block lifetime/thread facts may be refined,
`invoked once` identifies exact terminal delivery, and an `async` clause may
project that terminal escaping block into a Task.
The shorthand `async completion;` accepts zero callback values, one
cleanup-free scalar callback value, or one non-null Objective-C object. An
object result is retained by the generated task frame and released when that
owned result is consumed or the frame is destroyed. Nullable object results
remain on the raw callback overload until the async projection can model their
absence explicitly. A conventional Objective-C/Swift completion pair can
instead name its positions:

```z
async completion(value, error) {
  return value;
  throw error;
}
```

This produces `Task<T, E>` while preserving the raw callback-taking overload.
The first typed-error tier requires a static method, terminal callback
parameter, native and block `void` returns, a scalar or non-null Objective-C
success value, and a nullable Objective-C error reference. Ordinary
Objective-C calls still need no sidecar.

## Callback cardinality

Every `.zd` callback contract states its native invocation cardinality
explicitly:

```z
callback completion {
  thread any;
  invoked once;
}

callback visitor {
  context context;
  failure 1;
  invoked repeatedly;
}
```

`invoked once` means exactly one native invocation. It is required before an
Objective-C or Swift completion may synthesize a Z `Task`. The generated async
adapter atomically records its first completion and traps deterministically if
native code invokes it again, before completed task storage can be touched.
Because this is a trusted behavioral fact rather than a header property, a
vendor that never invokes the callback leaves the synthesized task pending
indefinitely unless a later contract supplies a native cancellation or terminal
completion hook.

Objective-C object parameters supplied by a `thread any` block remain local to
that native invocation. ARC keeps each argument alive while the callback runs;
ordinary Z capture, storage, and aggregate-shareability checks still prevent
the reference from escaping into unrelated cross-thread state. This permits
SDK completion handlers that explicitly deliver immutable result objects on a
background thread without treating every Objective-C class as globally
shareable. A block may hold an object from outside it when the class is marked
`NS_SWIFT_SENDABLE` or its `export type` entry has `thread { share; }`.

`invoked repeatedly` means zero or more invocations. Every owner-tied callback
connection requires it, but it is not connection-specific: a call-scoped
visitor or sorting callback can also be invoked repeatedly.

Native callbacks use their real ABI return type in Z. An ordinary return passes
that value directly to C. A callback contract may add `failure N;` or
`failure HEADER_CONSTANT;`, which permits a compatible Z function value to
declare `throws E`. If the callback throws, the generated adapter destroys the
`E` payload and returns the declared native failure value.

This is narrowing rather than silent loss: the richer Z payload cannot cross
the C callback ABI, but the failure fact does. A libcurl callback failure
becomes `CURLE_WRITE_ERROR` on `curl_easy_perform`; a SQLite-style visitor can
return nonzero to abort traversal. It is nevertheless the only Z `throw` whose
payload never reaches a Z handler, so code should treat it as an explicit ABI
boundary. In a callback declared `invoked repeatedly`, prefer a cleanup-free
error type on hot paths. Owned strings and other cleanup-bearing payloads remain
correct, but they are constructed and destroyed before control returns to C.

The `failure` fact is checked against the callback typedef's return type. An
outer `success CURLE_OK;` still describes the enclosing function's `CURLcode`
return; nested `failure CURL_WRITEFUNC_ERROR;` describes the callback's
`size_t` return. Placing either fact at the wrong nesting depth is rejected with
a diagnostic naming the relevant return channel.

## Trust boundary

Clang remains the ABI authority. The compiler checks `.zd` grammar and validates
ABI-visible claims—symbols, methods, parameter positions and names, callback
shape, record fields, native pointer shape, nullability, return types, and
capability compatibility—against Clang's
imported declaration graph. `.zd` can then narrow or classify that imported
surface, but a project author can still lie about behavioral facts that no
header expresses—for example, claiming that a vendor callback fires exactly
once, that a record return is owned rather than borrowed, or that a native
owner may be destroyed on another thread. Named lifetime relationships are in
this trusted category too: Clang can prove that a projected field is really a
compatible `const char *`, and the compiler can prove that every referenced
lifetime is declared, but only the library contract can say when those bytes
become invalid. A missing or false `invalidates lifetime;` fact can permit a
use-after-free. Such a false contract is the foreign equivalent of an unsafe
declaration.

C record aliases are matched by canonical Clang identity. A resource contract
on raylib's `Texture` therefore governs signatures spelled `Texture2D` or
`TextureCubemap`; conflicting alias contracts are rejected. Two header imports
that reach one C struct, enum, or handle name one type, so a value made through
one import passes to the other's functions. A record resource or handle stays
two types unless both contracts name the same `deinit`, `share`, and `claim`
functions. In the native compiler a header function's `in` parameter still
borrows a handle of either type for the call, since the call neither keeps nor
frees it:

```z
import video from "SDL3/SDL_video.h";   // SDL_CreateWindow { deinit SDL_DestroyWindow; }
import render from "SDL3/SDL_render.h"; // SDL_CreateRenderer(in window: _, ...)

const window = video.SDL_CreateWindow("Z", 800, 450, 0);
if (window == null) return 1;
const renderer = render.SDL_CreateRenderer(window, null); // borrowed for the call
```

Storing it, returning it, or passing it to `move` or to a Z function still needs
the one type that names its release. The borrow works the same when the header
shows the struct's fields, as C's `FILE` does on macOS.

A handle made inside the call's arguments, as in `pen_width(pen_open(3))`, is
released right after the call. Bind it to a `const` when C keeps the pointer, as
a renderer keeps its window: the `const` then lives to the end of its scope.

Resource types have no implicit ownership default, and an unclassified producer
or parameter is withheld from checked Z. A producer return cannot simultaneously
be a status projection and an `owned`/`borrowed` resource channel; status plus
an owned `out` parameter remains the supported two-channel form.

Ownership remains a behavioral contract rather than a property inferred from
layout. All-scalar records such as GPU texture IDs can be just as move-only as
pointer-bearing images. A future contract generator must therefore emit
unresolved ownership placeholders that fail compilation until a human reviews
them; it must never guess `owned` or `borrowed`.

Safe Z never constructs these records from literals. Supported scalar fields
are read-only, pointer-bearing fields are hidden, and mutation goes through a
contracted `inout` operation. `copy value` remains unavailable; a library copy
function may instead return a distinct `owned` result. The first borrowed tier
also rejects suspension and thread transfer in addition to ordinary storage
and capture. A contract can prove that cleanup has the correct C signature, but
cannot prove that arbitrary bytes are a valid resource or that an ownership
claim matches undocumented library behavior. APIs such as native aliases whose
cleanup differs from their canonical type therefore require particular review.

Reusable bindings should ship reviewed `.zd` metadata with the library or
toolchain. Z may also ship reviewed API notes for platform surfaces such as
AppKit when the public header does not uniformly encode its executor contract.
Application-local declarations are the explicit fallback for legacy and
project-specific APIs, not intended as one handwritten sidecar per system
header.

## Paired callback connections

Some C APIs, including libcurl, install a function pointer and its opaque
context in separate calls even though the two values form one logical
registration. Z exposes that registration as one ownership-bearing value:

```z
const writer = try curl.curl_easy_setopt(
  easy,
  curl.CURLOPT_WRITEFUNCTION,
  move (bytes: Slice<u8>): usize => {
    console.log(`received ${bytes.length} bytes`);
    return bytes.length;
  }
);
```

The closure itself is moved because native code retains it after the call.
`bytes` does not use `in`: `Slice<u8>` is intrinsically a borrowed,
non-escaping view and its two-word value is passed directly to the Z closure.
The connection's scope determines when Z unregisters the native callback and
releases the closure environment:

```z
{
  const writer = try installWriter(easy);
  try perform(easy);
} // writer disconnects here

// easy may move or deinitialize again here
```

Discarding the result is rejected. Moving or explicitly cleaning up `easy`
while `writer` is live is also rejected. This converts a native lifetime
convention that is normally maintained by comments into a checked Z ownership
relationship. Connection cleanup is synchronous and cannot throw; if the
native API unexpectedly rejects callback removal, Z terminates rather than
release a closure that native code may still call.
