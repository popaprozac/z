# Interop Model

The language's primary interop syntax is intentionally ordinary:

```z
import sqlite from "sqlite3.h";
```

The module name provides a Z namespace while generated native calls remain
direct:

```z
sqlite.sqlite3_libversion();
```

The compiler parses supported headers with Clang and represents declarations,
layouts, safely modeled macros, overloads, calling conventions, availability,
and source locations in a cached foreign module. Unsupported shapes remain
explicit and fail closed rather than relying on a generated-call error as the
first type check.

The reverse direction has a separate accepted design:
an `@abi(c)` function deliberately publishes a Z implementation through a stable
C ABI, generated header, and native library artifact. That syntax is not
executable yet; its scalar-first boundary and ownership growth path are recorded
in [the C export design](c-exports.md).

Headers do not reliably encode ownership or asynchronous callback contracts.
Packages can therefore ship adjacent `.zd` declarations without modifying
upstream headers.
The toolchain producer first records raw native declarations; a separate
normalizer applies API-note facts and emits the FIIR used by the compiler and
editor. Disjoint metadata sources compose, while malformed, unmatched, or
contradictory safety contracts fail with `Z0801`. API-note edits participate in
the importer cache key, so language-server analysis does not retain stale
ownership contracts. Unannotated declarations remain visible, but operations
whose safety cannot be established retain an explicit unsupported type rather
than gaining a guessed Z signature.

Native declaration locations and availability survive the same normalization
boundary. Go-to-definition opens project headers, SDK interfaces, and generated
Swift compatibility headers. Explicitly unavailable declarations fail at the Z
use site with `Z0802` and a related native location. When `z.json` explicitly
supplies `target.platform` and `target.minimumVersion`, introduced and obsoleted
versions also produce `Z0802`, while applicable deprecations produce the
nonfatal `Z0804` warning. The same minimum reaches Clang header import, generated
native compilation, and local Swift compilation. With no explicit target, the
bootstrap preserves version metadata but does not invent a deployment target.
`if available (AppKit.NSGlassEffectView)` allows newer declarations in its block
and asks the system at run time (native-only; see the language reference).

The Clang producer also runs the preprocessor in declaration-preserving mode for
the requested header. Active object-like integer-literal macros defined directly
by that header become typed constants:

```z
import sqlite from "sqlite3.h";
import { SQLITE_DONE as done } from "sqlite3.h";

const row: i32 = sqlite.SQLITE_ROW;
if (status == done) { ... }
```

Their Z type follows the target's C integer-literal rules, generated source uses
`SQLITE_ROW` or `SQLITE_DONE` directly, and editor definitions return to the
`#define`. This tier intentionally excludes function-like macros, string
macros, aliases, and general expressions. Those require separate decisions
about evaluation, safety, and whether they should appear as constants,
functions, or `comptime` facilities.

C++ namespace paths also survive normalization. A uniquely named function can
use its short module alias, while the native hierarchy is available explicitly:

```z
import cpp from "cpp_math.hpp";

const moved = cpp.zcpp.translate(origin, 1, -1);
const point: cpp.zcpp.Point = cpp.zcpp.Point({ x: 20, y: 22 });
const answer = cpp.scale(6, 7); // unique short alias; selects the i32 overload
```

A native C++ namespace can be selected and locally aliased without flattening
its members:

```z
import { zcpp as math, alpha as left } from "cpp_math.hpp";

const point = math.Point({ x: 20, y: 22 });
const moved = math.translate(point, 1, -1);
```

This is a compile-time name binding. Calls still lower directly to
`zcpp::translate`, with no namespace wrapper or dispatch cost.

Functions and named types follow the same rule: if two namespaces export the
same leaf name, Z omits the short alias and requires the qualified path. Every
overload retains its own full contract and source location. A call chooses
among them by the [rules for Z overloads](language-reference.md#overloading),
comparing one argument at a time, with two differences: the type the result
must have doesn't count, as in C++, and a function with a fixed parameter count
beats a variadic one. `Z0803` reports calls for which no candidate is viable or
more than one best candidate remains, with a note for each; declaration order
is never a tiebreaker. The generated call gives each integer argument the
parameter's exact C++ type, so C++ runs the overload Z chose even where one Z
type stands for several, as `i64` does for `long` and `long long`.
The standard library's integer names, such as `std::int8_t` and `std::size_t`,
mean the same as the C names without `std::`.

Opaque C++ values can carry an adjacent lifecycle contract without repeating
their native layout:

```z
declare module "library.hpp" {
  export type zcpp.ManagedValue {
    copy;
    deinit;
  }
}
```

`type` refers to the existing Clang declaration. `copy`, `move`, and `deinit`
are capabilities rather than function calls; omission denies a capability, and
`.zd` cannot grant an operation Clang cannot prove. `copy + deinit` uses direct
C++ copy construction and assignment. `move + deinit` is single-owner storage:
Z diagnoses use after transfer and C++ receives `std::move` at owned bindings,
calls, and aggregate construction. Native lexical destruction handles both the
destination and the valid moved-from source storage; no wrapper allocation or
Z destructor dispatch is added.

Native ownership does not imply cross-thread safety. An adjacent declaration
must state that separately:

```z
declare module "library.hpp" {
  export type zcpp.UniqueValue {
    move;
    deinit;
    thread {
      transfer;
      deinit;
    }
  }
}
```

The outer `move` and `deinit` describe ordinary value lifetime. Inside
`thread`, `transfer` says one unique owner may move to another thread and
`deinit` says its destruction is safe there. The same block may follow the
`deinit close;` result contract of an owned C handle producer. These are trusted
native facts: Z verifies their shape and enforces them, but cannot prove a
vendor library's thread guarantees from its ABI. The first executable tier
requires both facts and supports move-only C++ RAII values plus owned C handles.
`share` inside `thread` says any thread may use the object at the same time. On
an Objective-C class it lets a `thread any` block hold one; for other types it
is reserved and parsed, and it is rejected at `thread.spawn`. A type-level `share` (Shared
handles in `docs/z-declarations.md`) counts references on one thread.

The move-only tier covers direct synchronous locals, owned parameters and
returns, whole Z value structs, dynamic arrays, named enum payloads, and
compiler-provided `Option<T>`/`Result<T, E>` payloads. A direct native value or
whole Z value aggregate containing one may also survive an async suspension.
Its task frame uses aligned raw storage, placement construction, a semantic live
flag, and deterministic cleanup. Transfer move-constructs the destination and
ends the moved-from C++ object's lifetime before releasing raw frame storage.
Infallible async functions may return these values; task results move through
`return`, `return await`, and a caller's awaited binding without default
construction or an extra wrapper allocation. Unclaimed completed results are
destroyed during cancellation. Fallible native tasks transfer through `try
await`; `attempt await` constructs a non-trivial Result in named or hidden frame
storage and match either borrows or consumes its active payload. Owned async
parameters use the same aligned storage: task creation move-constructs each
child-frame slot, and cancellation destroys it even before the child body is
polled. Immutable `in` native values and native-owning Z aggregates borrow stable
caller-frame storage through direct await. Child-task borrows require an explicit
async scope and prevent owner mutation or movement until every borrowing child
joins; no wrapper, retain, or copy is added. Direct-awaited and scope-bounded
child-task `inout` native values similarly use a mutable pointer into the suspended
caller frame; no native copy or move occurs, and the child does not destroy the
owner. An explicit consuming join releases the borrow before scope exit.
Cleanup-free `out` values can use the same direct-await storage path;
ownership-bearing and child-task output still need explicit live-storage handoff
lowering. ARC class fields and owned closure environments likewise remain
deferred.

C++ named-value references map onto the existing Z capability model:

| C++ boundary | Z call shape | Effect |
| --- | --- | --- |
| `const T&` | `native.read(value)` | Call-scoped immutable borrow |
| `T&` | `native.update(inout value)` | Call-scoped mutable borrow; requires initialized `let` storage |
| move-only `T&&` | `native.consume(value)` | Ownership transfer; later source use is rejected |
| method `const &` | `value.read()` | Borrowed receiver |
| method `&` | `value.update()` | Mutable receiver; requires `let` |
| move-only method `&&` | `value.finish()` | Consuming receiver; later source use is rejected |

These calls lower directly to lvalue references or `std::move`; there is no
reference wrapper or dispatch layer. A C++ reference does not prove that native
code will avoid storing it, so the callee remains part of the trusted FFI
boundary. Returned references and capability-changing argument or receiver
overload sets are rejected until Z has explicit lifetime and overload-selection
designs.

Clang-proven public constructors plus static and instance methods on those values
are callable directly. A native value constructor uses `Type(args)` rather than
`new Type(args)`: `new` remains Z's signal for ARC-managed class identity, while
the C++ result is an ordinary owning value. Static methods use
`Type.method(args)`. Const instance methods borrow (`in`) the receiver, while
non-const methods require a mutable, addressable (`inout`) Z owner. All overloads
retain their native signatures, source definitions, and availability metadata,
and lower as direct C++ calls without generated wrappers. Copy/move constructors
remain ownership operations rather than an overloaded source-level constructor
surface. Reference returns, copyable rvalue references, conversions, and
templates are not yet part of this slice.

Swift-generated C++ value interfaces feed the same FIIR path. Z currently calls
generated static factories and const or mutable scalar instance methods directly;
the receiver rules and cost model are identical to the C++ rows above. This
proves behavior on a Swift-owned value, but does not yet infer Swift property
syntax or cover generics, protocols, errors, async, or package products. A
generated `swift::String` return can initialize an explicit Z `String`, producing
a fresh length-aware UTF-8 copy. Swift `String` parameters remain unsupported
until the generated boundary can accept an explicit byte length rather than a
null-terminated input.

Swift associated-value enums use the same owned-value path. Their generated C++
case objects are imported as namespaced factories, so
`Swift.LoadState.ready(42)` constructs the Swift value directly and ordinary Z
copy/cleanup rules govern the generated wrapper. The importer recognizes this
shape only in Swift-generated compatibility headers; it does not reinterpret
arbitrary C++ callable objects as static methods.

The FIIR thread contract is producer-neutral. A future direct Swift importer can
map Swift `Sendable`, consuming/noncopyable ownership, and actor isolation into
the same transfer/share/destruction facts rather than treating generated C++
movability as proof. Swift 6.2's generated C++ interface currently marks both
noncopyable values and Swift `async` functions unavailable; a regression fixture
records that toolchain gate. Public generated interfaces and compiler-generated
Swift bridge targets remain the default paths. Direct Swift ABI lowering is a
reserved escalation path if real application pressure makes full compatibility
urgent; taking it would require an explicit stability and maintenance decision
around resilient layouts, value witnesses, async calls, actors, and runtime
versions rather than quietly treating private ABI as ordinary FIIR.

## Cost model

Z's target is **no interop tax beyond the semantics requested at the
boundary**, not a claim that every bridge operation is free:

| Boundary shape | Intended/generated cost |
| --- | --- |
| C scalar or function call | Native ABI call; no wrapper or allocation |
| C record by value or scoped borrow | Native layout and calling convention; no wrapper allocation |
| Objective-C method or property | Ordinary `objc_msgSend`-family dispatch under Clang ARC |
| Field-free native Objective-C subclass | One native object allocation and native ARC; no Z wrapper in either compiler. Generated entries check main-thread execution, and construction checks the initializer result |
| `objc.connect` target/action bridge | One ARC connection allocation, indirect closure call, and an owned environment allocation only when the closure captures; the connection retains the native control |
| `objc.pool` lexical temporary scope | Native autorelease-pool push/pop only; no Z wrapper or heap allocation |
| Z-defined Objective-C protocol conformance | One ARC adapter allocation per distinct bound Z controller; selector dispatch forwards directly to generated Z method functions |
| `objc.bind` weak protocol properties | One ARC binding token plus adapter array; retains the native object, adapters, and Z controllers for the token lifetime |
| `objc.adapt<P>` retained/stored protocol slot | One generated ARC adapter; its native value is direct `id<P>` and it retains the Z controller |
| `objc.register` method registration | One ARC registration token plus one protocol adapter; retains the receiver and Z controller, calls the native add method once, and calls its checked remove method once during cleanup |
| Plain C++/Swift-C++ value or method | Native construction, copy, destruction, and member-call rules; no Z wrapper dispatch |
| Non-capturing call-only callback | Function pointer or small adapter indirection; no environment allocation |
| Escaping capturing closure / Objective-C block | Owned closure environment plus a native lifetime adapter, retains/releases, and indirect invocation |
| `String` / `NSString` ownership bridge | Deliberate allocation and byte copy so neither runtime borrows unstable storage |
| Swift `String` return to explicit Z `String` | Swift overlay traversal plus one owned allocation and exact byte copy; embedded NUL preserved |
| Logging an `NSString` | Reads its UTF-8 bytes for the duration of the console call; no Z `String` allocation |
| Z ARC class reference | Retain/release traffic; proven cross-thread shareable or affine classes use atomic strong counts, while ordinary thread-local classes avoid atomic traffic. ORC/cycle collection remains later work |

An explicit foreign contract is an ambient module declaration, written in a Z
declaration file beside the header (`vendor.h.zd` for `vendor.h`):

```z
declare module "vendor.h" {
  export function vendor_version(): i32;
}
```

`declare` describes a surface implemented elsewhere; it does not itself bind a
local name. Ordinary namespace or selective `import` syntax consumes the module.
For an available header, the declaration augments the raw Clang interface and
must agree with every verifiable ABI fact. A future binary-only declaration may
carry explicit ABI and library metadata. Supplying a declaration is distinct
from accepting an unverified memory-safety obligation: unsafe functions and raw
operations still require a separate `unsafe` boundary. Adjacent
`<header>.zd` Z declaration files and built-in toolchain contracts feed the
same normalizer and FIIR. `.zd` is the sole project-authored foreign contract
format: a `.zs` source file does not accept `declare module`. An empty `.zd`
is not required: declarations and plain
value-ABI functions derived safely from the real header remain visible, while
a C function requiring pointer, ownership, error, or other semantic facts is
rejected when source attempts to use it.

`unsafe { ... }` is the middle trust tier. It remains ordinary Z source, but
permits a local unverified interpretation of native pointer data:

```z
unsafe {
  const version: cstring = native.version();
  const handle = native.open();
  if (handle == null) return 1;
  native.close(handle);
}

const observed = unsafe {
  const handle = native.open();
  if (handle == null) return -1;
  const value = native.read(handle);
  native.close(handle);
  select value;
};

let event;
native.poll(out event);
const eventType = unsafe {
  select event.type;
};
```

The annotation on `version` asserts that the native character pointer is
readable NUL-terminated text. An unsupported pointer without a compatible
context becomes an opaque scope-local identity. It may compare with null and
pass only to a native parameter with the exact same normalized pointer
spelling. It has no members, indexing, dereference, arithmetic, ownership, or
implicit cleanup, cannot pass through an ordinary Z function, and cannot leave
the block. Exact matching native calls remain available, while
`String.from(value)` is the explicit owned-copy boundary for an asserted
`cstring`. This first tier rejects
nesting, async functions, suspension, generators, and closure construction. It also
rejects unsupported by-value layouts rather than exposing generated C names.

A C struct is built like a Z struct, with every field named. That includes one
that C names by its `typedef` alone, as in `typedef struct { … } Name;`, which is
native-only. Two lines in its
`.zd` type say what a header can't: which field holds the struct's own size,
and that the library takes zero for a field nobody set.

```z
declare module "dwmapi.h" {
  export type DWM_TIMING_INFO {
    size cbSize;
    zero;
  }
}
```

```z
let info = dwm.DWM_TIMING_INFO();
try dwm.DwmGetCompositionTimingInfo(null, inout info);
```

Z writes `cbSize` itself, so a program can read that field but not set it. With
`zero;` a literal names only the fields it needs, as in
`Panel({ width: 4, height: 5 })`, and C sets the others to zero. This also holds
for fields that Z has no type for, such as a pointer or an array. Without
`zero;`, a struct with such a field is view-only. Z never shows them, but a copy
of the struct copies them, as in C. A struct inside this one that is left out is
all zero, its own size field too, so name it if the library reads that size.
Use `inout`, not `out`, for a function that reads the size: `out` hands it
storage that nothing has written yet.

Imported C unions have ABI-preserving native storage and may be initialized
through a checked `.zd` `out Union*` contract. A reusable `discriminant` type
contract can map header constants to payloadless variants or cleanup-free
struct members. `match (in event)` then emits a direct native switch and binds
non-escaping views into the active member without allocation or payload
copying. Pointer-bearing members are view-only: safe scalar/enum fields remain
visible, while raw pointer fields are hidden. A `.zd` type-field `project` may
expose a compatible `const char *` as `view cstring [| null]`, with
`borrowed from lifetime;` provenance and explicit `invalidates lifetime;`
effects on calls that replace the runtime-owned storage. A required fallback
preserves unlisted tag values. Where no discriminant contract exists, reading
a member remains a local proof obligation: after checking the native API's
discriminator, `unsafe` may copy a supported scalar or enum member.

Top-level header-defined `static const` scalar values join enum cases and
supported object-like macros as typed native constants. Z preserves the
symbolic spelling in generated source and uses Clang's typedef/underlying type
evidence rather than substituting an integer literal. Namespace-qualified C++
constant variables remain a future extension of nested foreign lookup.

An `extern const` number is a typed constant as well, such as AppKit's
`NSFontWeightBold`: the header gives its name and type, and the library holds
its value. The program reads it while it runs, so it can't initialize a module
constant or be the tag of a union's variant. A number without `const`, or with
`volatile`, may change and does not import. Neither does an `extern const`
struct, such as `CGRectZero`.

Members of an enum with no typedef, such as Carbon's
`enum { kVK_ANSI_J = 0x26 };`, a fixed `enum : uint16_t { ... }`, or a tagged
`enum Tag { ... }`, are typed native constants too. Each has the type Clang
gives it: `i32` for an ordinary member, the fixed type for a fixed enum
(`uint16_t`, which reads as `u16`), and `u32`, `i64`, or `u64` for a value too
large for `int`. Carbon's key codes are therefore `i32`, and a `u16` key code
compares as `u16(Carbon.kVK_ANSI_J) == keyCode`. Enums at file scope and, in
C, enums nested in records import; an enum declared inside a function body
does not. A member takes precedence over a same-named macro. In C++, Clang
types each member with its own enum, which has no Z name, so those members do
not import.

The expression form uses Z's ordinary value-block rule: `select` supplies the
unsafe expression's value, while `return` still exits the enclosing function.
Only a safe result may be selected. Representable scalars and independently
owned copies such as `String.from(borrowedCString)` may leave; asserted native
identity or borrowed native storage may not.

Unsafe code accepts the proof obligation locally; it does not turn off ordinary
Z ownership or type checking. Reusable ownership, nullability, cleanup,
callback, or threading facts still belong in `.zd`.

Pointer-bearing native records passed by value are not an unsafe-pointer
special case. Checked Z admits them only after `.zd` classifies the canonical
record as a move-only resource, names its C release function, and classifies
each producer as `owned` or `borrowed`. The bytes and calling convention remain
native. Uncontracted records remain rejected in checked and `unsafe` Z; a
one-off operation can still use `raw`.

Borrowed value-resource results are lexical and non-escaping in the first
tier. This closes double-cleanup without pretending Z knows a global runtime
lifetime such as raylib's window/graphics context. Future `lifetime` facts may
relax that wall by tying borrowed records to an explicit owner.

Raw native source is the final escape hatch when an API cannot be represented
as a Z call even with `.zd` facts. `@raw(c)`, `@raw(cpp)`, or `@raw(objc)` on
a top-level function makes its body native source, and its ordinary Z
signature is the boundary:

```z
@raw(c)
function nativeStatus(in input: i32, inout state: i32, out result: i32): i32 {
  *result = native_operation(*input, *state);
  return *result;
}

@raw(cpp)
function nativeCount(input: i32): i32 {
  return static_cast<int32_t>(input);
}
```

The function boundary makes native `return` local, gives the body only its
parameters, and preserves the caller's Z cleanup. `in`, `inout`, and `out`
parameters reach the body through pointers, and an `out` argument initializes
its mutable Z binding when the function returns. Tier 1 accepts only ABI-stable
scalars, `cstring`, and imported native types; `move` operands and Z-owned
representations are rejected.

Both compiler frontends retain the body verbatim and include the native
headers explicitly imported by that Z module, even when no ordinary checked Z
call references a header symbol. This is important for small ABI boundaries
whose macros, unions, or ownership-transfer operation cannot yet be expressed
as checked Z. The boundary remains private implementation code; no native
declaration becomes part of Z's safe type system merely because the raw body
can see it.

The editor embeds C, C++, or Objective-C grammar scopes inside the raw body and
keeps Z semantic tokens outside that range. This first editor tier colors
nested native blocks without pretending to provide native type evidence.
Clang-backed completion, hover, diagnostics, and definition lookup remain a
separate future layer.

`@raw(objc)` may be combined with `@thread(main)`. Async, throwing, generic, and
method raw bodies remain outside the first tier. Clang diagnostics are mapped
back to the raw source location. Until helpers move to separate translation
units, embedded identifiers are compared with the symbols this compilation
actually emits. A real generated symbol is rejected, while unrelated native
names such as zlib's `Z_OK`, `Z_FINISH`, and `Z_STREAM_END` remain usable.
Prefer header imports and `.zd`; raw code receives no Z safety proof inside the
body.

The first `.zd` slice augments Clang declarations without repeating their ABI
types. `_` means "use the header-derived type," while ordinary Z capabilities,
nullability, and `deinit` describe the missing safety facts:

```z
declare module "vendor.h" {
  export function vendor_open(path: _): _ | null {
    deinit vendor_close;
    thread {
      transfer;
      deinit;
    }
  }
  export function vendor_close(move handle: _): _;
  export function vendor_use(in handle: _): _;
  export function vendor_default(): _ | null {
    borrowed;
  }
  export function vendor_child(in owner: _): _ | null {
    borrowed from owner;
  }
  export function vendor_optional(in handle: _ | null): _;
  export function vendor_position(out x: _, out y: _): _;
  export function vendor_create(
    out handle: _ | null {
      deinit vendor_close;
    }
  ): void throws _ {
    success 0;
  }
}
```

For a native `float *` parameter, `in`, `inout`, or `out` asserts that the
pointer addresses one call-scoped scalar rather than an array. Clang continues
to supply the exact `f32` pointee type. `out` accepts uninitialized mutable
storage and makes it readable only after the native call returns; `inout`
requires an initialized mutable binding; `in` borrows one initialized stored
scalar. All three lower directly to the caller storage address.

The declaration is not a wrapper or implementation. `in`, `move`, and `| null`
retain their ordinary Z meanings. A function contract block is declarative,
not executable; associating `deinit vendor_close` with the result implies
ownership and deterministic release of each non-null value. Functions without
additional contracts end in `;`. The function names, parameter order, and
parameter names must match Clang's raw interface. The module specifier is
resolved relative to the declaration file, so one canonical header contract
works whether importing Z code reaches the header through a local,
parent-relative, or project-relative spelling. `.zd` facts conflict-check with
built-in toolchain facts. General explicit ABI types remain a later
declaration-file slice. A `borrowed;` result with one exact header-derived
opaque pointer identity becomes a nullable lexical view: it receives no
cleanup, may be narrowed and passed to `in`, and cannot escape into owned
storage. `borrowed from owner;` adds explicit provenance for a child pointer:
the named owner must be a non-null immutable `in` handle, the result may be
forwarded as `view T` or `Option<view T>`, and the owner cannot move or die
while that view remains live. A module-level `lifetime name;` instead represents
runtime-owned storage with no ordinary Z owner. A type-field projection can
borrow a compatible native character pointer from that identity, and
`invalidates name;` rejects replacement calls while the view remains live.
These named lifetimes are compile-time declaration facts, not source-level
lifetime parameters or runtime tokens. A function fact `invalidates owner;`
describes native referent
mutation that may end those child lifetimes without replacing the `T *` pointer
slot. Z rejects the call while an owner-tied view is live and permits it after
the view's last use; this is deliberately distinct from `inout`, whose native
boundary authorizes writable caller storage such as `T *` or `T **`. Three
other narrow semantic refinements are available now:
`parameter: null` exposes only the null value of an otherwise unsupported
native pointer parameter, while `view cstring | null` classifies a native
character-pointer result as nullable borrowed NUL-terminated text tied to the
function's single borrowed pointer input. A parameter-local `fixed NAME;`
contract keeps a real native ABI parameter in the declaration while omitting it
from the Z call surface and supplying that header constant during code generation:

Executor affinity is also producer-neutral FIIR metadata. Explicit Clang actor
attributes are imported automatically. A Swift-generated Objective-C header
does not preserve source `@MainActor`, so declared Swift targets additionally
emit a structured Swift symbol graph; Z maps its Objective-C runtime identities
back onto the Clang declarations before FIIR normalization. `.zd` supplies the
same fact for external or legacy surfaces whose toolchain metadata is
unavailable:

```z
declare module "LegacyUI.h" {
  @thread(main)
  export type LegacyWindow;
  @thread(main)
  export function LegacyWindow.refresh(): _;
}
```

An isolated native type makes construction, member access, calls, cleanup, and
containing Z aggregates main-affine. A function or method annotation isolates
only that operation. These checks compile away: generated code still performs
the original native call directly.

```z
declare module "sqlite3.h" {
  export function sqlite3_prepare_v2(
    in db: _, in zSql: _, nByte: _,
    out ppStmt: _ | null { deinit sqlite3_finalize; },
    pzTail: null
  ): void throws _ {
    success 0;
  }
  export function sqlite3_column_text(
    in pStmt: _, iCol: _
  ): view cstring | null;
  export function sqlite3_bind_text(
    in pStmt: _, i: _, in zData: _, nData: _,
    xDel: _ { fixed SQLITE_TRANSIENT; }
  ): _;
}
```

The null-only form emits the native null pointer and rejects every non-null Z
argument. A borrowed text result must be narrowed before `String.from` copies
it, cannot outlive its native owner, and prevents that owner from being moved
or finalized while the view is live. `fixed` accepts a header-defined
identifier, not an arbitrary expression; the parameter name and position still
must match Clang, and Z callers cannot override it. These are semantic safety contracts; the
header remains the ABI authority. Callback lifetime, context, release, and
explicit `thread caller` or `thread any` contracts are also supported now.

`void throws _` is the narrow status-code projection. It is valid only when
Clang proves an integer native return. Each `success N;` lists one successful
native status; every other value becomes the original integer error. No wrapper
function, heap exception, or ABI conversion is emitted. Z calls must acknowledge
the fallibility with `try` or `attempt`. When the same native call initializes
an owned `out` parameter, that output is marked live before the status is
propagated, so failure cleanup cannot leak a produced native owner. APIs such as
`sqlite3_step`, whose nonzero statuses are useful outcomes rather than ordinary
failures, remain raw integer calls.

Application authors should not normally write one `.zd` per import. The common
case remains header-only import. Platform metadata, package-shipped contracts,
Clang attributes, Apple API notes, and Windows SAL should populate the same
normalized facts. Project-local `.zd` is the deliberate fallback for legacy
APIs whose ownership or sentinel conventions are absent from their C types; it
is written once beside the native package rather than repeated by each source.

An `out` parameter contract may carry its own block when a native `T **`
function initializes an owned handle. `deinit vendor_close` then describes the
produced `T *`, not the pointer-to-pointer ABI parameter. At a call site,
`let handle;` is permitted only for this kind of typed `out` initialization:

```z
let handle;
try vendor.vendor_create(out handle);
if (handle == null) return 1;
vendor.vendor_use(handle);
// vendor_close(handle) is emitted on exit.
```

The same contract makes an opaque C typedef source-nameable through the import
namespace. If the produced native value is `VendorHandle *`, its non-null type
is `vendor.VendorHandle`; `vendor.VendorHandle | null` is the nullable form.
This permits persistent ownership without exposing raw pointer syntax:

```zs
class Client {
  private handle: vendor.VendorHandle;

  constructor() throws i32 {
    let handle;
    try vendor.vendor_create(out handle);
    if (handle == null) throw -1;
    this.handle = move handle;
  }
}
```

ARC teardown of `Client` invokes the handle's declared release operation.
Native pointer identity and ownership remain compiler facts behind the readable
type name.

The enclosing `declare module "vendor.h"` already establishes the native
authoring scope. No import is needed inside the `.zd` file to complete, hover,
or navigate `vendor_close`; imports are reserved for a future need to reuse Z
declaration abstractions across contract files.

The language server reads the same header while editing a `.zd` file. It can
complete native function and parameter names, filter result and out-parameter
`deinit` candidates by the produced native type, and show the native type
behind each `_` on hover. These are authored contracts with native context
rather than a second, manually synchronized copy of the header surface.

Imported nullable references use the same one-pointer representation as their
native ABI. A Z null check is an ordinary pointer comparison and narrows the
reference statically; the first reference specialization uses `T | null` in
source and does not allocate a tagged `Option` wrapper. The language model treats
this as niche-backed optionality. `Option.fromNullable` exposes that same value
through `some`/`none` matching. `Option<ObjC reference>` and
`Option<declared C handle>` remain one pointer, use `nil` or `NULL` as `none`,
and require neither a wrapper allocation nor a separate tag. A consuming match
transfers a declared handle's cleanup responsibility to the `some` binding; a
borrowed match leaves it with the Option. General `Option<T>` keeps its
tag-plus-payload representation when no safe niche is known.

The bootstrap `z run` path currently asks Clang for a debuggable native build
without an optimization flag. Its runtime measurements therefore validate
behavior, not Z's eventual optimized performance ceiling. Release profiles,
retain/release optimization, escape analysis, and generated-code benchmarking
remain compiler work.

The first callback tier uses `in` to state that the native function borrows a
callback only for the duration of the call:

```z
declare module "callbacks.h" {
  export function z_apply_i32(
    left: _,
    right: _,
    in callback: _
  ): _;
}
```

Clang supplies the function pointer's exact parameter and result ABI. The
contract supplies the fact the header omits: C does not retain the callback
after the call returns. The meaning is type-directed: `in` on a native pointer
is a read-only borrow, while `in` on a native callback is a call-scoped borrow.
Z can therefore pass a named function or explicitly typed non-capturing closure
directly with no allocation or wrapper. A callback without this contract remains
unsupported.

When the native API pairs a callback with a `void *` context parameter, the
function contract names that relationship:

```z
declare module "callbacks.h" {
  export function applyWithContext(
    value: _,
    context: _,
    in operation: _
  ): _ {
    callback operation {
      context context;
      invoked once;
    }
  }
}
```

The first name after `callback` is the native callback parameter; the name after
`context` is its paired native context parameter. Z infers the inner callback
position when the function-pointer signature contains exactly one `void *`.
Zero or multiple candidates are rejected rather than guessed. The context may
be at any position and may be spelled through a typedef that resolves to
`void *`, such as GLib's `gpointer`.

In the native compiler, the callback's other parameters may be scalars, enums
(with their Z enum type), `const char *` text, and pointers to opaque structs,
directly or through a typedef such as `CFRunLoopObserverRef`. A pointer arrives
as a borrowed handle view for one invocation, with the rules of a
`{ borrowed; }` result: null-check it and pass it to `in` parameters, but do not
store, capture, or return it. It is `view T | null` unless Clang marks the
parameter `_Nonnull`; then it is `view T`, and the adapter stops the program
with a runtime error if C passes NULL anyway. A pointer to a complete C record
is accepted only when another contract has already made that record a handle,
such as an owned or borrowed producer; other pointer shapes are rejected. The
generated adapter is declared with the header's own parameter spellings, so its
type is exactly the callback type. Stage 0 keeps the scalar-only tier. The generated
trampoline casts the native context back to the borrowed Z function value and
invokes its `call` entry with the owned environment. Since the lifetime is
call-only, the caller keeps the ARC owner alive and no native retain/release
protocol is invented.

A `type` line in the callback block lists every C parameter, the context
included, and refines the header's signature:

```zs
callback visit {
  context data;
  invoked once;
  type (in item: _, data: _) => _;
}
```

`_` keeps the header's type; on a handle it also makes the handle non-null
(`view T`, checked on entry, as `_Nonnull` does), and `_ | null` keeps it
nullable even when Clang marks it `_Nonnull`. A handle is written `in`, a
value without a mode. The list must match the header's arity, and nullability
is the only refinement: anything else is an error.

A header that erases the callback type to `void (*)(void)`, as GLib's
`GCallback` does, cannot be checked against its real signature, so the `type`
line states it: the parameter named as the context is the `void *`, and every
other type is named, either a handle another declaration in the module uses,
a scalar, an enum, a scalar typedef such as `gboolean`, or `cstring`:

```zs
callback handler {
  context data;
  deinit destroy_data;
  thread caller;
  invoked repeatedly;
  type (in button: GtkButton, data: _) => gboolean;
}
```

The adapter has that signature and is passed cast to the header's type. The
claim is unchecked, like an Objective-C selector's signature, so it belongs in
reviewed `.zd` metadata. The exception is a handle type whose declaration has a
`when` test: the adapter asks the object, and stops the program if it is
something else. A release callback must return void and take one
`void *` context; other parameters, such as `GClosureNotify`'s `GClosure *`,
are accepted and ignored by an adapter with the header's exact signature.
Stage 0 does not apply a C callback's `type` line.

When the types depend on a string argument, as a GObject signal's handler
depends on the signal name, the `.zd` declares the function once per string,
with the string in place of the parameter's type:

```zs
export function g_signal_connect_data(in instance: GtkButton, detailed_signal: "clicked",
    move c_handler: _, data: _, destroy_data: _, connect_flags: _): _ {
  callback c_handler {
    context data;
    deinit destroy_data;
    thread caller;
    invoked repeatedly;
    type (in button: GtkButton, data: _) => void;
  }
}
```

A call passes one of the declared strings as a literal, and that literal
chooses the declaration whose types the call is checked against:
`native.g_signal_connect_data(button, "clicked", move (button) => { ... }, 0)`.
Every declaration of the function names its string at the same C text
parameter, no two name the same string, and a call that passes another string,
or a string that is not a literal, is an error listing the declared ones. A
handle type written for an `in` parameter, as `in instance: GtkButton` above,
types a `void *` parameter, such as GObject's `gpointer` instance, as that
handle; the handle must be one another declaration in the module uses. Like
an erased callback signature, both are unchecked claims about the C library.
Stage 0 does not apply either.

A closure written at the call may capture by borrow, an `inout` parameter or a
local it assigns included. The call-only lifetime is the proof that the borrow
ends with the call, the same proof a Z callee's body gives for a non-escaping
callback parameter. C may invoke the callback as often as the contract's
cardinality allows, and the callback may call back into C through the same
borrow. Cost: no allocation and no reference counting; C receives the address
of the function value in the caller's frame. The native compiler runs this for a
closure written at the call without `move` and for a stored function value. For a
named function, store it in a `const` first. A `move` closure written at the call
is Stage 0 only for now.

The first escaping tier requires the C API to accept a destroy callback and
declares the full ownership relationship in the same block:

```z
declare module "callbacks.h" {
  export function retainOperation(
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
}
```

`move` is type-directed here: for a native callback it means the API retains an
owned callback adapter beyond the call. `deinit` names the native release
parameter and `thread caller` limits invocation and release to the registering
thread; it is also what a C callback without a `thread` line means. Z retains the function value in a stable heap box and passes generated
callback and release thunks; the context and release parameters disappear from
the Z call surface. The local ARC function value can then leave scope while C
owns its retained reference. C must take ownership unconditionally, call release
exactly once after the final invocation, and never invoke the callback
afterward. Those requirements are a trusted foreign contract, just like pointer
ownership API notes.

The thread is not trusted. The box records the thread that registered the
closure, and the generated thunks compare it on every call and on release:

```text
Z runtime error: on_event called its handler from another thread, but its contract is `thread caller`
```

The program stops there instead of racing on the closure's state. The check
also runs in release builds, and for a closure lent to C only for the call. It
reads one thread-local number. A callback with no context parameter has nowhere
to keep the thread, so it is not checked; it cannot capture anything either.
Stage 0 requires the `thread` line and does not check it.

Since the callback stays on the registering thread, a closure written in a call
made from `@thread(main)` code may use `@thread(main)` functions and classes, as
a window procedure or a signal handler needs to:

```z
@thread(main)
function listen(): void {
  let counter = new Counter({ count: 0 });
  native.on_event(move (kind) => counter.add(kind));
}
```

So may a closure lent to a C function that calls it only during the call. A
closure stored in a variable first, or nested in the one passed, does not.

An API that may invoke or release the callback from arbitrary native threads
uses the stronger contract:

```z
callback operation {
  context context;
  deinit release;
  thread any;
  invoked repeatedly;
}
```

`thread any` conservatively permits overlapping invocations. Z therefore emits
atomic closure-environment ownership and accepts only captures proven safe for
concurrent read-only sharing. The first tier includes primitives, owned
immutable `String` snapshots, and deeply readonly Z ARC identity. Mutable or
borrowed captures, `Weak<T>`, views, slices, and native values without a
compatible sharing contract are rejected. Only `invoked once;` lets the closure
change a variable it captured, because one call can't overlap itself.

A callback whose native ABI returns a status can opt into typed Z failure:

```z
callback visitor {
  context context;
  failure 1;
  invoked repeatedly;
}
```

The Z function value retains the real native return type and may declare
`throws E`. An ordinary return passes directly to C. On `throw`, the adapter
destroys the `E` payload and returns native `1`. This narrows a richer Z error
into C's status channel: an enclosing native operation may surface the failure
fact, but the original payload never reaches a Z handler. For hot repeated
callbacks, cleanup-free error payloads avoid constructing owned data that the
ABI boundary must immediately destroy.

Generated Swift Objective-C headers expose escaping closures as ARC-owned
blocks, so they need neither an explicit context parameter nor a destroy
callback. A qualified `.zd` entry adds only the fact the header cannot prove:

```z
declare module "ZSwiftTaskScope-Swift.h" {
  export function ZSwiftBackgroundWorker.calculate(
    value: _,
    move completion: _
  ): _ {
    callback completion {
      thread any;
      invoked once;
    }

    async completion;
  }
}
```

A header doesn't say which threads call a block, and most blocks have no `.zd`
entry. Without a `thread` line, natively, Z decides from the closure:

- One that holds only values any thread may share, and uses no main-thread
  state, may be called from any thread.
- Any other belongs to the thread that made it. Z compares the thread on each
  call and stops the program on another one, in release builds too:

```text
Z runtime error: the closure given to NSURLSession.dataTaskWithURL was called on another thread than the one that gave it
```

A `thread caller;` line always asks for that check, and `thread any;` has Z
check the captures when the program is built, so nothing is left to stop. A
framework may let go of a block on any thread. When the closure was made on the
main thread, Z sends its cleanup back there; when it was made on another thread,
the program stops, as it does for a C callback. Several threads may call a
`thread any; invoked repeatedly;` block at once, so it can't change a captured
variable; keep the value in a `Mutex<T>`.

An Objective-C object counts as shared only when its class is marked
`NS_SWIFT_SENDABLE` in the header, as `NSURL`, `NSError` and `NSDate` are, or
when a `.zd` entry says so:

```z
declare module "UserNotifications/UserNotifications.h" {
  export type UNNotificationRequest { thread { share; } }
}
```

The mark covers the class that has it, not its subclasses. Apple leaves
`NSString`, `NSArray` and `NSData` unmarked, because each has a mutable
subclass; capture a Z `String` instead. Stage 0 has none of these rules.

The class, static selector, parameter names, and block ABI remain Clang-derived.
The callback contract makes a raw closure environment atomic and checks its
captures; the copied native block retains and releases that environment through
Objective-C ARC. For `thread any`, its generated invocation and deallocation
paths enter the active Z runtime captured at registration. A raw user callback
may therefore retrieve a synchronized `Once<T>` root, use `Mutex<T>`, and
submit joined work through `TaskScope`; direct main-isolated access remains a
compile-time error. `invoked once` separately promises exactly-one terminal
delivery, while `async completion;` requests the Task projection. The
synthesized completion block writes only its owned task frame and wakes that
task's executor; the raw callback overload remains available for user-authored
callback behavior. Z synthesizes
`async calculate(value: i32): i32`, usable with either `await` or `task`.

The projected task owns its callback frame until completion. Cancellation
without a native cancellation hook requests cancellation but still waits for
the callback before destroying that frame. A duplicate completion traps before
re-entering completed task storage. If native code never invokes a callback
declared `invoked once`, the task remains pending indefinitely; the declaration
is a trusted behavioral contract, not a fact Clang can prove. A value/error
completion names both callback positions explicitly:

```z
async completion(value, error) {
  return value;
  throw error;
}
```

When the nullable Objective-C error is non-null, the generated task completes
as `Task<T, E>` failure; otherwise it transfers the scalar value as success.
`try await` propagates the owned error and `attempt await` materializes
`Result<T, E>`. The first executable tier supports static methods, cleanup-free
scalar success values, and ARC-owned Objective-C errors. Instance methods,
ownership-bearing success values, and native cancellation hooks remain future
tiers.

An arbitrary-thread callback does not itself create an unowned root task.
Instead, the implemented `TaskScope` bridge owns callback-created operations,
rejects submissions that lose the race with close, and joins accepted work.
`async scope updates {}` exposes the same handle with lexical automatic close;
`new TaskScope()` exposes the manual API. A callback may place either a
synchronous nonthrowing operation or an explicitly async, nonthrowing root on
`thread.main`. The async form can await and own `thread.spawn` children; it
handles fallible work locally because submission returns a non-joining
`TaskControl`, not a result-bearing task. The control exposes the
accepted-versus-closing race and per-operation cancellation while the scope
keeps join ownership. Repeated callback APIs may later
synthesize an async sequence:

```z
const events = native.watchEvents();

try for await (const event of events) {
  await display(event); // a @thread(main) function
}
```

Such synthesis requires declaration facts for callback cardinality, completion,
errors, cancellation, buffering, and release. It is an intended destination,
not semantics inferred from an ordinary callback signature.

Objective-C APIs that return a separate observer token already use that native
token directly: an owned `move` block may persist across calls, Z keeps the
token, and source code explicitly unregisters it. Weak capture prevents the
block from strongly cycling back to ARC-managed application state. The AppKit
observer probe remains caller-thread/AppKit-executor work. The arbitrary-thread
C and Swift-block tiers now prove atomic ARC environment ownership,
conservative capture shareability, TaskScope-based main-executor delivery, and
exactly-once Swift/Objective-C callback-to-task synthesis, including nullable
Objective-C errors projected into owned `Task<T, E>` failures. Typed scope
errors, conditional C ownership transfer, instance block contracts,
ownership-bearing callback values, and native cancellation hooks still require
richer metadata.

### Objective-C errors and filled objects

Cocoa methods report failure through a last `NSError **` parameter, and return
`NO` or `nil`. Natively, Z reads such a method as one that throws, with no
`.zd` entry. The error parameter is gone, `BOOL` becomes `void`, and an object
that may be null becomes one that isn't:

```z
// + (nullable instancetype)stringWithContentsOfFile:encoding:error:
function load(in path: Foundation.NSString): Foundation.NSString throws Foundation.NSError {
  return try Foundation.NSString.stringWithContentsOfFile(path, encoding: 4);
}
```

The result alone decides whether the method failed, as Cocoa's rule says: a
method may write an error and still succeed. A method that fails without giving
an error throws an `NSError` of domain `z.objc` that names the method.

A C function that ends in a `CFErrorRef *` follows the same rules; see
[Native interop](language-reference.md#native-interop).

A method keeps its own result, and gives its error through an `out` argument,
when its result can't mean failure, such as an `NSInteger`, or when the header
marks it `NS_SWIFT_NOTHROW`. Any other pointer that a method fills with an
object is an `out` argument too. It takes a variable whose type allows null, or
the literal `null` where the header says that the pointer may be null. A method
that takes a C array of objects, or a pointer marked `__strong`, isn't available:

```z
let trashed: Foundation.NSURL | null = null;
try files.trashItemAtURL(url, resultingItemURL: out trashed);
try files.trashItemAtURL(other, resultingItemURL: null);
```

A `void *` that the header marks `nullable`, such as `contextInfo:`, takes only
the literal `null`. So does a `nullable` selector, which also takes one. Z has no
value for any other `void *`, nor for a `const void *`, and a method that takes
one isn't available:

```z
operation.runOperationModalForWindow(window, delegate: null, didRunSelector: null, contextInfo: null);
```

Two rules choose between methods that are called alike once the error is gone:

- A method that differs from another only by its error parameter replaces it, so
  `arrayWithContentsOfURL(url)` means `arrayWithContentsOfURL:error:`.
- A call without labels means the method whose selector has exactly those
  arguments. `data.writeToFile(path, true)` is `writeToFile:atomically:`, and
  `try data.writeToFile(path, options: 1)` is `writeToFile:options:error:`.

Z can call these methods, but a Z class can't override or implement one yet, nor
call its superclass's. Stage 0 has none of this.

## COM objects

The native compiler reads a COM interface from its C header alone. A `.zd` line
is needed only for [what the header can't say](#what-the-header-cant-say). An
interface is a struct whose one field, `lpVtbl`, points to a
table of functions that starts with `QueryInterface`, `AddRef` and `Release`.
The table's other functions are its methods:

```zs
import WebView2 from "WebView2.h";

function openStart(in web: WebView2.ICoreWebView2): String throws WebView2.HRESULT {
  try web.Navigate("https://zlang.dev");
  const settings = try web.get_Settings();
  try settings.put_IsStatusBarEnabled(false);
  return try web.get_Source();
}
```

- **Ownership.** An object is a shared handle: a copy calls `AddRef`, and an
  owner's end calls `Release`. Z owns each object a call gives, and lends each
  one it passes. The three counting functions can't be called from Z.
- **Failure.** A method that returns `HRESULT` throws a negative one. Z drops
  every other code, `S_FALSE` included.
- **Results.** The last parameter of such a method is its result when it points
  to storage the call fills in: a number, an enum, a struct, an object, or text.
  An object or a text that comes back as null after success throws `E_POINTER`
  (`-2147467261`), so neither is null in Z unless a `.zd` line says it may be.
- **Text.** An `LPCWSTR` parameter takes a `String`, converted to UTF-16 for the
  call. An `LPWSTR *` result becomes a `String`, and `CoTaskMemFree` frees C's
  copy.
- **Text with a length.** An `HSTRING`, the text of every Windows Runtime API,
  and a `BSTR` are a `String` as well: `try button.put_Text("Save")`. Z makes one
  for the call and drops it afterward, and drops each one that a call gives. A
  null one is an empty text, and a zero inside a text survives. Z calls
  `WindowsCreateString`, `WindowsGetStringRawBuffer` and `WindowsDeleteString`,
  or `SysAllocStringLen`, `SysStringLen` and `SysFreeString`, by those names. The
  header must declare them, and it may define its own. Outside COM's rules, in a
  function that doesn't return `HRESULT`, both types stay handles.
- **`BOOL`** is `boolean`.

A function that returns `HRESULT`, such as `CreateItemMoniker`, follows the same
rules, unless a `.zd` line describes it.

`instanceof` calls `QueryInterface`, for any interface whose `IID_` constant the
header declares. Inside the block the name is the object's answer, which may be
another pointer, with a reference that ends with the block:

```zs
if (web instanceof WebView2.ICoreWebView2_3) try web.TrySuspend((status, suspended) => {});
```

An interface extends the one whose whole table its own starts with, so an
`ICoreWebView2_3` passes wherever an `ICoreWebView2` is expected without a
check. A name holds one interface at a time: to use an object through two that
don't extend each other, give it a second name.

### Objects by interface

Many calls let the caller choose the interface of the object they give. In C
their last two parameters are a `REFIID` and a `void **`. In Z the interface is a
type argument, or the type that the result goes to, and both parameters are gone:

```zs
import shell from "shobjidl.h";

const inThisProcess: u32 = 1; // CLSCTX_INPROC_SERVER

const link = try shell.CoCreateInstance<shell.IShellLinkW>(shell.CLSID_ShellLink, null, inThisProcess);
const first: shell.IShellLinkW = try links.GetAt(0); // links is an IObjectArray
```

- **The object answers.** One that doesn't have the interface fails the call,
  with `E_NOINTERFACE` (`-2147467262`) where it follows COM's rules.
- **The type is an interface** whose `IID_` constant the header declares, as for
  `instanceof`. It can't be a type parameter of a Z function.
- **Ids are values.** An `extern const` `GUID`, or one of its typedefs such as
  `CLSID`, is a constant of the type `GUID`, also when an included header has it.
  It goes where a method, or a function that returns `HRESULT`, takes a
  `REFCLSID`, a `REFIID` or a `REFGUID`. A plain `const GUID *` may be an array,
  so a call that takes one is left out until a line says it is one.
- **Linking.** Windows keeps the values of its ids in the library `uuid`.

The `null` above needs [a line](#what-the-header-cant-say):

```zs
export function CoCreateInstance(rclsid: _, pUnkOuter: null, dwClsContext: _): _;
```

### Event handlers

An interface whose only method is `Invoke` is a handler. Where a method or a
function takes one, Z takes a closure and builds the object around it:

```zs
const token = try web.add_NavigationStarting((sender, args) => {
  const address = try args.get_Uri();
  if (address != "https://zlang.dev/") try args.put_Cancel(true);
});
try web.ExecuteScript("document.title", (status, title) => console.log(title));
try web.remove_NavigationStarting(token);
```

- **Lifetime.** The closure lives until the object lets go of the handler. A
  closure that captures the object it listens to keeps that object alive with
  itself. Use `sender` instead.
- **Failure.** An `HRESULT` that the closure throws goes back to the object that
  called it.
- **Objects** are lent for the call; `copy` one to keep it. One that follows a
  status, or that the header calls a plain `IUnknown`, may be missing and has
  the type `T | null`. Any other that comes as null stops the program. A `.zd`
  line for `Invoke` says which ones may be null.
- **Text** comes as a `String`. Null text comes as an empty one.
- **Threads.** Only the thread that gave the closure may call it or let go of
  it. Another one stops the program with the method's name.

### What the header can't say

Some facts about a call are only in its documentation. A `.zd` line states them
for one method, written `Interface.method`, or for a function:

```zs
declare module "WebView2.h" {
  // The result may be null: a request without a body has no content.
  export function ICoreWebView2WebResourceRequest.get_Content(): _ | null;

  // An argument may be null.
  export function ICoreWebView2Environment.CreateWebResourceResponse(
    in content: _ | null, statusCode: _, reasonPhrase: _, headers: _): _;

  // Nobody has to wait for the answer: `web.ExecuteScript("stop()", null)`.
  export function ICoreWebView2.ExecuteScript(javaScript: _, move handler: _ | null): _;

  // A `const D2D1_RECT_F *` is one struct, not an array.
  export function ID2D1RenderTarget.PushAxisAlignedClip(in clipRect: _, antialiasMode: _): _;

  // The code matters: the call returns it and throws nothing.
  export function IStream.Commit(grfCommitFlags: _): HRESULT;

  // Two outputs.
  export function ICoreWebView2HttpHeadersCollectionIterator.GetCurrentHeader(
    out name: _, out value: _): void throws _;
}
```

- **A line that leaves the output off** keeps the rules above. Its result is `_`,
  or `_ | null` for an object.
- **A line that names an output with `out`** describes the C function as it is.
  Every output is named, and the call returns the code. With `void throws _;` it
  throws a negative one instead.
- **A call that gives the interface you name** always has that object as its
  result, so its line leaves off the id and the pointer. It may name other
  outputs: `export function ICustomDestinationList.BeginList(out pcMinSlots: _): _;`
- **An output is filled even when the call fails:** a number is 0, a text is
  empty, and an object is null. So an object is written `out item: _ | null`.
- **Modes.** An object or a handle is `in`, a handler is `move`, and text, ids
  and numbers have no mode.
- **A handler that may be null** takes a closure or the literal `null`. A
  closure's type has no null, so a variable can't hold either one.
- **A struct that C reads through a `const` pointer** is `in`, and is lent for
  the call. Without a line the pointer may lead to an array, so Z leaves the call
  out.
- **A handle that the program must drop** has `deinit` on its output, as for any
  C function: `out thumbnail: _ | null { deinit CloseThumbnail; }`. Without it
  the handle is a view. Objects and text need none, for Z drops them.
- **Text** can't be null some of the time. `folder: null` passes null every
  time, and the caller writes `null` there.
- **A line for a handler's `Invoke`** says what the closure gets.
  `in sender: _ | null` may be null, and `in sender: _` never is: a null one
  stops the program.
- **A line holds for every interface that extends the one it names,** unless a
  nearer one has its own.

For a function, `: _` as the result of a line that lists every parameter gives
the code, as it does for any other C function. `void throws _;` follows COM's
rule:

```zs
export function CreateCoreWebView2EnvironmentWithOptions(
  browserExecutableFolder: null, userDataFolder: _,
  in environmentOptions: _ | null, move environmentCreatedHandler: _): void throws _;
```

What Z can't do yet:

- Z leaves out a method it can't call safely, and the rest of the interface
  stays usable. A call to one says which argument is the reason. That covers
  buffers of characters or bytes, `VARIANT`, and, without a line, more than one
  output.
- A header doesn't tell an array of numbers, structs or texts from a single one,
  and a line can't say that it is an array. Don't call a method whose last parameter is such an
  array: Z passes room for one.
- A handler can't be left out some of the time, or allow other threads.
- An object can't be sent to another thread, or held by an `async` function
  that waits.
- A program that also imports a C++ header has no COM methods, for the tables
  exist only in C.

## Direct Objective-C imports versus `std/objc`

For APIs that require a genuine native subclass, both compilers now have a bounded stateful
`@thread(main) class ... extends NativeClass` tier. `constructor` begins with a
checked designated `super.init...(...)`; explicit `override function ... as
"selector:"` bodies use native dispatch and ARC identity, not a protocol adapter.
See [native subclass construction and restrictions](objc-subclass-design.md).
Private scalar/plain-native-value, owned `String`, and strong imported Objective-C
reference fields (nullable or nonnullable), and `Weak<T>` / `Option<Weak<T>>`
fields targeting ordinary Z classes, plus source `deinit`
are supported with guarded access and automatic cleanup. Subclasses also support
synchronous Z-only instance methods without `as`, with ordinary public, `internal`,
and private visibility, including managed parameters/results such as `Weak<Observer>`
and `Option<Observer>`. Direct `this` method calls reuse the
active receiver loan; other receivers get their own access check. Helpers are
not selector-addressable, and constructor/deinit work remains inline. Subclasses
can coexist with async code, retaining native identity across supported
main-isolated suspension points without a Z wrapper. Broader resource storage,
escaping field loans, async overrides, and native-object thread transfer remain
unimplemented; ordinary header imports and protocol adaptation do not depend on
this new tier.

The [display-driven window probe](../examples/interop/objc/smooth-window/README.md)
combines private native state, a checked `objc.selector`, superclass reentry,
retargeting, and explicit display-link invalidation in one Z implementation.
AppKit's forward-declared `CADisplayLink` return gains its checked members when
the complete QuartzCore header is imported, without a return annotation or cast.
Both frontends compare selector object parameters by native class identity across
imports, preserving nullability and passing capabilities. Existing full interface
contracts are not merged or replaced by this forward-declaration completion.
The executable demo uses `NSApplication.run`, not a Foundation-only run-loop
pump. Its retained close observer stops/wakes that loop so Z cleanup runs after
the window closes. `objc.register` applies normal string bridging to native
registration arguments and retains their native values for teardown. Converting
an ordinary named Z `String` to `NSString` borrows the source while copying its
UTF-8 bytes; the source remains usable. An explicit `move` still consumes the
source, and its transferred Z buffer is released after the native copy is made.
Fresh call results, templates, and explicit `copy` temporaries likewise finish
their Z ownership at conversion. A String-valued conditional transfers its
selected result under ordinary Z ownership rules; the condition is evaluated
once, and conversion releases that result. This is a byte-copy boundary,
not zero-copy shared string storage.

The default Objective-C experience remains header-first. Importing AppKit is
enough for ordinary nominal types, class and instance methods, properties,
constants, nullability, ARC identity, and block parameters:

```z
import AppKit from "AppKit/AppKit.h";

const app = AppKit.NSApplication.sharedApplication;
const window = AppKit.NSWindow.alloc().initWithContentRect(
  AppKit.NSMakeRect(0.0, 0.0, 800.0, 600.0),
  styleMask: AppKit.NSWindowStyleMaskTitled,
  backing: AppKit.NSBackingStoreBuffered,
  defer: false,
);
window.title = "Z Notes";
```

Class and instance properties remain distinct even when they share a name:
`event.modifierFlags` reads that event's flags, while
`AppKit.NSEvent.modifierFlags` reads the class property. Inheritance preserves
both scopes, including when a subclass overrides only one of them.
Chaining through an object-returning class property does not make the import
namespace mutable storage: `AppKit.NSApplication.sharedApplication.windowsMenu`
is an instance property on the returned application. Assignment still requires
a writable native property; readonly and unknown properties are rejected.

Native enum equality uses native type identity, not an import alias spelling.
An enum-valued Objective-C property or a value returned from another Z module
can be compared with that enum's constants without a type annotation or cast.
Inferred flag-mask comparisons also produce `boolean` in the native frontend.
Distinct nominal enums do not become interchangeable with one another or with
plain integers.

Objective-C nominal identity follows the Clang runtime name, not the particular
header or Z namespace that surfaced it. If a vendor header and Foundation both
mention `NSString`, those declarations describe the same imported class and
cross the boundary without a wrapper or cast. A non-null Z `String` may satisfy
either `NSString * _Nonnull` or `NSString * _Nullable`; the latter accepts the
value but does not make the Z string nullable. In the reverse direction, a
nullable Objective-C result must be proven non-null before member access or
conversion to owned `String`, including through short-circuit guards:

```zs
const title: Foundation.NSString | null = window.title;
if (title != null && title.isEqualToString("Ready")) {
  const owned: String = title;
  publish(move owned);
}
```

Dynamic Objective-C `id` results are nameable as `objc.Object` (non-null) or
`objc.Object | null`, imported from `std/objc`. This names existing native ARC
identity, not a wrapper, raw pointer, or `NSObject` superclass assumption.
Erasure does not confer transferability or executor access, and ordinary Z
values are not implicitly boxed into it.

Dynamic Objective-C `id` results stay typed as Objective-C identity rather than
becoming a Z `any`. Use `instanceof` when a native API requires runtime class
inspection:

```zs
const body = message.body;
if (body instanceof Foundation.NSString) {
  const text: String = body;
  route(text);
}
```

The guard is one direct `isKindOfClass:` message, evaluates false for `nil`, and
gives the true branch the concrete imported class surface. Protocol conformance
tests and general Z-class reflection are separate future capabilities.

`std/objc` is the explicit bridge layer for runtime conventions that a header
cannot express as an ordinary typed call. Explicit temporary-object lifetime is
one such convention:

```zs
import objc from "std/objc";

const result = try objc.pool((): WorkResult throws WorkError => {
  return try performObjectiveCWork();
});
```

The closure is synchronous and non-escaping. Lowering emits one lexical
`@autoreleasepool`, with no pool object or heap allocation. Independently owned
and cleanup-free results may leave; borrowed views and Slices may not. If the
closure throws, the generated pool drains before its typed error propagates.
An async closure is rejected rather than holding native temporary lifetime
across suspension.

Another such convention is target/action: AppKit exposes a weak target object
plus a `SEL`, while Z source wants an owned closure with a clear lifetime.

```z
import objc from "std/objc";
import AppKit from "AppKit/AppKit.h";

const saveConnection = objc.connect(button, move () => {
  saveDocument();
});
```

`objc.connect` allocates one ARC-managed connection object, retains the native
control, and installs itself as the control's weak target. A capturing `move`
closure also owns its normal Z closure environment; non-capturing operations do
not allocate a separate environment. The generated connection binding uses
Objective-C precise lifetime, so it remains alive through the end of its Z
scope. On destruction it clears target/action if still installed, then releases
the closure and control. Source must keep the returned `objc.Connection` bound
for as long as callbacks are desired; discarding it is a compile error.

The Clang importer preserves Objective-C property ownership such as `weak`,
`strong`, `copy`, and `assign`. General escape analysis for arbitrary weak or
unsafe-unretained property assignments is still a future safety layer;
`objc.connect` closes the common target/action lifetime hole without requiring
implicit native associations or retain cycles.

Z-defined classes can implement imported Objective-C protocols. A method's
`as "selector:"` clause is checked against the Clang-imported requirement and
lowered into a generated `NSObject<Protocol>` adapter. The Z class itself
remains a Z ARC allocation; it is not silently changed into an Objective-C
class.

Contextually typed Z closures also preserve native class identity across
source-module imports. A callable alias declared with one Foundation/WebKit
namespace accepts explicit direct Objective-C parameter and return annotations
using another namespace for the same native class, including nullable returns.
The generated callable ABI uses the contextual spelling; no wrapper or cast is
introduced. Ownership modes, nullability, error effects, and executor contracts
remain checked, and distinct Z/native subclass identities are not erased.

When a protocol requirement receives `id<AnotherProtocol>`, Z preserves that
nominal capability instead of erasing it to `id`:

```zs
function start(
  in webView: WebKit.WKWebView,
  in task: WebKit.WKURLSchemeTask
): void as "webView:startURLSchemeTask:" {
  task.didFinish();
}
```

The editor scaffolds the qualified parameter and completes only methods from
the imported protocol. This first tier is a synchronous non-escaping borrow;
storing or returning `task`, or carrying it across suspension, is rejected.
The generated Objective-C receives the original object reference directly.

Received Objective-C blocks likewise preserve a callable surface:

```zs
function decidePolicyForNavigationAction(
  in webView: WebKit.WKWebView,
  in action: WebKit.WKNavigationAction,
  in decisionHandler: (policy: WebKit.WKNavigationActionPolicy) => void
): void as "webView:decidePolicyForNavigationAction:decisionHandler:" {
  decisionHandler(WebKit.WKNavigationActionPolicyAllow);
}
```

The block parameter must use `in`. The generated adapter invokes it through a
typed callable and owns one ARC block box. The native compiler runs a call made
before the method returns, and rejects an explicit copy of the callable, so the
borrowed block cannot escape. Stage 0 can copy it into owned storage.

The same bridge works in the other direction for imported completion-handler
parameters. A captured Z closure is boxed once under ARC, passed as the exact
Clang block ABI type, and releases its callable environment when the native
block dies:

```zs
webView.evaluateJavaScript(
  move source,
  completionHandler: move (value, error): void => {
    if (error != null) report(error);
  }
);
```

Nullable Objective-C callback values remain nullable imported references, so
ordinary narrowing applies inside the Z closure without an untyped bridge.

Byte storage crosses into Foundation with explicit copy semantics:

```zs
const bytes = Array<u8>(90, 32, 68, 97, 116, 97);
const data = Foundation.NSData.copy(bytes);
```

The parameter is `Slice<u8>`-compatible and call-scoped. The generated bridge
passes the existing pointer and exact length to `initWithBytes:length:` once;
Foundation performs the only byte copy and owns the resulting `NSData` under
ARC. The source remains independently owned by Z. A zero-copy transfer is not
an overload of this operation: it requires a later `take(move bytes)` contract
with an exact native cleanup handoff.

Compile-time assets have a stronger lifetime proof and therefore a distinct
zero-copy bridge:

```zs
import embed from "std/embed";

const icon = embed.bytes("./assets/icon.png");
const data = Foundation.NSData.borrow(icon);
```

`embed.bytes` emits immutable native static storage. Its nominal
`embed.StaticBytes` result is valid for the process lifetime, so
`NSData.borrow` may call `initWithBytesNoCopy:length:freeWhenDone:NO` without
escaping a Z allocation or inferring ownership transfer. The bridge rejects
ordinary Arrays and Slices; those continue to use `NSData.copy`.

Protocol properties such as `NSTableView.dataSource` and `.delegate` are
zeroing `weak`. `objc.bind(object, { property: controller })` installs generated
adapters and returns an owned `objc.Binding` token that keeps the native object,
adapters, and Z controllers alive. The current adapter rejects `assign` and
`unsafe_unretained` protocol storage because releasing its adapter could leave a
dangling native pointer. This closes the common delegate/data-source lifetime
seam without forcing ordinary Objective-C calls through `std/objc`.

Some frameworks register a retained protocol handler through an add method and
require a matching remove method rather than exposing a weak property. Use
`objc.register` to make that pair one deterministic lifetime:

```zs
const registration = objc.register({
  add: contentController.addScriptMessageHandler(handler, "zapp"),
  remove: contentController.removeScriptMessageHandlerForName("zapp"),
});
```

The add call executes immediately. The returned `objc.Registration` retains the
native receiver, generated protocol adapter, and Z controller. Its cleanup
invokes the checked remove call exactly once before releasing the adapter. The
token must be bound or stored, and a long-lived application root may own it as a
field. The first tier requires both calls to use the same stored receiver and
requires remove arguments to reuse stable add-time names or literals, so
teardown never re-evaluates user code. Method-parameter `id<Protocol>` evidence
selects and verifies the adapter; no cast or selector string is inferred.

When a native method accepts and stores `id<Protocol>` but exposes no weak
property or paired teardown call, use an owned standalone adapter:

```zs
const handler = new SchemeHandler({});
const adapter = objc.adapt<WebKit.WKURLSchemeHandler>(handler);
configuration.setURLSchemeHandler(adapter, forURLScheme: "zapp");
```

`objc.Adapter<P>` is a nominal ARC identity whose native representation is
exactly `id<P>`. The generated adapter retains the Z controller and may be
stored in a Z ARC field; direct imported Objective-C methods accept it only for
the exact protocol they declare. This closes the retained/stored protocol-slot
gap without guessing whether an arbitrary native API keeps its argument. The
first tier is conservatively main-executor-bound and allocates one generated
`NSObject` adapter, with no additional Z wrapper allocation.

Each generated protocol entry keeps a scoped strong native reference to that
adapter until the call returns, including local cleanup. A callback may therefore
unregister its own last native owner without destroying the executing Z receiver.
This is a native retain/release per entry, not another allocation or executor hop;
it does not extend the registration beyond the call or make an unowned native
pointer safe to invoke after teardown.

Use `Option<objc.Adapter<P>>` when a stored adapter is optional. `Option.none`
is inferred from its class field, and `Option.some(adapter)` preserves the
protocol type. Borrow it with `match (in owner.adapter)` before passing the
payload to a native call. Destroying the owning Z class releases its optional
adapter reference; the adapter releases its controller when its final native
reference is gone. Optional storage does not create another adapter.

An imported protocol existential such as `WebKit.WKURLSchemeTask` also widens
safely to an Objective-C method parameter typed as ordinary `id`; this is the
native `id<P>` to `id` conversion and emits no cast or wrapper. Free C functions
whose signatures contain concrete Objective-C objects may be refined by a
reviewed `.zd` declaration. Spell those call-scoped references with `in`; Z
verifies the exact imported class identity and passes the ARC reference without
a wrapper or pointer erasure. Protocol-qualified `id<Protocol>` parameters on
free C functions remain a separate future contract tier.

| Native surface | Ordinary header import | `std/objc` bridge |
| --- | --- | --- |
| `NSApplication.sharedApplication`, `NSWindow.alloc()`, methods/properties | Yes | No |
| Objective-C object nullability and `Option.fromNullable` | Yes | No |
| Typed block parameters and observer tokens | Yes | No |
| Target object plus selector pair | Header exposes the raw convention | `objc.connect` owns the control and closure, installs target/action, and returns an explicit lifetime token |
| Protocol/delegate synthesis | Protocol and weak property declarations remain visible | `implements`, `as "selector:"`, and `objc.bind` generate and own the native adapter |
| Retained protocol add/remove methods | Header exposes both calls and the `id<Protocol>` parameter | `objc.register` checks the pair, owns the receiver/adapter/controller, and unregisters during deterministic cleanup |
| Retained or stored `id<Protocol>` argument without paired teardown | Header exposes the exact protocol parameter | `objc.adapt<P>` returns a storable `objc.Adapter<P>` with direct `id<P>` representation and controller ownership |

This module is not a prerequisite for Objective-C interop and is not a generic
escape hatch for message sending. If Clang can import a declaration with enough
type and lifetime information, Z should continue to call it directly.
