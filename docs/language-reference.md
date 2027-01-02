# Z language reference

This document summarizes the accepted source-language semantics of Z. It is
about what Z code means. For rationale and unresolved design questions, see
[`DESIGN.md`](../DESIGN.md). For implementation coverage and temporary limits,
see [`bootstrap-status.md`](bootstrap-status.md).

“The native compiler” below is `z`. Remarks about Stage 0 say what the frozen
TypeScript compiler, which only starts the build of `z`, does differently.

## Declarations and modules

Z source uses explicit exports and TypeScript-shaped imports:

```z
// geometry.zs
export struct Point { x: i32; y: i32; }
export function sum(in point: Point): i32 { return point.x + point.y; }

// main.zs
import geometry from "./geometry.zs";
import { sum as total } from "./geometry.zs";
```

Relative `.zs` imports form a source-module graph. Native headers use the same
surface (`import C from "library.h"`) but bind declarations supplied by the
foreign interface rather than redeclaring their ABI. A header import resolves
from the importing module's directory, then the configured include directories,
then the toolchain's system headers; the directory the compiler runs in is never
searched.

A module can export another module's declarations without redeclaring them
(native compiler only):

```z
// shapes.zs
export { Point, sum as total } from "./geometry.zs";
```

A re-export is the original declaration: the same type, function, or constant,
with no wrapper and no copy, so `shapes.Point` and `geometry.Point` are one
type. Importers reach it by selective import or through a namespace, and a
re-export of a re-export ends at the original. It binds nothing in the module
that writes it; to use the name there as well, import it too. Only public
exports of Z source modules can be re-exported: an `internal` declaration, a
standard module, or a native header is an error, as is a name the module
already declares or re-exports. There is no `export *`; each name is listed.

A reusable Z source package declares its identity and library surface in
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

An application makes that surface available with one local dependency:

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

This makes `import { Application } from "zapp";` an ordinary checked source
import in the compiler and editor. The library entry implicitly owns the root
specifier; `"./window"` becomes `"zapp/window"`. Resolution is exact and
fail-closed, package paths are relative to the manifest that declares them,
and transitive path dependencies are resolved. A library may also carry native
include and link requirements through
`library.native`; those requirements compose transitively so consumers do not
repeat a package's implementation details. Registry installation and lockfiles
remain future work.

### Tool-generated modules

Code generators do not add transient paths to authored `z.json`. They may write
a versioned `.zbuild.json` overlay and supply it to one project invocation:

```sh
z check . --generated .zapp/generated/services.zbuild.json
z build . --release --generated .zapp/generated/services.zbuild.json
```

```json
{
  "schemaVersion": 1,
  "modules": {
    "zapp/generated/services": {
      "source": "service-dispatchers.zs",
      "package": "zapp"
    }
  },
  "callAdapters": [{
    "source": "../application/main.zs",
    "sourceHash": "<lowercase SHA-256>",
    "offset": 144,
    "target": "ApplicationServicesBuilder.register",
    "replacement": "ApplicationServicesBuilder.registerGenerated",
    "argument": 1,
    "adapter": {
      "module": "zapp/generated/services",
      "export": "adaptNotesService"
    }
  }]
}
```

Module paths are relative to the overlay. Specifiers are exact, bare, and
cannot shadow `std` or any project/package import. The optional `package` must
name an existing package in the resolved graph; it grants the generated module
that exact package identity for `internal` access. Generated source receives no
other privilege and is parsed, checked, and lowered as ordinary Z.

Both compiler drivers execute versioned, source-hashed `callAdapters` for tools that
need checked generated adapters without rewriting source. `offset` is the
parser's call-expression offset and `argument` is zero-based. Before adapting,
the compiler checks the source digest and proves that the call resolves to
`target`. The replacement must be a method on that same receiver type. The
selected argument is passed through the named generated function, then the
whole transformed AST is linked and checked normally in both compiler drivers.
When the adapter module is assigned an existing package, that package identity
may authorize an `internal` replacement method owned by the same package. The
grant applies only to the compiler-generated replacement access: it does not
make the member public, authorize authored calls, expose it through metadata or
completion, or bypass `private`. An adapter module without that package identity
remains an external caller and cannot select the internal method. Stale evidence,
a missing export, and an incompatible or unauthorized adapter or replacement
all fail closed at the authored call. Generated overlays are build products, not
portable package configuration, and should normally live under a tool cache
such as `.zapp/`.

A validated adapter reference is a generated function link, not an authored
module-initialization dependency. Its generated module may import an exported
type declared beside the caller's `main`; that alone does not form a circular
source import. Ordinary imports—including imports written in generated
files—still reject cycles, require visible exports, and retain their dependency
order. Generated modules and their ordinary dependencies remain checked and
included in build invalidation. This does not grant access to private service
types or permit general circular imports. See [generated adapter linking](generated-adapter-linking.md).

Modules may publish named compile-time values:

```z
// app-config.zs
export const APP_NAME: String = "Notes";
export const DEFAULT_PORT: u16 = 34115;
export const ENABLE_METRICS: boolean = true;

const CONFIG_REVISION = 1;
```

```z
import config from "./app-config.zs";
import { APP_NAME as appName } from "./app-config.zs";

function port(): u16 {
  return config.DEFAULT_PORT;
}
```

Module storage is immutable: Z has module-level `const`, not module-level
`let`. An exported constant requires an explicit type so its public contract
cannot change when its initializer is edited; a private constant may infer its
type.

A constant holds plain data, which is part of the program file, so importing a
module runs nothing. Its value is built from literals, struct literals, enum
cases including `Option.some(…)` and `Option.none`, fixed arrays, and other
constants, in any order:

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
  outline: Option<Color>;
}

const INK = Color({ red: 20, green: 20, blue: 24 });

export const DARK: Theme = Theme({
  name: "Dark",
  accent: INK,
  shades: [INK, Color({ red: 60, green: 60, blue: 70 })],
  outline: Option.none,
});
```

A program reads a constant in place and lends it to an `in` parameter. Storing
one, or giving it away, gives a copy, and the constant stays as it was. A program
cannot change a constant or lend it `inout`.

Arithmetic, calls, `new`, `...`, and templates are refused, because they run
code. So are structs with their own constructor or `deinit`, and constants that
need each other. A struct literal may leave out a field whose default is one
literal, and an optional field. `cstring` constants need their type written.

Package implementation APIs use `internal`:

```zs
// src/window-state.zs
internal struct WindowRecord {
  id: String;
}

export class WindowManager {
  internal function publish(inout this, in record: WindowRecord): void {
    // callable by sibling modules in this package
  }
}
```

Top-level `internal` declarations use ordinary imports from sibling modules but
cannot be imported by a dependent package. Internal fields and methods follow
the same rule. The owning `z.json` must declare `package.name`; directory
proximity alone never grants access. `internal` and `export` are mutually
exclusive, and package-internal names are omitted from public metadata and
external completion. Internal constructor signatures are omitted by the same
boundary even though their class remains usable as a public type. An internal
module constant requires an explicit type for
the same cross-module stability reason as an exported constant.

`internal` governs Z package visibility; it has no direct C spelling and is not
a native-code security boundary. A function cannot be both `internal` and
`@abi(c)`: only an explicit `@abi(c)` function becomes a supported C entry
point or appears in the generated consumer header. Public C wrappers may call
internal Z operations, which keeps implementation details behind the checked
ABI boundary. If a non-exported C-layout type is reachable through a public C
signature, its representation must still appear in the header so C can express
that ABI; this does not make the declaration importable by dependent Z
packages. Any non-header compiler-owned symbols are private, unstable
implementation details.

Invocation-scoped generated modules may be assigned an existing package in a
`.zbuild.json` overlay. That identity permits the generated module to import
the package's `internal` declarations. A checked call adapter may additionally
use the same identity for its one synthetic replacement-member access, allowing
framework generators to target an internal runtime operation without exposing
it to application source. This is a compiler-owned build capability, not syntax
that authored Z code can request.

### Explicit application-lifetime roots

`Once<T>` from `std/sync` provides a statically empty module root without
introducing module initialization order:

```z
import { Once, OnceState } from "std/sync";
import { thread } from "std/thread";

@thread(main)
class Application {
  readonly name: String;
}

const application = Once<Application>();

@thread(main)
async function main(): i32 {
  if (application.state() != OnceState.empty) return 1;
  const value = new Application({ name: "Notes" });
  const lifetime = application.initialize(move value);

  const same = application.get(); // Application
  return same.name == "Notes" ? 0 : 1;
} // lifetime removes the root and releases its strong ARC reference
```

`initialize(move value)` publishes exactly one strong ARC reference and returns a
move-only `OnceLifetime<T>`. That guard—not the module—owns the initialized
interval. Its deterministic cleanup empties the cell on the payload's executor.
`get()` returns `T`, retaining the class identity for the caller. It does not
return `Option<T>` or carry a hidden initialization error. Calling `get()` before
initialization or after guard cleanup, initializing twice, and cleaning up on
the wrong executor are rejected or trap as appropriate.
The two empty states have distinct invariant messages: a cell that has never
been initialized is reported separately from a publication lifetime that has
already closed. Reinitializing a closed cell remains invalid.
`OnceLifetime<T>` is exported from `std/sync` so a public startup wrapper may
name its return, but it has no user-callable constructor.

`state(): OnceState` takes the same synchronization boundary and reports one
payload-free lifecycle snapshot: `empty`, `initialized`, or `closed`. It does
not weaken the invariant-enforcing operations: `initialize()` and `get()` keep
their existing traps when called in an invalid state. A snapshot is useful for
diagnostics and for translating a serialized framework lifecycle into typed
errors. It is not a general check-then-act primitive because another thread may
change the cell after `state()` returns. Code that needs an atomic conditional
operation should use a purpose-built synchronized API rather than infer one
from the snapshot.

Repeated `get()` calls carry one canonical ARC identity into Z's synchronous
`in`/`inout` exclusivity checker. The same is true through a transparent
zero-argument accessor whose complete body is the direct return:

```z
export function currentApplication(): Application {
  return application.get();
}
```

This summary crosses source-module imports and requires no annotation. It does
not make the globally published identity locally contained: a class-field
`view` still requires a synthesized local `new` owner with no hidden aliases.
Functions with additional control flow or another return source are not
silently classified as transparent.

The value expression is evaluated before `initialize`:

```z
const value = try new Application(configuration);
const lifetime = application.initialize(move value);
```

If construction throws, ordinary `try`/`attempt` handles that error and the cell
remains empty. No failed value or error is published, so a later `get()` cannot
throw or replay the construction failure.

A nonthrowing temporary construction transfers directly without a redundant
`move`:

```z
const lifetime = application.initialize(
  new Application(configuration)
);
```

For ARC class payloads whose lifecycle is main-thread-bound, either because the
class is marked `@thread(main)` or through a main-bound field,
construction, initialization, and guard cleanup require main-executor proof.
`get()` is synchronized and may run on any Z-managed thread; it retains and
returns the same identity without granting permission to use main-only members:

```z
const work = thread.spawn((): i32 => {
  const current = application.get();
  return current.snapshotRevision(); // unrestricted synchronized method
});
```

A worker may carry a whole-class-isolated identity opaquely and use it only
as an argument to a `@thread(main)` function it calls with `await`. Natively,
the worker may also hop its methods and field reads with `await`, and use its
`@thread(any)` members directly (see
[Task, TaskScope, and TaskControl](#task-taskscope-and-taskcontrol)). A
mixed-affinity class can expose readonly
thread-safe metadata and synchronized methods directly while its main-only
fields and methods continue to produce `Z0711`. ARC retain is atomic, the cell
transition is mutex-protected, and a worker's final release is queued back to
the owning executor so `deinit` remains on main. Arbitrary foreign-created
threads will require an executor-registration contract before they receive the
same cleanup guarantee.

A value aggregate may store that ARC identity without inheriting its lifecycle
affinity merely from the reference field:

```z
struct RouteContext {
  application: Application;
  message: Message;
}
```

The context may be constructed, returned, and cleaned up on a registered
worker. Access through `context.application` still checks each `Application`
member: synchronized unrestricted methods remain available, while `window` or
another main-only member still produces `Z0711`. Directly stored AppKit values,
main-isolated value structs, and other inline executor-affine storage continue
to make the containing aggregate main-bound. Moving the complete context across
an OS-thread boundary remains subject to its ordinary whole-graph transfer
contract.

`get()` and lifetime cleanup are synchronized. If `get()` wins, its retained
identity remains valid after the module root is removed; if cleanup wins, the
later `get()` traps as a closed-lifetime access. Code must therefore join
workers that may retrieve the cell before allowing `OnceLifetime<T>` to leave
scope. This is an ordering contract, not a use-after-free race.

Compiler-proven shareable ARC classes are also supported: readonly state and
`Mutex<T>`-protected mutable state use the existing thread-shareability rules.
Custom cleanup must be checked with `@thread(any) deinit`. For these payloads,
initialization and guard cleanup can run on any registered thread. A
`OnceLifetime<T>` remains move-only but may be transferred to another thread.
No reset, replacement, or lazy initialization is introduced.

```z
import { Mutex, Once, OnceLifetime } from "std/sync";
import { thread } from "std/thread";

struct Registry { count: usize; }
class Engine { readonly registry: Mutex<Registry>; }
const engine = Once<Engine>();

@thread(any)
function start(): OnceLifetime<Engine> {
  return engine.initialize(new Engine({
    registry: Mutex(Registry({ count: 0 }))
  }));
}
```

The guard returned by `start()` owns the publication interval. This can also be
a C library's configured runtime root: worker-first initialization and shutdown
need no main-thread hooks when the entire library has no main-bound requirement.

Unsynchronized mutable classes, structs, native resources,
replacement, optional storage, and concurrent weak upgrade are not implied by
this tier. `Application` is an example of a user-defined framework type, not a
language or standard-library global.

### Scoped shared mutation

`Mutex<T>` from `std/sync` protects one value behind exclusive synchronous
access:

```z
import { Mutex } from "std/sync";

struct RuntimeState {
  activeJobs: i32;
  completedJobs: i32;
}

function inspectRuntime(): i32 {
  const state = Mutex(RuntimeState({
    activeJobs: 0,
    completedJobs: 0,
  }));

  state.withLock((inout value): void => {
    value.activeJobs = value.activeJobs + 1;
  });

  return state.withLock(
    (in value): i32 => value.completedJobs
  );
}
```

`withLock` blocks the current OS thread until it acquires the mutex. It is not
an `await` point and does not yield the executor thread. The callback is
synchronous and non-escaping. `in` grants read access to the protected value;
`inout` grants read/write access. The lock is released when the callback
returns normally or throws. A typed throw does not poison the mutex; after the
error is handled, another `withLock` call may acquire it normally.
`Mutex<T>` is non-reentrant. A direct nested `withLock` on the same named
storage is a compile-time error because it would self-deadlock; reuse the
outer closure parameter or finish that critical section first.

The protected borrow cannot leave the callback. It cannot be returned as a
`view`, stored in another owner, or captured by an escaping closure. `await` is
not permitted while it is active. Returning a copyable value or an
independently owned result is valid:

```z
function snapshot(in state: Mutex<RuntimeState>): RuntimeState {
  return state.withLock(
    (in value): RuntimeState => copy value
  );
}
```

Owned results also work in the native compiler: for example,
`state.withLock((in value): String => copy value.title)` releases the lock
before handing the independent String to its caller. An `inout` callback may
similarly return ownership taken from protected storage using an operation
such as `remove` or `replace`; that is not a borrowed reference escaping.
Throwing callbacks preserve the error payload and unlock before `try` or
`attempt` handles it.

An inline `move` callback may transfer its owned captures into protected storage:

```z
const request = Request({ path: "/notes" });
inbox.withLock(move (inout state): void => {
  state.pending.push(move request);
});
```

This is safe because `withLock` invokes this synchronous, nonescaping callback
exactly once. The outer `move` transfers unique capture ownership into that call;
the inner `move request` transfers it onward. An early return or typed failure
destroys any captures not transferred. Shared identities retain their ordinary
sharing behavior. The callback environment is stack-local, with no additional
heap allocation. Ordinary reusable closures still cannot consume their owned
captures, and omitting the explicit `move` keeps the capture borrowed.

Declaring the local binding `const` fixes the mutex identity; it does not
freeze its payload. Mutation remains available only inside an `inout` callback.
`Mutex<T>` therefore provides controlled interior mutability without changing
the meaning of ordinary `const`.

When `T` is transferable and can be destroyed on any worker, a capturing
`thread.spawn(move () => ...)` closure receives an atomically retained handle
to the same mutex storage. The caller remains valid before and after joining
the worker. The `move` closure marker is still required because it makes the
native-thread capture boundary explicit. It does not promise that every source
binding is consumed: the captured type chooses copy, unique transfer, retained
sharing, or rejection. `Mutex<T>` chooses retained sharing, while `String` and
`Array<T>` choose unique transfer. Z does not duplicate the payload or native
mutex, and `copy state` remains invalid. Payloads containing main-isolated
identity, borrowed storage, or unknown destruction affinity are rejected when
the Mutex is captured.

A readonly ARC class whose reachable mutable state is entirely protected by a
shareable `Mutex<T>` may itself cross a native thread boundary. The mutex is
treated as synchronized retained identity rather than as an unknown mutable
field; its payload must still satisfy the transfer and destruction checks
above.

The scoped closure is Z's first-tier alternative to a user-visible lock guard.
It makes unlocking and the lifetime of the protected borrow structural, so
forgotten unlocks and escaped guards are not expressible. `RwLock<T>`, atomics,
condition variables, semaphores, asynchronous synchronization, timed
acquisition, public handle copying, and a public guard API remain separate
future layers.

### Typed channels

`std/channel` provides bounded multiple-producer, single-consumer channels with
split capabilities:

```z
import { Channel, ChannelClosed, Sender } from "std/channel";

struct Job {
  name: String;
}

async function publish(sender: Sender<Job>): void throws ChannelClosed<Job> {
  const job = Job({ name: "index" });
  try await sender.send(move job);
  sender.close();
}

async function main(): i32 throws ChannelClosed<Job> {
  const { sender, receiver } = Channel<Job>.bounded(8);
  const publishing = task publish(move sender);
  const next = await receiver.receive();
  try await publishing;
  return match (next) {
    some(job) => i32(job.name.byteLength) - 5;
    none => 1;
  };
}
```

`bounded(capacity)` requires a positive capacity. `Sender<T>` is a shareable
asynchronous sending endpoint; `Receiver<T>` is the unique asynchronous
receiving endpoint. An owned message requires `move`. A full bounded channel
suspends `send` without blocking its executor, and waiting sends take freed
slots in the order they started waiting. `task sender.send(move job)` starts
the send as its own child task, which counts as a sender until it completes:
it keeps the channel open after the last `Sender` is dropped. An open empty
channel suspends `receive`.
Closing the channel (`close()` or dropping the last sender) or dropping the
receiver fails each waiting send with `ChannelClosed<T>`. Buffered messages
remain receivable, and `receive()` returns `Option.none` after the closed
channel is drained. Cancelling a waiting send destroys its message.

Sending is fallible because closure may race the operation:

```z
const outcome = attempt await sender.send(move job);
match (outcome) {
  success => console.log("queued");
  failure(error) => recover(move error.value);
}
```

`ChannelClosed<T>` owns the unsent value. This preserves deterministic message
ownership rather than discarding it at the communication boundary.

Explicit endpoint conversion provides blocking OS-thread access:

```z
const syncSender = sender.sync();
const syncReceiver = receiver.sync();

try syncSender.send(move job);
const next = syncReceiver.receive();
```

`SyncSender<T>.send` blocks while full and `SyncReceiver<T>.receive` blocks
while empty and open. Blocked `SyncSender<T>.send` calls get freed slots in the
order they started waiting, in one line with the channel's waiting
asynchronous sends. The receiver conversion consumes `Receiver<T>` so receive
authority stays unique. These operations do not suspend a task and should not
run on an executor thread that must remain responsive.

A synchronous callback (an Objective-C completion block, a C callback, or a
`thread.spawn` worker) that hands one value to a task uses a oneshot channel
instead of a `.sync()` endpoint:

```z
const { sender, receiver } = Channel<i64>.oneshot();
AppKit.NSOperationQueue.mainQueue.addOperationWithBlock(move (): void => {
  const sent = attempt sender.send(42);
  match (sent) {
    success => {}
    failure(_) => console.log("nobody is waiting for the answer");
  }
});
const answer = await receiver.receive();
```

`OneshotSender<T>` is shareable, and its `send(value): void throws
ChannelClosed<T>` never blocks or suspends. The first successful send closes the
channel. A second send, or a send after the receiver is dropped, fails with
`ChannelClosed<T>`, which owns the value; an owned value needs `move`. The
receiver is an ordinary `Receiver<T>`: `receive()` returns the value and then
`Option.none`, or `Option.none` once every sender is dropped without sending.

Only `Channel<T>.bounded(capacity)` and `Channel<T>.oneshot()` are implemented. The explicit
`Channel<T>.unbounded()` spelling is reserved for a later storage tier; omitted
capacity will not mean unbounded. Zero-capacity rendezvous, channel selection,
timeouts, concurrent receive loans, and conversion back from synchronous
endpoints remain future work. The first tier requires direct
`await receiver.receive()` rather than creating a separate child task for a
unique receive operation.

`@abi(c)` on an exported function adds a stable C ABI entry point without
removing the ordinary Z export:

```z
@abi(c)
export function z_math_add(left: i32, right: i32): i32 {
  return left + right;
}
```

Z callers import and call `z_math_add` normally. Native consumers use the exact
source name from the generated header. `@abi(c)` on a struct independently
guarantees target C field layout while retaining ordinary Z value semantics:

```z
@abi(c)
struct Point {
  x: f64;
  y: f64;
}
```

On an enum, `@abi(c)` adds a mandatory scalar representation and retains
exhaustive matching:

```z
@abi(c)
enum Status: i32 {
  ready,
  stopped,
}
```

`@abi(c)` and `export` are separate. `@abi(c)` gives a function a C entry point
in the generated header; `export` makes it visible to Z importers. Without
`export`, the function is a C entry point that other Z modules cannot import.
`name:` sets the C name of a function, struct, or enum, so the Z name can stay
short. Z code keeps using the Z name, and every header signature and field that
uses a renamed type spells its C name. The C name must be a C identifier that no
other C export or C-layout type uses:

```z
@abi(c, name: "z_math_add")
export function add(left: i32, right: i32): i32 {
  return left + right;
}

@abi(c, name: "ZMathPoint")
struct Point {
  x: f64;
  y: f64;
}

// C can call z_math_reset; Z importers of this module cannot.
@abi(c)
function z_math_reset(): void {}
```

Only the native compiler accepts `name:` and an `@abi(c)` function without
`export`; Stage 0 rejects both.

The implemented ABI tier accepts synchronous, non-throwing, non-generic
signatures containing fixed-width scalars, owned `String` inputs, borrowed
read-only `Slice<u8>` inputs, and checked
C-layout structs/enums. A `String` input appears as `const char *` in the
generated header; the wrapper validates UTF-8, makes one owned copy, and
transfers it to the ordinary Z implementation. `String` results remain
unsupported until the ABI can describe their allocator and release contract.
A `Slice<u8>` input becomes adjacent `const uint8_t *` and `uintptr_t` length
arguments, with no byte copy, NUL scan, or UTF-8 validation. `(NULL, 0)` is empty;
null with nonzero length traps. The host keeps the range valid and unmodified
for the synchronous call, and Z's slice rules prevent mutation or escape.
The parameter needs no `in` prefix because `Slice` is already borrowed.
Library artifacts also generate target-scoped runtime initialize/shutdown
functions and bounded entry for host-created threads. A library manifest may
name one cleanup-bearing `target.runtime.initialize` result that the generated
runtime owns until shutdown; this is how an embedded library can retain a
`OnceLifetime<T>` or composed application root across C calls without adding
implicit module initialization. `RUNTIME_BUSY` leaves admission open because
teardown has not begun; `RUNTIME_DRAINING` closes admission while the host runs
a queued executor-bound root finalizer. See
[C exports](c-exports.md) for the exact mapping, lifecycle contract, and growth
path.

The filename contract is `.zs` for Z source and `.zd` for foreign declarations.
Z intentionally leaves `.z` to its established use as a compressed-archive
suffix on Unix systems.

## Tests

A test is a compiler-known top-level declaration:

```z
import { expect } from "std/test";

test "the answer is stable" {
  expect(42).toEqual(42);
}
```

Tests may appear among ordinary declarations in any `.zs` module. They are not
exported or callable as functions. An inline test shares its module's private
declaration scope; a dedicated `*.test.zs` module uses ordinary imports to test
public APIs. Test names must be nonempty and unique within their source module.

Expectation behavior is imported explicitly:

```z
import { expect, fail } from "std/test";

test "answer" {
  const answer = 42;
  expect(answer).toEqual(42);
}
```

`toEqual` follows Z's existing `==` semantics. Expectation operands use
statement-bounded immutable borrows, inferred by default or written explicitly
as `expect(in value)`. `fail(message)` and failed expectations run deterministic
cleanup and end only the current test; the runner continues with later tests.
Cleanup-bearing expression results must be bound before they are checked, and
tests do not gain an implicit source-level `throws` channel.

`@thread(main)` before `test "name" { ... }` makes the body main-thread code, so
it may use main-thread classes, functions, and callables. `main` is the only
thread a test accepts, and only the native compiler parses it.

Ordinary builds exclude test declarations and their helper machinery
completely. `z test <file.zs>` discovers the tests in that module and its
project-owned import graph, emits a native runner, and executes it. The first
runner tier is synchronous, and expectation helpers currently appear directly
in test bodies. Assertions are standard-library behavior rather than
additional language syntax.

## Comments

Z supports TypeScript/C-style line and block comments:

```z
// Continues to the end of the line.
const answer = 42; /* May span
                      multiple lines. */
```

Block comments do not nest. An unclosed `/*` is a compile error reported at its
opening delimiter. Comments are trivia wherever source tokens are permitted,
including inside template interpolation expressions.

## Bindings and mutation

- `const` creates an immutable lexical binding.
- `let` creates a mutable lexical binding.
- Z has no `var` and no function-scoped declaration hoisting.
- A new binding cannot repeat the name of a parameter or of a local that is
  still in scope (`duplicate local`): blocks of one function do not shadow each
  other, and one function's parameters have distinct names. Names may be reused
  once the earlier binding's block has ended. A closure may reuse a name of the
  function that makes it, and a `match` payload may reuse a local's name.
- Assignment is a statement, not an expression.
- A `const` value struct is deeply immutable through its fields.
- A `const` class binding fixes the reference, not the shared instance.

Local types are inferred from initializers when unambiguous. Public function
parameters and returns, fields, uninitialized storage, empty collections, and
foreign boundaries remain explicit contracts.

Value structs support object binding patterns with TypeScript-shaped aliases:

```z
const { path, revision } = record;
const { path: localPath } = record;
```

A cleanup-free struct may be destructured directly. Destructuring a named
cleanup-bearing struct requires `copy record` to preserve the source or
`move record` to consume it. Selected fields become independent bindings and
unselected owned fields are destroyed. A pattern names each field once, and
private fields are accessible only from the declaring type. The current tier
rejects custom-`deinit` or foreign RAII struct storage, and nested, object-rest,
default, and parameter patterns.
The native compiler implements the same rule for recursively
copyable Z-owned fields, including `String`, `Array<T>`, structs, and enums. It
evaluates the source once, clears every transferred slot, and destroys the
remaining temporary, so early returns cannot double-destroy or leak fields.

The native compiler also destructures a class. A class is shared,
so each binding reads its field as `holder.field` does and the source stays
usable: a shared field (a class, an `Option` of one, a `Weak<T>`, a function
value, or a sending endpoint) is retained, and a cleanup-free one is copied. An
owned field such as a `String` or `Array<T>` needs `copy holder`, which copies
each selected field and still shares the shared ones; without it the binding is
`Z0220`. `move holder` is `Z0220`, since the class's other holders keep its
fields. A class a call made (`const { box } = make();`) is released once the
bindings are made. Stage 0 rejects class destructuring.

```zs
const { box, count } = holder;      // box retained, count copied
const { title } = copy holder;      // title is a copy; holder keeps its own
const { box: fresh } = makeHolder(); // the made Holder is released after
```

Stage 0 also executes value-struct patterns in async frames. The initializer is
evaluated once, including `try` and `await`; selected owned fields survive later
suspension and are cleaned on completion, error, or cancellation. As with other
owned async locals, cleanup-bearing patterns currently belong at the function
root or directly inside an explicit `async scope`. A scope inside a branch or
loop joins its children before destroying these fields. Borrowed-view and
positional array patterns in async frames remain deferred. The fixed-point
native compiler now executes root Z-owned patterns across standalone
`scheduler.yield()` in `void`/`i32` functions (with supported typed errors) without explicit
declaration affinity, including yields inside `if`/`while` statements and owned
Z-value parameters. Those inputs belong to the cold invocation before its body
runs and are cleaned even if it is dropped or cancelled before entry. Passing
a class handle retains an alias normally; `move` transfers the caller's alias.
The frame also holds Mutex-backed state and Objective-C references, directly or
inside supported Z aggregates. `withLock` remains synchronous: the lock is
released before a subsequent yield. Heap-frame destruction explicitly clears
Clang strong slots, even in wrappers without a Z `deinit`.
The same frame can await direct named children with owned value arguments, store
their owned results in root locals, and propagate or materialize typed errors
using `try`/`attempt`. Cancellation joins the active child before releasing the
parent's owners. Destructuring an awaited producer directly, borrowed child
parameters, method/placed awaits, nested awaited expressions, other foreign
storage, and nested source-local declarations remain outside this tier. These
are lowering limits, not different destructuring semantics.

A native function that awaits calls, tasks, timers, or scopes runs in the
general frame, which also binds an object pattern whose source suspends: an
awaited call or task, `try await`, or a value-producing `async scope`. The
whole value moves into the pattern's hidden owner, the selected fields move
out of it, and the remaining fields are destroyed at once. Such a pattern may
sit at the function root or inside a branch or loop, where each iteration
releases what it bound; the bound fields are released on completion, error,
and cancellation. Positional patterns in async functions remain deferred.

An `await` nested in a larger expression may also give a value that owns
storage there (native-only), such as `(await load(name)).byteLength` with a
`String` result or `(await numbers()).length` with an `Array`. The frame holds
the result in a hidden temporary until its statement has used it and releases
it after the statement, or on error or cancellation before then, as it does a
call's temporary in synchronous code. A result holding an Objective-C
reference, a borrowed view, or other native storage remains outside this tier
(Z0700).

A nested `try await`, such as `` `${try await load(name)}!` `` or
`measure(try await textTask)`, runs ahead of its statement in the same way, in
source order with the statement's other awaits, and a failure releases what
the statement had already produced. A synchronous `try` may sit anywhere in
such a statement too, as in `await fetch(try check(id))`; it runs after the
awaits, left to right with the rest of the statement. Both hold in an async
closure as in a named async function. An async closure whose expression body
awaits or uses `try` inside a larger expression, such as
``async () => `${await name()}!` ``, runs as `{ return <body>; }` would, and
a closure body the native frame cannot run yet is Z0700 at the closure, as the
same body is in a named function. In the native compiler a `try await` written
before a value-producing `async scope` in the same expression is Z0700 for
now; bind one of them to a `const` first.

Fixed arrays, `Array<T>`, and `Slice<T>` support positional local patterns:

```z
const [first, _, third] = values;
const [head, ...remaining] = view values;
```

Plain bindings are checked reads and leave the collection available.
Cleanup-free elements load by value. `view` makes cleanup-bearing elements
owner-tied `view T` bindings and is required for rest; `remaining` is a
zero-allocation local `Slice<T>`. `_` is an explicit discard, rest must be last,
and dynamic sources trap safely when shorter than the requested positions.
Extra elements are ignored unless captured by rest. Assignment, parameter,
match, nested, default, and owned `copy`/`move` collection patterns remain later
tiers.

The native compiler executes fixed arrays, including recursively
nested and cleanup-bearing shapes, plus `Array<T>` and existing `Slice<T>`
sources, including rest. It evaluates the collection once, performs one dynamic
length check where needed, then projects every requested position under that
proof. Fixed arrays use an inline value wrapper, so their length is compile-time
evidence and the wrapper itself never allocates. Functions may pass, move, and
return the whole owner across module boundaries. Explicit `copy` recursively
copies every element when the element graph is copyable; cleanup-bearing arrays
run element cleanup in reverse order. Literal lowering tracks each initialized
element, so a later failing `try` destroys the completed prefix before
propagating the error. Ordinary `for...of` borrows each element through the same
checked storage contract. Rest becomes a
two-word pointer/length descriptor and does not allocate or retain. A rest-only
pattern on an empty Array preserves a null data pointer without performing
pointer arithmetic. Cleanup-bearing elements require `view source` and remain
tied to the named collection owner, so a reallocating mutation is rejected until
every destructured element or Slice view's last use. Synchronous `Slice<T>`
parameters use the same descriptor, and passing a fixed array or Array to one
projects the whole backing range without copying. Individual cleanup-bearing
elements remain borrowed in this tier: moving one out would leave a partially
initialized owner, so ownership transfer happens at the whole-array boundary.

## Type vocabulary

Z uses lowercase names for primitive machine values and PascalCase names for
owned, nominal, or language/library abstractions. `cstring` is the deliberate
exception: it is a primitive borrowed foreign string view rather than a Z-owned
text value.

| Family | Z spelling | Meaning and current rule |
| --- | --- | --- |
| No value | `void` | Function produces no value; not ordinary storable data |
| Boolean | `boolean` | Exactly `true` or `false`; conditions do not use truthiness |
| Signed integers | `i8`, `i16`, `i32`, `i64` | Fixed-width two's-complement values; integer literals prefer `i32` |
| Unsigned integers | `u8`, `u16`, `u32`, `u64` | Fixed-width unsigned values; `u8` is the byte-oriented scalar |
| Pointer-sized integers | `isize`, `usize` | Signed/unsigned target pointer width; sizes and indexes normally use `usize` |
| Floating point | `f32`, `f64` | IEEE-width floating values; floating literals prefer `f64` |
| Owned text | `String` | Immutable owned UTF-8 bytes with explicit byte operations |
| Borrowed C text | `cstring` | Non-owning NUL-terminated native string view; not an owned `String` alias |
| Fixed collection | `T[N]` | Inline fixed-size owned array |
| Growable collection | `Array<T>` | Move-owned growable contiguous buffer |
| Associative collection | `Map<K, V>` | Move-owned key/value storage from `std/collections` |
| Unique collection | `Set<T>` | Move-owned unique-value storage from `std/collections` |
| Frozen owned collection | `readonly Array<T>`, `readonly Map<K, V>`, `readonly Set<T>` | Same owned storage after consuming zero-copy `freeze()`; read API only |
| Borrowed collection | `Slice<T>` | Non-escaping pointer/length view over contiguous storage |
| Optional value | `Option<T>` | Built-in `some`/`none` tagged value, niche-backed where representation permits |
| Typed outcome | `Result<T, E>` | Built-in `success`/`failure` tagged value, from `attempt` or written by hand |
| Async handle | `Task<T>` or `Task<T, E>` | Owned structured task handle; the second form carries a typed error channel |
| Weak identity | `Weak<T>` | Non-owning reference to an ARC-managed class or an Objective-C object, recovered through `upgrade()` |
| Text construction | `TextBuffer` | Move-only mutable UTF-8 builder imported from `std/text` |
| Several numbers at once | `Vector<f32, 4>` | Plain 16-byte value that one instruction works on, imported from `std/simd` |
| Region owner | `Arena` | Move-only region allocator imported from `std/memory` |
| Hash composition | `Hasher` | Compiler-supplied mutable state passed to `Hashable.hash`, imported from `std/hash` |
| Hash contract | `Hashable` | Nominal equality and hashing trait for readonly collection keys, imported from `std/hash` |
| Iteration contract | `Iterator<T>` | Nominal mutable-cursor trait imported from `std/iteration` |
| Generator sequence | `Generator<T>` | Cold move-only compiler frame imported from `std/iteration`; `.next()` returns `Option<T>` |
| Generator with completion | `Generator<Yield, Return>` | Cold frame whose `.next()` returns `GeneratorStep<Yield, Return>` with `yielded` or `complete` |
| Throwing generator handle | `Generator<Yield, Return, Error>` | Explicit storage spelling for a fallible generator; declarations normally use `Generator<...> throws Error` |
| Async generator | `AsyncGenerator<Yield, Return?, Error?>` | Cold move-only async frame imported from `std/iteration`; `.next()` returns an awaited `Task` |
| Function value | `(in value: T) => U throws E` | Closure/callback signature; parameter capabilities are part of the type |
| Read-only projection | `view T` | Inferred read-only borrow tied to owner storage, not a general reference type; fixed one-owner value composites may move only into their provenance Arena |
| Native types | Imported nominal names and `T | null` | ABI-exact C, Objective-C, C++, or Swift-generated types; nullability is limited to nullable native references/handles |
| User types | `struct`, `class`, `enum`, `trait` names | Nominal PascalCase declarations; structs/enums are values and classes have ARC identity |

### Numeric literal spelling

Integer literals may use decimal, hexadecimal (`0x` or `0X`), or binary (`0b`
or `0B`). Digit separators (`_`) are optional between digits, including decimal
fraction and exponent digits. Separators cannot immediately follow a radix
prefix, touch a decimal point or exponent marker/sign, repeat, or end a literal.

```z
const mask: u64 = 0xFFF8_0000_0000_0000;
const flags: u8 = 0b1010_0101;
const capacity: usize = 1_024;
const minimum: i64 = -0x8000_0000_0000_0000;
const measured: f64 = 1_024.5_0e+0_1;
const offsets: i32[0x3] = [10, 20, 12];
```

The spelling changes neither the value nor contextual typing: `0xFF` prefers
`i32`, and `const small: u8 = 0x100;` is a range error. A leading zero does not
select octal: `010` is decimal ten. Hexadecimal `e`/`E` are digits, not exponent
markers. Hexadecimal and binary forms are integers only. The same integer
spellings work for fixed-array lengths, which must be positive.

Numeric context from a binding, assignment, return, argument, or struct field
also reaches literal ternary arms and shift operands before checking ranges and
shift width. Transparent numeric aliases provide the same context:

```z
type TagBits = u64;
function tag(enabled: boolean): TagBits {
  return enabled ? 0xFFFE << 48 : 0;
}
const mask: TagBits = 0xFFFE << 48;
```

An already-typed numeric operand also supplies context to literal-only ternary
branches on either side of a binary operation, including nested ternaries:

```z
let index: usize = 0;
index = index + (wide ? 2 : 1);
const next = (wide ? 2 : 1) + index; // usize, without an extra annotation
```

Each condition is still evaluated once in ordinary expression order; it does
not acquire the numeric result context.

This types literals; it does not convert already-typed values. A ternary without
numeric context still infers from its arms (`true ? 7 : 6` is `i32`). A typed
`i32` operand does not become `u64` just because the result is assigned to `u64`;
use an explicit numeric constructor when conversion is intended. Out-of-width
shift counts and overflowing results remain errors; contextual typing does not
disable checked arithmetic. Dynamic shifts retain their runtime checks.

There is currently no `char`, arbitrary-width integer, tuple, general structural
object type, `any`, or user-written nullable value union. Use `u8` for a byte,
`String` for owned UTF-8 text, `Option<T>` for optional Z values, and `T | null`
only where a native nullable representation enters the type system.

## Naming conventions

Z-authored APIs follow the familiar TypeScript convention:

| Subject | Convention | Example |
| --- | --- | --- |
| Types and traits | `PascalCase` | `Application`, `ServicesBuilder`, `Hashable` |
| Functions and methods | `camelCase` | `createServices`, `runApplication` |
| Fields, locals, and module exports | `camelCase` | `contentController`, `currentWindow` |
| True constant-style symbols | `SCREAMING_SNAKE_CASE` when useful | `DEFAULT_CAPACITY` |
| Source and declaration files | lowercase kebab-case | `desktop-core.zs`, `sqlite-contract.zd` |

Imported foreign names and explicit ABI exports preserve the spelling required
by that boundary. Therefore `sqlite3_open`, `zapp_desktop_run`, Objective-C
selectors, and C macro names remain native-shaped even when the surrounding Z
API is camel-cased. The distinction keeps ordinary Z code consistent without
obscuring or silently renaming the ABI being called.

`from`, `of` and `as` are ordinary names (native compiler only). Each means
something in a few places: `from` and `as` in an import or a re-export, `of` in
the head of a loop, and `as` before the Objective-C selector of a method.
Everywhere else they can name a field, a method, a parameter, a local, or an
enum case:

```z
struct Change { from: i32; to: i32; }

function total(in changes: Array<Change>): i32 {
  let sum: i32 = 0;
  for (const { from, to } of changes) { sum = sum + to - from; }
  return sum;
}
```

Numeric construction performs an explicit value conversion:

```z
const widened = i32(byte);
const narrowed = u8(count); // traps if count is outside the u8 range
const nativeKind = u32(events.SDL_EVENT_QUIT);
const nativeWidth = f64(width);
```

Conversions whose complete source range and precision fit the destination lower
to a direct cast. Other conversions perform a runtime representability check.
A float-to-integer constructor accepts only finite, integral, in-range values;
an integer-to-float constructor traps rather than silently round. Round first
when changing the value is intentional:

```zs
import math from "std/math";

const pixels = u32(math.trunc(measuredWidth));
```

A nominal imported
C enum may convert outward through its ABI integer representation; ordinary
assignment remains nominal, and an arbitrary integer cannot be constructed
back into the enum.

### Signed-integer bit representations

`toBits()` exposes a signed integer's two's-complement representation as its
corresponding unsigned type. The signed type's static `fromBits()` method
interprets that representation without changing any bits. No import is needed:

```zs
const negative: i32 = -42;
const bits: u32 = negative.toBits(); // 0xFFFF_FFD6
const restored = i32.fromBits(bits); // -42
const minimum = i32.fromBits(0x8000_0000); // -2147483648
```

| Signed value | Unsigned representation |
|---|---|
| `i8` | `u8` |
| `i16` | `u16` |
| `i32` | `u32` |
| `i64` | `u64` |
| `isize` | `usize` |

Every bit pattern is valid. These methods do not throw or perform a runtime
range check. Numeric construction still preserves the mathematical value:
`u32(negative)` traps for a negative runtime value; `negative.toBits()` instead
produces the unsigned interpretation of the same bits. Statically invalid
numeric conversions remain source diagnostics.

`fromBits` gives integer literals the required unsigned context and checks that
they fit. Already-typed arguments must use the corresponding unsigned type;
there is no widening, truncation, or implicit interchange of `usize` and `u64`
even on a 64-bit target. Unsigned integers are already representations and do
not expose identity `toBits`/`fromBits` methods. `u32.fromBits(negative)` is not
supported; use `negative.toBits()`.

Both operations evaluate the operand once without consuming it, allocating,
or retaining ARC identity. Primitive views use their ordinary value load.
The methods work in synchronous code and async frames, through transparent
type aliases, and in matching. They do not reinterpret enums, objects, or
pointers, perform endian conversion, or define a serialized byte format.
To compare a native handle with an integer a native API gives back, read the
handle's address with
[`usize.addressOf(in handle)`](#native-handle-addresses).
The [tagged-status example](../examples/language/basics/integer-bits.zs) packs
and restores a signed code in an unsigned value.

### Floating-point bit representations

`toBits()` and `fromBits()` preserve the **representation**, not the mathematical
value. They are intrinsic methods and require no import:

```zs
const value: f64 = 1.0;
const bits = value.toBits(); // u64: 0x3FF0_0000_0000_0000
const restored = f64.fromBits(bits);
const negativeZero = f32.fromBits(0x8000_0000);
const sign = negativeZero.toBits(); // u32
```

| Operation | Input | Output |
|---|---|---|
| `value.toBits()` | `f32` | `u32` |
| `f32.fromBits(bits)` | `u32` | `f32` |
| `value.toBits()` | `f64` | `u64` |
| `f64.fromBits(bits)` | `u64` | `f64` |

All IEEE 754 patterns are accepted, including signed zero, subnormals,
infinities, and NaN payloads. A direct round trip preserves the bits; subsequent
floating-point arithmetic is **not** promised to preserve NaN payloads.
`fromBits` supplies the unsigned width to integer literals. Already-typed
arguments must have the matching unsigned type; there is no implicit widening.

The operand is evaluated once and not consumed. These operations need neither
`unsafe` nor `try`, allocate nothing, and lower through alias-safe, fixed-size
representation copies that optimizing native compilers can remove. They work
in synchronous code and async frames. They do not perform byte-order conversion
or define a wire format, and cannot reinterpret pointers, structs, enums,
classes, or booleans. General bit casting and other bit utilities remain separate
future design work.

## Structs, classes, and traits

`struct` declares a value type. It may contain fields, instance methods, static
methods, and `deinit`. Construction uses the type as a function over an object
value:

```z
const point = Point({ x: 20, y: 22 });
```

Value-struct fields may declare defaults. Omitted fields evaluate their defaults
independently for every construction; an explicit field suppresses its default:

```zs
struct RequestOptions {
  retries: i32 = 3;
  timeoutMilliseconds: i32 = 1000;
  headers: Array<String> = Array<String>();
}

const defaults = RequestOptions();
const equivalent = RequestOptions({});
const patient = RequestOptions({ timeoutMilliseconds: 5000 });
```

`Type()` is zero-argument value construction, not punctuation sugar for an
object literal. It is valid only when every field has a default. `Type({})`
spells the same all-default construction explicitly, while partial object
initializers override selected defaults. Owned defaults such as `Array<T>` are
fresh values owned and destroyed by each resulting struct. Defaults cannot
refer to `this` or sibling fields in the first tier. Class-field defaults remain
deferred; class constructors establish their fields explicitly.

Where the expected type is one value struct, the native compiler accepts the
object literal without the type name:

```zs
function send(options: RequestOptions): void { ... }

send({ retries: 5 });                              // argument
const saved: RequestOptions = { retries: 1 };      // declared type
function patient(): RequestOptions { return { timeoutMilliseconds: 5000 }; }
const pending = Option<RequestOptions>.some({});   // enum or Option payload
```

- The literal takes its type from an argument's parameter (including a
  parameter default), a declared `const` or `let`, an assignment's target, a
  `return`, or an enum or `Option` payload. Omitted fields take their defaults,
  as in `Type({ ... })`.
- The type must be a value struct without a declared constructor. A class needs
  `new Type(...)`, and a struct with a constructor needs `Type(...)`.
- With no expected type (`const options = { ... };`), or when it is a trait or
  a type parameter, the literal needs its type name. A field initializer does
  not give its type either: write `Column({ style: Style({ gap: 8 }) })`.
- Stage 0 accepts a bare literal only as an enum payload, with every field
  given.

One leading spread can derive a value from another value of the same nominal
struct type:

```zs
const resized = WindowOptions({
  ...defaults,
  width: 1200,
});

const copied = WindowOptions({
  copy ...saved,
  title: "Copy",
});

const installed = WindowOptions({
  move ...pending,
  title: "Installed",
});
```

The source must be a named local with the exact constructed type, including
generic arguments. Arbitrary spread expressions are not accepted in the first
tier. The spread is evaluated once, appears before every explicit field, and
supplies all fields not explicitly overridden. Explicit fields are evaluated
afterward in source order and win over their spread counterpart. Because the
source is a complete value, defaults do not run during spread construction.

| Form | Retained fields | Source afterward |
| --- | --- | --- |
| `...source` | ordinary cleanup-free copies and shared identities | available |
| `copy ...source` | explicit Z copies; every retained field must support `copy` | available |
| `move ...source` | ownership transfers; the struct must carry unique ownership | entirely unavailable |

Capability checks apply only to retained fields. Overriding a move-only field
therefore does not prevent `copy ...source`, because that source field is never
copied. Explicit copy follows Z's ordinary copy semantics, so a shared class
identity is never deep-cloned: `copy ...source` retains a class field's
identity, as `...source` does. (Stage 0 rejects that field unless it is
overridden.) A move spread is
intentionally whole-source consumption rather than a partial move: retained
fields transfer, while overridden cleanup-bearing source fields are destroyed
exactly once. Cleanup also remains correct if evaluating a later override exits
before construction completes.

A `move this` value-struct method may also transfer its sole
ownership-bearing field:

```zs
struct Registry {
  handlers: Map<String, Handler>;

  function finish(move this): readonly Map<String, Handler> {
    return this.handlers.freeze();
  }
}
```

The field transfer consumes the whole receiver and disables its cleanup guard;
the returned value now owns that storage. The first tier rejects this extraction
when the struct defines custom `deinit` or another field also needs cleanup.
Those shapes require a future general partial-move model; Z never leaves an
aggregate responsible for emptied owned storage.

Nested Z-owned resources are supported, including `String`, collections,
options, enums, classes, and Z structs that define `deinit`. The first tier
rejects spreading an outer struct that defines its own custom `deinit`, because
field-wise reconstruction could violate its aggregate invariant. It also
temporarily rejects nested native C++/Swift/foreign value storage until native
relocation and destruction participate in this lowering.

Multiple construction spreads are deferred until Z defines per-spread
capability and left-to-right conflict rules. Object-rest destructuring is a
separate future design: `const { foo, ...rest } = value` needs either a named
nominal remainder type or an intentionally designed anonymous remainder record.
No syntax or type model for either extension is locked by this tier.

An optional struct field uses `?` after its name. It describes optional
presence, not a nullable Z value:

```zs
struct WindowOptions {
  url: String;
  title: String = "Z App";
  icon?: Image;
  parent: Option<WindowHandle>;
}
```

The declaration `icon?: Image` stores `Option<Image>` and behaves as though it
had an implicit `Option.none` default. Omitting `icon` therefore constructs
`none`. Supplying a direct `Image` contextually constructs `some(image)`, with
the same ownership transfer that an explicit `Option.some(image)` would
perform. Supplying an already constructed `Option<Image>` is also valid.

```zs
const withoutIcon = WindowOptions({
  url: "https://example.com",
  parent: Option.none,
});

const withIcon = WindowOptions({
  url: "https://example.com",
  icon: move loadedIcon,
  parent: Option.none,
});
```

The field shapes are deliberately distinct:

| Declaration | May be omitted | Stored type |
| --- | --- | --- |
| `url: String` | No | `String` |
| `title: String = "Z App"` | Yes; evaluates the default | `String` |
| `icon?: Image` | Yes; becomes `none` | `Option<Image>` |
| `parent: Option<WindowHandle>` | No; the caller supplies `some` or `none` | `Option<WindowHandle>` |

`field?: T` cannot also declare an explicit default because optional presence
already supplies the `none` default. Native Z values remain non-null:
`Option<T>` is Z optionality, while `T | null` primarily represents honest
nullable foreign values.

An `Option` of an ARC class, an Objective-C reference, a `Weak<T>`, a function
value, or a sending channel endpoint (`Sender<T>`, `SyncSender<T>`) is shared
like the value it holds (native compiler only). Reading, passing, plainly
spreading, or capturing a stored one retains its payload, and matching a field
or element by value lends the payload in place; the source stays usable and
every holder releases its own reference. A by-value match on a local still
consumes it. `copy` still does not apply, and `move value` still transfers:

```zs
struct Panel {
  title: Label;      // a class
  badge?: Label;     // Option<Label>
}

const title = panel.title;      // shares the Label
const badge = panel.badge;      // shares the Label when present
const again = Panel({ ...panel });
show(panel.badge);              // by value: retains for the call
```

A struct that holds an Objective-C reference, directly or in an `Option`,
cannot be spread.

Stage 0 treats `Option<T>` as a unique owner for every `T`: it rejects these
reads with `Z0204` and requires `match (in panel.badge)`, `panel.badge?.member`,
or `view panel.badge` instead.

Optional chaining conditionally reads an immutable member or calls an immutable
method. Its receiver may be an `Option<T>` or a nullable foreign reference:

```zs
const userId = dashboard.activeSession?.userId;          // Option<i32>
const selection = dashboard.activeSession?.selection();  // Option<i32>, flattened
dashboard.activeSession?.report();                       // void; absent is a no-op
```

An ordinary result is lifted to `Option<U>`. If the member or method already
produces `Option<U>`, the result stays flat rather than becoming
`Option<Option<U>>`. Chaining composes through that rule:

```zs
const scale = dashboard.activeSession?.display()?.scale;
```

Stored cleanup-bearing values are not implicitly copied. Reading a stored
`String`, move-only struct, or other cleanup-bearing field through `?.` produces
`Option<view U>` tied to the named receiver owner. A method that constructs and
returns a fresh owned `U` instead produces `Option<U>`:

```zs
const title = dashboard.activeSession?.displayName;  // Option<view String>
const label = dashboard.activeSession?.summary();    // Option<String>
```

A stored `Option<U>` field with cleanup lends its payload, so the result stays
flat as `Option<view U>`: none when either the receiver or the field is
absent. The native compiler runs this for struct, enum, `String`, and
collection payloads; a class-reference payload, a class-reference field, and a
nested `Option` are a located `Z1000` there. Stage 0 rejects binding such a
field (`Z0204`):

```zs
const nickname = dashboard.activeSession?.nickname;  // nickname: Option<String>
                                                     // gives Option<view String>
```

While such a view is live, its owner cannot be reassigned, mutated, or moved
(`Z0205`).

A method declared to return `view U` likewise produces `Option<view U>`, but
the optional receiver must have a stable named owner. The view's provenance is
tied to that binding:

```zs
const shelf = makeShelf();
const current = shelf?.current();  // Option<view Book>, tied to shelf

const invalid = makeShelf()?.current(); // rejected: temporary owner
```

Optional chains are value-producing conditional access, never lvalues.
`value?.child = replacement` and nested targets such as
`value?.child.name = "updated"` are rejected. Use an explicit `match` to unwrap
the receiver before mutation.

Throwing behavior is preserved rather than swallowed. For a method returning
`U throws E`, absence is a successful `none`, while a call on a present receiver
may still fail with `E`:

```zs
const loaded = try dashboard.activeSession?.loadSummary();       // Option<String>
const observed = attempt dashboard.activeSession?.loadSummary(); // Result<Option<String>, E>
```

The first tier is an immutable conditional borrow. Calling an `inout this` or
`move this` method through `?.` is rejected; use an explicit `match` when
mutation or ownership transfer must be visible. The receiver is evaluated once.
Nullable native receivers keep their native null representation, and ordinary
`Option<T>` uses its existing niche or tag-plus-payload representation.
The receiver stays borrowed until the member is read or the call returns, so
inside an async function a call's arguments cannot `await`; bind the awaited
value first. An async method cannot be called through `?.`; match on the
receiver and await the call in the `some` arm. The native compiler runs
optional chains inside async functions; Stage 0's Phase-1 async frames check
them and report that execution is deferred.

`??` gives the payload of an `Option<T>` or of a nullable imported
Objective-C reference `T | null`, or a fallback `T` when there is none:

```zs
const port = config.port ?? 8080;               // port: Option<u16>; gives u16
const name = session?.displayName ?? "guest";   // view String
console.log(`Hello ${saved ?? "guest"}`);       // saved: Foundation.NSString | null
```

The left side is evaluated once, and the fallback only when the left side is
absent. `??` is right-associative: `a ?? b ?? c` is `a ?? (b ?? c)`, so `b` may
itself be optional only when another `??` follows it. It has the precedence of
`||`, and, as in TypeScript, mixing it with `||` or `&&` needs parentheses:
`(a ?? b) || c` or `a ?? (b && c)`.

A stored payload with cleanup is lent, as `?.` lends one. With
`nick: Option<String>`, `nick ?? "anon"` is a `view String` tied to `nick`, so
the fallback must outlive the result too: a literal or a stored value, whose
owner the view is then tied to as well (anything else is `Z0206`). While the
view is live, neither owner can be reassigned, mutated, or moved (`Z0205`). A
payload the left side made, such as the `Option<String>` a call returns, is
taken instead: the result is an owned `String`, and the fallback must be owned
too. A cleanup-free payload, such as a number, is a plain value:

```zs
const shown = nick ?? "anon";            // view String, tied to nick
const loaded = load() ?? loadDefault();  // String; loadDefault() runs only when load() gives none
```

An `Option` of a shared identity (an ARC class, an Objective-C object, a
`Weak<T>`, a function value, or a `Sender<T>` or `SyncSender<T>`) gives a
shared reference, as a plain read does. A stored payload or fallback is
retained and its source stays usable; a payload or fallback the expression
made is taken. Either way the result is an ordinary owned reference that can
be stored, returned, or outlive the source:

```zs
const badge = panel.badge ?? placeholder;  // Label; panel.badge keeps its own reference
const onClick = options.onClick ?? noop;   // () => void
```

`??` is native-only: Stage 0 does not parse it. The native compiler does not
yet run a fallback that holds `try`, `await`, `task`, or a value-producing
block such as `if`, `match`, a loop, or `unsafe` (located `Z1000`); match on
the left side instead.

`class` declares an ARC-managed reference type with identity. Construction uses
`new`; copying a class reference shares the instance:

```z
const session = new Session({ id: 42 });
const same = session;
```

A class a call or `new` made lives until the end of its statement, so its
members read as a named binding's members do: a cleanup-free or shared field is
read directly (`make().count`, `make().box.n`), and an owned field may be
borrowed for the statement (`console.log(make().title)`) or copied out
(`copy make().title`) but not moved out. The native compiler
implements this; Stage 0 requires a named binding first. A struct a call made
still has to be bound before one of its cleanup-bearing members is borrowed.

Field visibility is separate from storage and ownership: struct and class fields
are public unless marked `internal` or `private`. `internal` grants the owning
manifest-defined package access; `private` grants only the declaring aggregate.
Explicit struct field initialization follows that visibility too: a private
field may be supplied by a static factory on the struct, not by an outside
caller. Outside callers may still omit a private field with a declared default.
A user class constructor may establish invariants and may throw. Constructors
use the same visibility words:

```zs
export class Session {
  private readonly id: u64;

  internal constructor(id: u64) {
    this.id = id;
  }

  static function createForTests(id: u64): Session {
    return new Session(id);
  }
}
```

An omitted or `public constructor` is callable wherever the class is visible.
An `internal constructor` is callable only from the exact manifest-defined
package. A `private constructor` is callable only inside its declaring class,
including a static factory. The class can still cross a public API as a named
type; public metadata and external editor call surfaces omit an inaccessible
constructor signature. A class may declare several constructors when each is
marked `overload`; see [Overloading](#overloading). Constructors remain
class-only; value structs continue to use `Type(...)` construction.

`trait` is a nominal behavior contract; a struct or
class opts in with `implements`. Traits do not imply inheritance. A trait name
can also be a type: see [Trait values](#trait-values).

Imported Objective-C protocols use the same nominal `implements` list. A
protocol method keeps an ordinary Z-local name and attaches its native selector
after the result:

```zs
class TableController implements AppKit.NSTableViewDataSource {
  function rowCount(
    in tableView: AppKit.NSTableView
  ): isize as "numberOfRowsInTableView:" {
    return 0;
  }
}
```

The selector is declaration evidence, not a stringly typed runtime lookup. The
compiler verifies that it belongs to an implemented protocol, or to a protocol
that one extends, and checks its parameters and result against Clang's SDK
declaration. Protocol callbacks are synchronous and non-throwing in the first
tier. The editor offers unimplemented selectors as complete method scaffolds
and identifies required versus optional requirements.

An Objective-C protocol-qualified callback parameter uses the imported
protocol as its Z type:

```zs
function start(
  in webView: WebKit.WKWebView,
  in task: WebKit.WKURLSchemeTask
): void as "webView:startURLSchemeTask:" {
  task.didFinish();
}
```

It is a borrowed synchronous capability in the current tier. It must use `in`
and cannot be stored, returned, or carried across `await`.

A field marked `readonly` is initialized during construction and cannot be
assigned or mutated afterward:

```z
class Configuration {
  readonly name: String;
  readonly retries: i32;
}
```

Prefixing an aggregate applies the same rule to all of its stored fields:

```z
readonly struct Coordinate {
  x: i32;
  y: i32;
}

readonly class Configuration {
  name: String;
  retries: i32;
}
```

This is shallow binding immutability. A field cannot be reassigned through the
aggregate, but a referenced value is not recursively frozen merely because its
field is readonly. In particular, an ARC class stored in a readonly field may
still expose mutable methods; the field keeps the class identity stable while
the class owns its internal state. Value structs and owning collections stored
directly in readonly fields remain immutable through that path. Executor and
exclusivity rules still apply to every class method call. Deep cross-thread
shareability is a separate recursive compiler proof. Constructors may initialize
readonly fields while establishing the value's initial state.

Collections can also carry `readonly` in the type position. The two positions
express different contracts:

```z
class Router {
  readonly handlers: readonly Map<String, Handler>;
}
```

The first `readonly` prevents replacing `handlers`; the second removes the
Map's structural mutation surface. `readonly Array<T>`, `readonly Map<K, V>`,
and `readonly Set<T>` remain owning values with deterministic cleanup. They are
not views and do not add reference counting. A deeply readonly class may share
such storage across threads when every reachable element is also shareable.

When every reachable field is similarly immutable and safe to destroy on any
thread, Z infers the class as shareable and uses atomic ARC for its references.
Mutable collections, mutable receiver methods, unannotated custom `deinit`, and native
identity without a threading contract prevent that inference. The type arguments of a
generic class count as what its fields hold: threads share a `Box<String>`, but not a
`Box<Array<i32>>`.

## Ownership capabilities

Capabilities are written before the binding because they describe how the
callee may use the argument:

| Capability | Callee contract | Caller spelling | Typical use |
| --- | --- | --- | --- |
| value/default | receives ownership or an ordinary copy/share according to the type | `use(value)` | transfer a unique value; share a class |
| `in` | read-only, non-escaping borrow | `inspect(value)` or `inspect(in value)` | inspect without transfer |
| `inout` | exclusive, initialized mutable borrow | `mutate(inout value)` | mutate caller-owned storage |
| `out` | exclusive write into possibly uninitialized storage | `fill(out value)` | initialize caller storage |
| `move` | declaration or closure explicitly consumes captured/receiver ownership | `consume(value)`; `move () => ...` for a closure | consuming captures and receivers |

Function declarations and function types include the same capabilities. This
keeps callbacks and ordinary functions substitutable.

`inout` and `out` hand over the variable itself, so its type must be the
parameter's own. A value that would convert for an ordinary parameter doesn't
here, because the function may store any value of the parameter's type:

```z
function clear(out link: Foundation.NSURL | null): void { link = null; }

let home: Foundation.NSURL = start;
clear(out home);                       // rejected: home can't be null

let link: Foundation.NSURL | null = start;
if (link != null) {
  open(link);
  clear(out link);                     // accepted; link may be null from here on
}
```

The same holds for a class and one that it extends, for a trait and a type that
implements it, and for a function type that throws and one that doesn't. An
`inout Slice<T>` still takes an array, since it borrows the array's elements and
can't replace the array.

`instanceof` proves what a variable holds, not what it is: inside
`if (shape instanceof Square)`, `shape` can go to an `inout Shape` parameter, not
to an `inout Square` one, and it's a plain `Shape` again after the call. A
variable that a closure borrows after such a check can't be handed over that
way, because the closure counts on what the check proved. A `move` closure takes
its own copy.

An inline dynamic Array may be borrowed by a synchronous call without a
user-authored local:

```z
function sum(in values: Array<i32>): i32 {
  return values[0] + values[1];
}

const answer = sum(Array<i32>(20, 22));
```

Z materializes one hidden owned Array, passes a read-only pointer for the call,
and destroys that Array immediately after the result is secured. This is a
call-scoped convenience, not an escaping borrow or ARC allocation. Templates and
struct literals get the same treatment, including struct literals that own
cleanup:

```z
const size = measure(Options({ title: "Import", tags: Array<String>("json") }));
```

So does a function passed by its own name, as in `call(eight)`. In the native
compiler an async call needs a function value bound to a `const` first (`Z0704`).

In the native compiler a header function's `in` parameter also borrows a C
handle or record that the argument itself makes, as in
`pen_width(pen_open(3))`, and its release runs after the call. A Z function
needs such a value bound to a `const` first.

Arguments run left to right, and the temporary is made at its own place among
them. It is destroyed exactly once after the call, including when the call
throws. An operand that `&&`, `||`, or `?:` skips creates no temporary. This
applies to function, method, and constructor calls and to calls through
function values, and to a text or a key that a built-in method only reads, as in
`buffer.append(describe(item))` and `seen.has(key(3))`. A directly awaited call
keeps the temporary in the task frame until the child completes; a hot `task`
child still requires named, address-stable storage. `inout`/`out` still require
explicit mutable caller storage.

Within one call, borrows and moves of the same storage must not overlap unless
all are read-only (`in`). A by-value argument that copies takes no part in
this: the copy of a cleanup-free value (a number, a `boolean`, or a value
struct, enum, `Option`, or fixed array built only from those) is complete before
the callee runs, so it cannot observe or disturb a borrow of the storage it was
read from.

```z
values.push(values[0]);             // the element is copied, then pushed
flags.appendRepeated(OFF, wanted - flags.length);
counter.add(counter.step);          // inout receiver, copied field
raise(inout account, account.rate); // inout argument, copied field
```

A by-value argument that moves (its type has cleanup), that shares ARC identity
(a class reference), or that carries a stored view keeps its loan, and
overlapping it with an `in`, `inout`, `out`, or `move` use of the same storage
is rejected: `resource.merge(resource)`, `node.children.push(node)`. Bind an
explicit `copy` first when an independent value is what the call needs. The
rule is the same for the built-in collection methods as for methods and
functions declared in Z. Inside a generic function the rule is applied to each
instance with its type arguments settled: a value of a type parameter is a copy
in an instance where that type copies.

Overlap follows the field path: `inout state.counter` and `in state.limit` are
disjoint, and an element of a collection keeps the field path before its first
index, so `this.strings[target].append(this.small.slice(0, count))` is accepted
while two elements of one collection (`this.strings[a]` and `this.strings[b]`)
still overlap, since their indexes are not compared.

What a call borrows stays borrowed until the call is done, so a later argument
may not change or move it either, however deep the change is. A method borrows
its receiver, and `==`, a template, and an index borrow what is written before
the change in the same way. A number is copied when it is read, unless it is
passed to an `in` parameter, and comparing two objects with `==` keeps the one
read first:

```z
same(items[0], put(inout items));
//                       ^ cannot change "items" here: this call is still using "items[0]"

const added = put(inout items);     // make the change in its own statement first
same(items[0], added);
```

Cost: none. The check is compile-time only, and an accepted copy is the copy
the by-value parameter already made.

A call keeps the class objects it uses until it returns, also when the code it
runs replaces the field or element they came from:

```zs
class Button {
  click: () => void;

  function press(): void {
    this.click();              // may give `this.click` another function
  }
}
```

The function that runs is released only after it has returned. Stored
functions, trait values, Mutexes, and shared C handles are kept as class objects
are, wherever a call reads one: what a method runs on, also after `?.`, what is
passed to an `in` parameter, and the object whose field or element is lent,
`app.page` in `print(app.page.title)`. A `for` keeps its item for the pass and a `match` its
payload for the arm, when it is one of these, and both keep the object they read
from: `app.page` in `for (const row of app.page.rows)`. A `for` over a stored
iterator or generator keeps it for each step alone, as the next pass steps what
the place holds then. An awaited call and a task keep what they are lent in the
same way, until they are done or cancelled.

Only the object is kept, not what its fields contain. An item or a payload of
another type, such as a `String` or a struct, is read where it is stored. A
program that changes that collection or field while it is still being read stops,
and names both lines:

```zs
class Log {
  lines: Array<String>;

  function clear(inout this): void {
    this.lines = Array<String>();
  }
}

function print(log: Log): void {
  let same = log;
  for (const line of log.lines) {
    same.clear();
    console.log(line);
  }
}
```

```
Z runtime error: log.zs:5: this changes "lines", which the loop at log.zs:11 is still reading
```

A read ends when nothing uses it anymore, so the same loop is correct with the
two statements in the other order:

- a loop reads its item until the item's last use in each pass
- a `match` reads its payload until the payload's last use in the arm
- a `view` local and a map lookup read the place they came from until the
  local's last use, and keep the object it is in until then. So does a `match`
  written directly on a lookup, for the value it found
- a call that gets the last use by value is done with the read once its
  arguments are ready, so `log.replace(copy line)` may change `lines`
- a branch that ends in `return`, `throw`, `break` or `continue` doesn't count
  the uses that come after it
- an expression reads the items, fields and `view`s it has already reached until
  it is done with them, so `show(log.lines[0], shrink(log))` stops when `shrink`
  removes the line
- a call reads what it is lent with `in` until the function it runs last uses
  it, or until it returns when the compiler doesn't know that function
- an awaited call and a task read what they are lent until they are done or
  cancelled
- a map's `update` needs the map to keep its entries where they are until its
  closure returns

Releasing something at the end of a block can change what is being read as well.
The last reference to an object runs its `deinit`. A worker or a `TaskScope` that
the block still holds is waited for, and the main thread can run other work
meanwhile. Neither may change what is still being read.

A generator keeps a read while it waits in `yield`: the code that asks for the
next value must not change what the generator uses after the wait. An item whose
last use is in the `yield`, as in `yield copy line`, is done with before it.

Take a `copy` first to use the old value after a change. Adding to a list, a set
or a map during a loop over it is allowed, and the loop visits the new items. A
call that is lent one of the list's items, or the list as a `Slice`, is
different: adding can move the items, so it counts as a change. So does a map
lookup that is still in use. The check covers the whole field:
replacing `lines[3]` is a change of `lines`. Assigning a number frees nothing
and is never one.

A method that changes its struct, and a function with an `inout` parameter, work
on the storage itself. While one runs, other code may change that storage too:
only the loops, matches and calls inside it are reads. If the storage is an item
of a list, or a `Slice` of one, the list has to keep its items where they are
until the call returns, and what the call changes is a change of the list.

The compiler checks a read only when something that can run during it may change
the same storage. Every other read costs nothing. A checked read adds its address
to a list that the thread keeps and takes it out again. A change that can break
one looks through that list, which is empty most of the time.

Cost: the reference count goes up once and down once for each object read from a
field or an element. One that a local, a parameter, or `this` names needs
nothing: that name already keeps it for the call.

For ARC classes, `inout` applies to the shared object identity rather than only
to one variable spelling. Direct aliases are tracked without a runtime check:

```z
let document = new Document({ title: "Draft" });
const inspector = document;

publish(inout document);       // bounded exclusive operation
console.log(inspector.title);  // the alias is available again afterward
```

Passing `inspector` into that same call as another `in`, `inout`, value, or
`move` use is rejected because both bindings name one ARC object. This first
local-uniqueness tier follows direct local copies and assignments. It also
follows an explicitly initialized direct class field of a local value struct:

```z
const context = Context({ application: document });
publishAndInspect(inout document, context.application); // rejected
```

Projecting that field into another local preserves the same identity, and
replacing a mutable direct field updates the evidence. A context holding a
different class instance remains valid. This is compile-time call-exclusivity
evidence only: it adds no runtime metadata and does not make the stored class
locally contained for class-field `view` projection. Spread, nested aggregate
paths, collections, general returned aggregates, and suspension remain
conservative boundaries except for one audited direct-return shape. A
synchronous, nonthrowing, nongeneric free function whose body contains only
blocks, `if` branches, exhaustive statement-form `match`, and direct
value-struct returns preserves class
parameters placed into direct class fields when every reachable return agrees:

```z
function contextFor(in application: Application): Context {
  return Context({ application });
}

let application = new Application({ name: "Primary" });
const preview = new Application({ name: "Preview" });
const context = contextFor(preview);
publishAndInspect(inout application, context.application); // distinct: accepted
```

Calling `contextFor(application)` instead preserves the shared identity and the
same exclusive call is rejected. An early `if` return followed by a final
return, or an exhaustive `if`/`else if`/`else`, receives the same summary when
all returns map each field to the same parameter. Exhaustive statement matches
follow the same rule, including arms with non-shadowing payload bindings. A
payload binding that shadows a function parameter with the same spelling
withholds the summary rather than confusing the two identities. The summary crosses
source-module boundaries and adds no source syntax or runtime provenance. A
local statement, disagreeing branch, spread, throw, async effect, generic
parameter, different return source, or indirect initializer makes the result
opaque again. An opaque direct class
field is treated as potentially aliasing any other class identity in the same
exclusive call; only precise construction evidence restores independence. A
direct inline closure passed to the call also contributes its captured ARC identities:
capturing `inspector` in a callback beside `inout document` is rejected because
the callback may run before the synchronous call returns. Provenance through
arbitrary function results, previously stored callable environments, and
broader aggregate shapes remains conservative work; cross-thread mutation
continues to require `Mutex<T>` or executor isolation.

This tier does not yet analyze a value-producing `return match (...) { ... }`;
that shape composes return-expression provenance rather than statement control
flow and remains opaque.

Closure capture preserves the distinction between a class binding and its
instance. An owned `const` class reference may still invoke an `inout this`
method from a synchronous closure because the reference itself is not replaced.
An immutable `in` borrow may not gain mutable instance access by being captured,
and assigning a new reference to a captured binding still requires `let`.

Fixed-layout value structs also permit capabilities to project through direct
field paths:

```z
struct Point {
  x: i32;
  y: i32;
}

function adjust(inout x: i32, inout y: i32): void {
  x = x + 1;
  y = y - 1;
}

let point = Point({ x: 20, y: 22 });
adjust(inout point.x, inout point.y);
```

The two writable loans are accepted because `x` and `y` are disjoint stored
fields. Repeating `point.x`, or combining `inout point` with
`inout point.x`, is rejected. The same projection is available to explicit
`in` calls. It does not allocate, construct a reference object, or insert a
runtime alias check; C lowering passes the two field addresses directly.

This first projection tier is synchronous and follows named fields through
value structs only. `out` still initializes a complete binding. ARC class
fields and mutable method receivers, dynamic indexes, array-to-Slice projection,
and any borrow that crosses async suspension remain conservative because their
address or alias stability needs stronger proof.

For synchronous ARC class output, a callee may fill either a fresh `let` binding
or an existing one. Passing an existing binding with `out` releases that
binding's former reference before the call; other aliases keep their ordinary
ARC lifetime. Repeated assignments inside the callee release the prior output,
and the final output belongs to the caller. The same rule applies when output
is forwarded through another function or method, or a binding is reinitialized
after `move`. Output preparation follows normal expression evaluation, including
short-circuiting. It does not allocate an extra owner or weaken definite
initialization. Throwing Z functions with `out`, `out` closure parameters, and
ownership-bearing async output remain outside the current tier.

### Callable thread contracts

An ordinary function value is executor-local. When a callable may be stored in
a shared graph and invoked concurrently from arbitrary registered threads, its
type states the stronger contract explicitly:

```z
import { thread } from "std/thread";

type Handler =
  @thread(any) (in message: Message) => i32 throws RouteError;

@thread(any)
function route(in message: Message): i32 throws RouteError {
  return message.value;
}

const offset = new Offset({ value: 20 });
const handler: Handler = move (in message) => message.value + offset.value;
```

`@thread(any)` does not create a thread, schedule work, or hop executors. It
is a semantic promise that the callable may be invoked concurrently wherever
its owner is valid. Z therefore uses atomic ownership for a capturing closure's
environment and recursively checks every capture. The first tier accepts
primitives, immutable owned snapshots, frozen collections, deeply readonly ARC
classes, `Mutex<T>`, Objective-C objects whose class is marked safe to share, and
other values already proven shareable. Mutable,
borrowed, view, weak, native-without-contract, and main-thread-bound captures
are rejected.

A thread-any callable may be passed to an ordinary executor-local function
type; the reverse is rejected because it would erase the stronger capture and
ownership proof.

A stored callable may instead preserve main-executor isolation:

```z
type LifecycleOperation = @thread(main) () => i32;

@thread(main)
function prepareWindow(): i32 {
  return 42;
}

struct LifecycleEntry {
  start: LifecycleOperation;
}

@thread(main)
function main(): i32 {
  const operation: LifecycleOperation = prepareWindow;
  const entry = LifecycleEntry({ start: operation });
  return entry.start() - 42;
}
```

`@thread(main)` on a function type also schedules nothing by itself. It
preserves the proof required to construct, invoke, store, and destroy the
callable environment; an off-main async caller hops the call with `await`, as
for a `@thread(main)` function. Aggregates containing such a callable inherit
main lifecycle affinity. A `@thread(any)` callable may satisfy a
`@thread(main)` destination, but a main-only callable cannot be weakened to an
ordinary executor-local type or transferred to a worker, except natively as an
opaque capture. Contextually typed `move` closures receive main proof in their bodies,
so they may safely capture and use main-isolated state.

Stored async operations use the same function-type shape with an explicit
`async` prefix:

```z
type AsyncHandler =
  @thread(any) async (in invocation: ServiceInvocation) => ServiceOutcome
  throws ServiceError
;

const handler: AsyncHandler = async move (in invocation) => {
  return try await dispatch(in invocation);
};
```

Constructing or storing `handler` does not start work. Calling it beneath
`await` starts one child task on the current executor and joins that child at
the await point:

```z
const outcome = try await handler(in invocation);
```

A bare call is rejected because it would neither acknowledge nor own the async
work. `async`, parameter capabilities, `throws`, and the executor contract are
all part of the callable type; a synchronous closure cannot silently satisfy an
async destination. Capturing async closures own their environment through ARC,
and `@thread(any)` applies the same recursive shareability proof used by
synchronous callables.

A contextually typed async closure runs through a direct `await` or as a hot
structured task:

```z
async scope {
  const pending = task handler(in invocation);
  doOtherWork();
  const outcome = try await pending;
}
```

The task has the callable's exact `Task<T, E>` contract. Await transfers its
result or typed error, `await pending.cancel()` consumes the handle after child
cleanup, and scope exit joins an unobserved child. An `in` argument captured by
a hot child task must currently come from named storage inside an explicit
`async scope`, keeping its address stable and its owner live through every exit.
For a sequential direct await, a fresh aggregate constructor may be passed
directly: Z materializes an address-stable owner in the parent task frame and
cleans it after child teardown. Named async-function conversion remains staged.

Synchronous block callbacks execute in both compilers with their own return and
error context. A callback returning `String` inside an `i32` function still
returns `String`; its `throws E` does not inherit the parent's error type.
Ordinary returns, selecting match arms, nested `try`, and invocation-local
cleanup preserve this boundary. By-value parameters are owned by the invocation
and destroyed unless their ownership has been transferred. Owned `move`
expression and block callbacks mutate their retained environment directly;
invocation does not reset their captures to temporary snapshots. Borrowed
cleanup-free environments remain stack-backed and nonescaping.

The native compiler executes completed expression closures and the
first honest suspension shape: a void closure consisting of one direct
`await scheduler.yield()`. That closure owns a heap frame, yields to a local
FIFO executor on its first poll, resumes on its second poll, and then completes.
For the first bounded linear `async main` shape, the enclosing Z function now
also owns a heap frame. Its callable local remains live in that frame while the
dynamic child is suspended; completing the child requeues the parent task, and
the resumed parent transfers the child result, destroys the invocation, and
then cleans its local. One ordinary local may also live in that parent frame,
cross into the stored callable as its single argument, and be used again after
the parent resumes. Cleanup-free values cross by value. An ownership-bearing
value crosses as `in`, so the frame remains its sole owner while the child sees
an address-stable borrow. Such storage carries a live bit: normal completion
destroys it once after the return expression, while destruction of an
unfinished frame also cleans it. The generated poll function exposes the local
only during each active poll; its storage remains in the heap frame while the
child owns the executor turn. The frame ABI also propagates cancellation: a
parent request marks its suspended child, the child reaches a cancelled terminal
state at its next poll, and its waiter wake-up lets the parent destroy the
invocation and live owners. Destroying unfinished work first unlinks its frames
from the executor queue.

The next fixed-point tier generalizes that mechanism to a direct async adapter:

```z
async function relay(
  operation: Operation,
  in request: Request
): Response {
  return await operation(in request);
}
```

The adapter's heap frame owns `operation`, keeps `request` as an address-stable
borrow, starts the dynamic child on the current executor, and becomes its
waiter. Child completion requeues the adapter; cancellation is forwarded to the
child; and cleanup transfers or destroys each owned argument and result exactly
once. Locals, loops, and matches surrounding that await remain a later native
frame-planning tier rather than falling back to a nested blocking executor.
The same body may be a non-consuming ARC class method. In that form the parent
frame also retains the receiver until the child has completed or cancellation
cleanup has finished.
Straight-line local declarations before the tail await are also preserved in
that method frame. This permits an owned request or adapter value to be built
locally and lent to the child without exposing a lifetime annotation in Z.
Non-suspending loops and branches may precede the tail await. An early branch
can complete the parent with an immediate result while the other path proceeds
to the child suspension. The method may also end in a consuming enum match that
extracts one owned async callable. The selected payload moves into guarded frame
storage before the child starts; non-selected arms may return immediately. This
is the executable fixed-point shape used by a frozen service registry's
`Option<AsyncServiceHandler>` lookup.
The same bounded shape is available to an async free function, including
cleanup-bearing prefix locals retained until the selected child finishes.
One awaited non-consuming ARC method result may also initialize a local in a
direct async free function. The local and method receiver live in the heap frame
while the child is pending; after completion, ordinary synchronous control flow
may inspect, transform, return, or move the local without another source-level
lifetime marker.
An expression-bodied captured async closure may directly await a non-consuming
ARC method as well:

```z
function handler<T: Service>(service: T): Handler {
  return async move (in request: Request): Response =>
    await service.invoke(in request);
}
```

The closure remains cold. Calling it starts a child frame on the caller's
executor; its captured environment and borrowed arguments remain alive until
the method completes or cancellation finishes unwinding the child.

The expression body may retain a fallible child as an ordinary result:

```z
type Operation = @thread(main) async () => Result<Value, OperationError>;

const operation: Operation = async () =>
  attempt await loadValue();
```

The stored callable is infallible at its outer boundary: invoking it produces
one `Result<Value, OperationError>`. Its child task's existing result storage is
transferred into the callable frame without an additional allocation or nested
result. A closure whose type declares `throws` may instead propagate the
failure to its caller with `try await`, alone or inside a larger expression.

The fixed-point emitter now reuses that same frame for the first public
callable-backed task shape inside an unnamed `async scope`. A stored
nonthrowing void callable may start one hot `Task<void>`, borrow one named owner,
and then be consumed through either `await pending` or
`await pending.cancel()`. Ordinary await treats child cancellation as structural
parent cancellation. Explicit `cancel()` requests child cancellation and joins
it, then resumes the parent normally so it may reuse the borrowed owner before
exactly-once cleanup. This is a real stackless executor path, not a blocking
imitation. Typed task results/errors, implicit scope-exit join, multiple
children, named scopes, multiple locals/arguments, and broader enclosing control
flow remain Stage-0-only or staged in the fixed-point emitter.

An untyped uninitialized binding is accepted only when its first initializing
use is a typed native `out` call:

```z
let database;
try sqlite.sqlite3_open(":memory:", out database);
```

The imported `T **` contract determines the binding's `T *` type. If no such
call initializes the binding, Z asks for an explicit type annotation instead of
leaving an implicit undefined value.

Borrow lifetimes are inferred and lexical. Safe code does not expose general
lifetime parameters. Ordinary borrows cannot be retained or stored. A local
projection uses the same readable ownership vocabulary as `copy` and `move`:

```z
const node = view tree.nodes[index];
inspect(node);
tree.append(next); // valid after node's last use
```

A call that gets the last use by value may change the owner itself. Its
arguments are ready before the change, and it holds nothing of the view:

```z
const node = view tree.nodes[index];
tree.append(copy node); // node's last use
```

A branch that leaves doesn't count what it never reaches, so a guard may change
the owner before it returns:

```z
const node = view tree.nodes[index];
if (node.stale) {
  tree.clear();
  return;
}
inspect(node);
```

For a direct fixed-layout field, both semantic frontends record the selected
field path. The owner may be a value struct or a locally contained named Z
class reference. A synthesized `new Class({ ... })` identity and its direct
named aliases qualify. Arbitrary function results and classes created by a
user-defined constructor do not, because aliases may have been published
outside the lexical proof. Passing the class as an owned value, storing it, or
move-capturing it invalidates containment for every known alias.
A direct readonly class field is the safe exception. Any retained alias may
borrow or view that field because no alias can replace its storage; the named
class binding keeps the owner alive for the lexical loan. This permits shared
application-style roots to expose stable owned value snapshots without copying:

```z
readonly class Application { menu: Menu; }

const application = Application.current();
inspect(in application.menu);
```

The exception is immutable and synchronous. `inout`, a mutable direct field,
nested ARC-class projection, and suspension retain the conservative rules.
A live `view document.title` blocks replacement of `title` or mutation of the
whole `document`, while mutation of the disjoint `document.revision` field is
safe. Known local aliases of a class share the same proof: an alias cannot
replace the viewed field or call an `inout this` method while the view is live,
but it may mutate a disjoint direct field. A `const` class binding fixes the
reference rather than freezing the instance, so it may pass a mutable direct
field as `inout` unless the class itself was received through an immutable `in`
borrow.

Direct class identity stored in a local value-struct field participates in
bounded call exclusivity, but it does not qualify as locally contained identity
for a class-field `view`. Nested aggregate traversal, foreign reference
identity, dynamic indexing, escape, and suspension remain conservative
boundaries. Attempting to escape a contained
identity while one of its field views is live is rejected before the alias can
be hidden. A view remains a usable borrowed value after control-flow joins; its
owner loan ends independently at the view's proven last use.

A view declared before a loop stays borrowed if another iteration or code
after the loop can read it. An apparent last use within one iteration does not
end that loan. A view created within an iteration can end at its last use
before an invalidating mutation; the next iteration creates a fresh view.
Both frontends enforce this distinction without runtime loan tracking.

An indexed write or a non-consuming `Array` mutator retains the fixed-layout
field prefix of its owned storage. A direct view of `machine.code` can therefore
coexist with writes to `machine.registers[index]`, or with `push`, `pop`, and
`clear` on that sibling array:

```z
const program = view this.code;
let ip: usize = 0;
while (ip < program.length) {
  this.registers[0] = this.registers[0] + program[ip];
  ip = ip + 1;
}
```

This example belongs in an `inout this` method. Disjointness does not grant
mutability: immutable receivers and readonly fields remain protected. The
checker stops distinguishing paths at the first array index and does not carry
the proof through nested class identity. Views derived through an indexed owner
such as `view machine.functions[index].code` still conservatively loan the
complete named owner. Mutating the viewed array, replacing its owner, or calling
a whole-owner `inout` method remains invalid while the view is live. Indexing
continues to perform its ordinary bounds check.

`view expression` must directly initialize an inferred `const` local or a
direct retained-result field, and must project a field or indexed element from
named value storage or a direct field from a named Z ARC owner. Hover reports both
the projected `view T` and its owner. It creates a `const T *` in generated C;
there is no value copy, allocation, retain, or cleanup.

Read-only operations preserve that representation for intrinsic containers.
A local `view Array<T>` supports checked indexing, `length`, and `for...of`
iteration without copying the growable buffer. A `view String` supports
comparison, interpolation and typed console formatting, `byteLength`,
`isEmpty`, `byteAt`, `startsWith`, `endsWith`, `contains`, `byteIndexOf`,
`lastByteIndexOf`, `split`, `byteToUtf16`, `utf16ToByte` and `utf16IndexOf`
(native compiler only), the explicit owned
`copyBytes` operation, and `viewBytes`, which looks at a part of it. These
operations do not create a second lifetime:
the container or string view remains tied to the original named owner until its
last use, and mutation through the view remains invalid.

A value that holds a view, such as a struct with a `view` field, is tied to the
same owner, also inside an `Option`. It can't be assigned to a variable that
exists already, unless both look into the same owner, and a `move` closure can't
capture it: either could outlive what the view looks into.

A narrow `view T` method result may provide the same read-only projection
through owner behavior:

```z
struct DocumentStore {
  documents: Array<Document>;

  function documentAt(index: usize): view Document {
    return this.documents[index];
  }
}

const document = store.documentAt(0);
console.log(document.title);
store.open(next); // valid after document's last use
```

Module functions can express the same relationship through immutable inputs:

```z
function choose(
  preferDraft: boolean,
  in drafts: DocumentStore,
  in published: DocumentStore
): view Document {
  if (preferDraft) return drafts.documents[0];
  return published.documents[0];
}

const selected = choose(true, in drafts, in published);
console.log(selected.title);
```

The runtime result is still one `const Document *`. Because either input may
own that pointer, the compiler conservatively keeps both stores under immutable
loans until `selected` is last used. Hover reports both possible owners.

A returned `view String` holds the text's address and length instead of a
pointer to a `String`, so it can look at a part (see `viewBytes`).

The first tier is deliberately owner-tied and zero-overhead. A method producer
must be synchronous and non-throwing, borrow a value-struct receiver, and return
a direct field or indexed projection. A module producer must likewise be
synchronous and non-throwing and return an immutable `in` parameter, its field,
or an indexed element. Local producers have the same value-storage and
direct-projection restrictions. Outside the retained aggregate tier below, the
view itself cannot be annotated as storage, duplicated, stored, returned again,
or held across `await`. A module
function may also return `Option<view T>` by constructing `some` directly from
one or more immutable input projections, or by forwarding an owner-tied method
result. `none` carries no live borrow. At the call site, every possible input
owner remains immutable until the optional binding or matched payload is last
used; the runtime representation is still one nullable pointer. The view may be
forwarded to a synchronous `in T` parameter or read through an inline closure
passed to a synchronous `in` function parameter. The latter closure is
compiler-proven nonescaping and copies only the view pointer into its stack
environment; owned, stored, mutable, escaping, and async forwarding remain
rejected. Its owner cannot mutate or move before the view's last use. ARC class
owners are excluded because another alias could invalidate growable projected
storage. Parameter provenance remains direct and synchronous.

Any other `Option<view T>` return, such as a lookup in a local collection, an
optional chain on a local, or a forwarded view binding, is rejected (`Z0206`),
because the view would outlive its owner. A view method called on a value the
expression made is rejected for the same reason; bind the value first.

The native compiler also accepts a `view T` producer that returns another view
method's `view T` result on its receiver's own storage or on an immutable input
(`return this.session.shown();`), and a method that returns an
`Option<view T>` tied to its borrowed receiver by an optional chain or a view
method (`return this.active?.screen;`). The result stays tied to the same
owner. Stage 0 requires the direct projection, and `Option.some` of one, there.

A synchronous non-throwing borrowed value-struct method or module function may
retain several projections from one immutable owner in a named value struct:

```z
struct DocumentSpan {
  first: view Document;
  last: view Document;
}

struct DocumentStore {
  documents: Array<Document>;

  function endpoints(): DocumentSpan {
    return DocumentSpan({
      first: view this.documents[0],
      last: view this.documents[this.documents.length - 1],
    });
  }
}

function endpoints(in workspace: DocumentStore): DocumentSpan {
  return workspace.endpoints(); // provenance-preserving forwarding
}

const { first, last } = endpoints(in workspace);
console.log(first.title, last.title);
workspace.open(next); // valid after both destructured views' last reads
```

The returned struct is a stack value containing `const T *` fields. It adds no
allocation, retain, provenance tag, or cleanup. Every view field in one returned
instance must be written with explicit `view` and derive from the same immutable
`this` receiver or `in` parameter; different return paths may choose different
parameters, so the caller conservatively loans every possible source. The
ultimate producer constructs the value directly at `return`. A synchronous
wrapper may then return that method/function result or forward an immutable
`in` aggregate while preserving the source parameter in its callable contract.

The caller may retain the aggregate in `const`, pass it to a synchronous `in`
parameter, or object-destructure it. Each destructured view carries the same
owner provenance, so mutation becomes legal only after every resulting binding
has reached its final use. Mutable destructuring remains invalid. Returning
local storage, struct spread at the producer boundary, ARC-class methods,
`inout`/`move this`, `throws`, async suspension, nested view-bearing fields, and
storage in classes, enums, or collections remain outside this tier. The owner
cannot mutate, move, or deinitialize while any aggregate or destructured view is
still live.

When `T` already has ordinary cleanup-free copy semantics, a value context may
load an independent `T` from `view T` implicitly. This is an ordinary by-value
load from the referenced storage—not a heap allocation, retain, or clone. A
scalar is one load; a cleanup-free aggregate has its normal value-copy cost. The
result may outlive the view. Cleanup-bearing and move-only targets remain views;
obtaining an owned copy of those values requires a type-specific operation.
Binding a receiver projection without an owned type annotation still infers
`view T`, so the borrow is not silently erased.

Value-producing `match` and `if` arms are value contexts. A concise arm provides
its expression directly; a block arm uses `select`, while `return` always exits
the enclosing function:

```z
return match (in found) {
  some(count) => count;
  none => 0;
};

const adjusted = match (in found) {
  some(count) => {
    if (count < 0) return -1;
    select count + 1;
  }
  none => 0;
};
```

A cleanup-free view selected by either shape materializes as the arm's owned
value. This contextualization happens before branch types are unified, so a
`view i32` arm and an `i32` arm agree on `i32`.

A lookup that may not find a value returns `Option<view T>` without copying the
payload:

```z
function find(id: i32): Option<view Document> {
  let index: usize = 0;
  while (index < this.documents.length) {
    if (this.documents[index].id == id) {
      return Option.some(this.documents[index]);
    }
    index = index + 1;
  }
  return Option.none;
}

const found = store.find(42);
match (in found) {
  some(document) => console.log(document.title);
  none => console.log("not found");
}
```

The initial optional tier requires a direct `const` binding and
`match (in binding)`. The `some` binding inherits the receiver provenance and
is read-only; the `none` arm carries no borrow. Native lowering uses a single
`const T*`: a projected address for `some` and `NULL` for `none`. The owner may
mutate again after the optional view's last use.

A borrowed callback can expose a scoped view without returning it:

```z
function each(in visit: (in item: Item) => void): void {
  for (const item of this.items) {
    visit(item);
  }
}
```

The immutable `in` capability appears in the function type. Its call site
normally infers the borrow, while an explicit matching `in` may be written when
that makes ownership intent clearer. Mutable `inout` and initializing `out`
remain explicit at both declaration and call sites.

## Cleanup and weak references

`deinit` is deterministic, synchronous, infallible, and runs exactly once for
owned value storage or when the final strong class reference ends. Fallible
resource shutdown belongs in an explicit operation such as `close()`.

A class's `deinit` can use `this` as a method can: keep it in a local, pass it
on, or capture it in a closure. Each reference made there has to end before the
`deinit` does. One that is still held stops the program:

```z
class Desk {
  name: String;
  shelf: Shelf;

  constructor(name: String, shelf: Shelf) {
    this.name = name;
    this.shelf = shelf;
  }

  deinit {
    const desk = this; // ends with the `deinit`
    console.log(desk.name);
    let shelf = this.shelf;
    shelf.add(desk); // Z runtime error: Desk was kept by its own deinit
  }
}
```

A `Weak<T>` made in the `deinit` is expired afterwards.

Custom cleanup is thread-local unless it opts into a checked contract:

```z
import { thread } from "std/thread";

struct Resource {
  descriptor: i32;

  @thread(any)
  deinit {
    closeDescriptor(this.descriptor);
  }
}
```

Here `closeDescriptor` is an application/native helper whose call is legal off
main. The compiler checks the cleanup body and all automatic nested field
cleanup. Main-affine state, an unannotated nested deinitializer, or an
untransferable field is rejected. Foreign cleanup still needs its native
threading/ownership contract; this annotation cannot override it.

The annotation adds no scheduling or lock: cleanup runs once, synchronously on
the thread releasing the final owner. It permits uniquely owned resources to
move across threads and participate in `Mutex<T>` ownership. A class still
needs a deeply readonly/shareable graph for shared cross-thread identity;
`@thread(any) deinit` alone does not make a mutable class shareable. Move-only
values remain move-only. As with ordinary cleanup, the body cannot suspend or
propagate errors, and native superclass destruction cannot be opted into this
contract.

`weak value` creates a non-owning `Weak<T>` for a class. `upgrade()` either
returns a strong reference or throws `WeakExpired`. Weak references are the
cycle-breaking tool; cycle collection remains a separate runtime concern.
The fixed-point runtime uses a zeroing control shared by copied `Weak<T>`
handles: final strong release clears the control before `deinit`, while a
successful upgrade creates a new strong owner. Ordinary and concrete generic
class identities use the same mechanism.

In the native compiler the target can also be any Objective-C object: an
imported class (`Weak<AppKit.NSView>`), a native subclass, a protocol value
such as the `WebKit.WKURLSchemeTask` a handler callback receives,
`objc.Object`, or an `objc.Adapter<P>`. Each such handle holds an ARC weak slot
that the Objective-C runtime clears when the object deallocates, so `upgrade()`
throws `WeakExpired` once the last strong reference is gone. A native subclass
can store one as a field. Any other target, such as `Weak<i32>`, is an error:
`Weak<T>` requires a class type.

## Functions, errors, and results

A throwing signature names its error domain:

```z
function load(id: i32): User throws UserError { ... }
```

- `return value` completes successfully.
- `throw error` completes with the declared error.
- `try operation()` propagates failure and produces the success value.
- `attempt operation()` materializes `Result<T, E>` for local inspection.

Propagation is an expression and can compose where its success value is
needed. In async code, suspension and propagation remain explicit together:

```z
const total = combine(
  try await firstTask,
  try await secondTask
);
const length = measure(try await textTask);
```

Each operation is awaited in source order, before the rest of the statement,
which then runs left to right, a synchronous `try` included. A failure skips
the enclosing value expression, destroys already-produced hidden values plus
ordinary live owners, and returns the compatible error from the enclosing
function. A successful cleanup-bearing value is borrowed or transferred
according to the receiving parameter capability exactly as though it had
first been given a local name.

Synchronous and async error values may contain cleanup-bearing fields such as
`String`, ARC identity, or move-only native owners nested in a Z value.
`throw` transfers the error into failure storage; `try` transfers it onward;
and `attempt` materializes a live-state-aware `Result<T, E>`. Consuming or
borrowed `match` follows the same payload rules as other enums. Native-bearing
failure storage uses placement construction, typed moves, and deterministic
destruction rather than plain aggregate assignment.

`Result<T, E>` is a built-in tagged union with `success` and `failure` variants;
those names are variants, not global functions or reserved keywords. It may be
written explicitly in parameter, field, local, and return annotations as well
as inferred from `attempt`; explicit use materializes the same representation
and does not depend on a throwing call appearing in the same module.

Either variant can be written by hand, as `Option`'s can (native compiler only):
to skip a call, or to keep an outcome for later. Both types may be left out
where the place it goes to has them:

```z
const page = online ? (attempt load()) : Result<String, String>.success("");

function parse(text: String): Result<i32, String> {
  if (text.isEmpty) return Result.failure("empty");
  return Result.success(4);
}
```

`Result<void, E>.success` has no value. A function that can fail should
usually declare `throws E`, so that its callers can use `try`.

A `.zd` contract may project a conventional native integer status into this
same error model without changing the ABI:

```z
declare module "vendor.h" {
  export function vendor_open(
    out handle: _ | null { deinit vendor_close; }
  ): void throws _ {
    success 0;
  }
}
```

The native return type becomes the inferred error type. A listed status
completes as `void`; any other status is preserved as the failure value.
`try vendor.vendor_open(out handle)` propagates it and `attempt` materializes
`Result<void, NativeStatus>`. This is a tag-only stack value, not an allocated
exception. Owned `out` storage becomes cleanup-active immediately after the
native call and is therefore destroyed even if that call returns failure.

### Trailing commas

A comma-separated list closed by `)`, `]`, `}`, or `>` may end with one comma
(native compiler only, except where noted). That covers call and constructor
arguments; function, constructor, closure, and function-type parameters; type
parameter and type argument lists; and struct literals, array literals,
selective imports, object patterns, and enum variants. Stage 0 accepts the
trailing comma only in the last five.

```z
const total = sum(
  first,
  second,
);
```

Array destructuring is the exception: it refuses a trailing position, and `_`
skips an element explicitly.

### Default parameter values

A trailing parameter may declare a default value (native compiler only). A call
that leaves the argument off evaluates the default:

```z
struct CenterOptions {
  animate: boolean = false;
}

function center(options: CenterOptions = CenterOptions(), margin: i32 = 8): void { ... }

center();                                   // both defaults
center(CenterOptions({ animate: true }));   // margin's default only
```

- Each call that leaves an argument off evaluates its default before the call,
  so every call gets a fresh value, as with field defaults.
- A default is checked where it is declared, against the parameter's type. It
  may use the declaring module's private functions, types, and constants, even
  when the caller is in another module. It cannot refer to other parameters or
  to `this`.
- Once a parameter has a default, every parameter after it needs one.
- Value and `in` parameters may have defaults. A left-off `in` argument is a
  temporary the call borrows and drops afterward; an async call must pass its
  `in` arguments, which need named storage. `inout`, `out`, `view`, and
  `Slice` parameters cannot have defaults.
- A parameter whose type names a type parameter cannot have a default.
- Functions, methods, and static methods may declare defaults, exported or
  not. Trait requirements and constructors cannot.
- A default is not part of the function's type. A call through a function
  value (`const f = center;`) or a trait value passes every argument.

### Overloading

Module functions, a type's methods, and a class's constructors may share a
name when each is marked `overload` (native compiler only). The declarations
with one name form its overload set, and a call runs the member that best
matches its arguments:

```z
export overload function describe(value: i32): String { ... }
export overload function describe(value: String): String { ... }
export overload function describe(value: i32, width: i32): String { ... }

describe(3);        // describe(value: i32)
describe("hi");     // describe(value: String)
describe(3, 8);     // describe(value: i32, width: i32)
```

`overload` is a keyword only in front of a declaration: after `export`,
`private`, `internal`, or `public`, and before `override`, `static`, `inline`,
`cold`, `async`, `function`, or `constructor`. It remains an ordinary name
everywhere else. Every member needs it: a second `function describe` without
it is the duplicate binding error `Z0603`, as is a function sharing its name
with a constant, type, or import. A second method or constructor without it is
a duplicate member error.

Members must differ in parameter count or in at least one parameter type.
These do not count, so members that differ only in them are `Z0603`:

- passing modes (`x: i32` and `in x: i32`) and receiver modes (`inout this`,
  `move this`);
- return types and effects (`async`, `throws`, `@thread(main)`);
- the names of parameters or type parameters (`f<T>(x: T)` and `f<U>(y: U)`);
- trailing parameters with defaults: `f(a: i32)` and `f(a: i32, b: i32 = 0)`
  both take `(i32)`.

A call chooses its member in steps:

1. The members that accept the call as written are viable: argument count
   with defaults, `inout`/`out` markers, each argument's type, explicit type
   arguments, and the type the call's result must have, when it has one. That
   expected type only removes members; it never decides between them.
2. Each argument's match is ranked:

   | Rank | Match |
   | --- | --- |
   | 1 | The same type, after aliases, or a literal at its default type (`i32`, `f64`) |
   | 2 | An integer literal as another integer type, or a float literal as `f32` |
   | 3 | An integer literal as a float type |
   | 4 | Any other conversion, such as a struct passed as a trait value |

3. A member beats another when it matches every argument at least as well and
   one argument better. A member that wins one argument and loses another does
   not beat the other.
4. Among members still tied, a non-generic member beats a generic one; a more
   specialized generic beats a less specialized one (`Array<T>` beats `T`,
   `Pair<T, T>` beats `Pair<A, B>`); and a generic whose type parameters carry
   more trait bounds beats one with fewer (`T: Shape` beats `T`).

The call runs the one member left. When none is viable, or more than one is
left, the call is error `Z0803`, with a note at each candidate:

```text
main.zs:9:10: error[Z0803]: call to "tiny" is ambiguous
main.zs:1:10: note: tiny(x: u8)
main.zs:2:10: note: tiny(x: u16)
help: give the argument a type, for example tiny(u8(3))
```

A closure argument ranks by its shape: an unannotated closure matches any
function-typed parameter with the same parameter count, and annotated
parameter types count as the argument's types. Its body is checked only
against the chosen member.

Members may differ only in whether a closure parameter has `throws`. A closure
can fail when it has a `throws` clause, or a `throw` or `try` of its own, and
then a member whose parameter has `throws` beats one whose parameter does not.
Between members still tied after every step above, a closure that cannot fail
takes the one without `throws`, as a named function does:

```z
overload function measure(body: () => i32): i32 { ... }
overload function measure(body: () => i32 throws Late): i32 throws Late { ... }

measure(() => 3);               // measure(body: () => i32)
try measure(() => try read());  // measure(body: () => i32 throws Late)
```

A type parameter for the error is settled by the closure's own `throws` clause,
as in `(): i32 throws Late => try read()`, or by the call's type arguments. The
closure's body does not settle it.

Inside a generic function, a generic type's methods, or a closure in either,
a call's member is chosen once, when the generic body is checked. Its type
parameters are opaque there: a `T` argument matches a generic member's type
parameter when `T`'s bounds satisfy that parameter's bounds, a parameter of a
trait that bounds `T` (rank 4), and no other parameter type, such as `i32`.
Every instance of the body calls the member chosen there, even where its
concrete types would choose another:

```z
struct Signal<T> { value: T; }

overload function read<T>(s: Signal<T>): T { return s.value; }
overload function read<T>(value: T): T { return value; }

function show<T>(x: T): T {
  return read(x);  // read<T>(value: T): an opaque T is not a Signal
}

const flag = Signal<boolean>({ value: true });
show(true);   // true
show(flag);   // the Signal itself, unchanged
read(flag);   // true: outside generic code, read<T>(s: Signal<T>) is chosen
```

So the body means one thing for every instance, and an ambiguous call, or one
that no member accepts, is `Z0803` where the generic body is checked, whether
or not anything instantiates it. Arguments whose types are concrete inside the
body, as in `describe(3)`, choose as they do anywhere else.

A set's name read as a function value, without a call, takes the non-generic
member whose function type is exactly the type the value must have: in a
typed `const` or `let`, an assignment, an argument, a return, an array
element, or a struct field. Nothing converts to that type, so a member that
cannot fail does not match `throws E` the way a single function does, and a
generic member never matches, since Z has no generic function values. Inside
generic code, the member is chosen once, as a call's is.

```z
overload function log(message: String): void { ... }
overload function log(code: i32): void { ... }

function register(handler: (code: i32) => void): void { ... }

const write: (message: String) => void = log;  // log(message: String)
register(log);                                 // log(code: i32)
```

Without a type to choose by, or when no member has it, the read is `Z0803`,
with a note at each member:

```text
main.zs:9:13: error[Z0803]: "log" has 2 overloads; give the value a function type
main.zs:1:10: note: log(message: String): void
main.zs:2:10: note: log(code: i32): void
help: a closure can call the overload you mean, as in (value) => log(value)
```

When the value has a type that no member has, the error says so, as in
`no overload of "log" has type (x: f64) => void`. Passed as an argument to an
overloaded call, the value is tried against each member's parameter type, and
the members it fits stay viable.

Importing or re-exporting a name brings its whole set, and each member keeps
its own visibility, so an importer sees the exported members. A module cannot
add members to an imported set: declaring a function with an imported
overloaded name is `Z0603`.

Methods, static methods, and constructors follow the same rules:

```z
class Celsius {
  degrees: f64;

  overload constructor(degrees: f64) { this.degrees = degrees; }
  overload constructor(text: String) throws ParseError { ... }

  overload function add(inout this, degrees: f64): void { ... }
  overload function add(inout this, other: Celsius): void { ... }
  private overload function add(inout this, raw: i32): void { ... }

  overload static function parse(text: String): Celsius { ... }
  overload static function parse(bytes: Array<u8>): Celsius { ... }
}

const room = new Celsius(21.5);    // constructor(degrees: f64)
room.add(1.5);                     // add(degrees: f64)
room.add(new Celsius(2.0));        // add(other: Celsius)
const read = Celsius.parse("20");  // parse(text: String)
```

- `value.m()` chooses among instance methods and `Type.m()` among static
  ones. The two never compete, so an instance and a static member may take the
  same parameters. A field and a method cannot share a name.
- Each member keeps its own visibility, and a call considers only the members
  it can see. Outside `Celsius`, `room.add(3)` takes `add(degrees: f64)`.
- Each constructor keeps its own `throws`; `new Celsius("20")` needs `try` or
  `attempt`, and `new Celsius(21.5)` does not. A class that `extends` an
  Objective-C class has one constructor.
- Members are compared as the instance spells them. `Box<T>` may declare
  `m(x: T)` and `m(x: i32)`, but both take `i32` on a `Box<i32>`, so
  `box.m(1)` is `Z0803` there.
- A set satisfies a trait's requirement through the member with the
  requirement's exact signature, and a call through the trait, by a bound or a
  trait value, runs that member. For an Objective-C protocol's method, the
  member says so with `as "selector"`.

A static method is a function value too, written `Type.m` without a call. An
overloaded one takes its member by the expected type, as a function does:

```z
const parse: (text: String) => Celsius = Celsius.parse;
```

An instance method, a static method of a generic type, and a generic static
method are not function values; call them in a closure.

In emitted C, each member's name carries a suffix derived from its parameter
types. Declarations without `overload` keep their names. Members exported with
`@abi(c)` each need their own C name, as in `@abi(c, name: "describe_text")`;
a single exported member may keep the Z name.

Not supported:

- `overload` on a trait requirement;
- an overloaded `main`, `z.json` `target.runtime.initialize`, or `.zbuild.json`
  adapter `export`.

### Inline and cold functions

`inline` and `cold` mark where a function's code goes. They are keywords
only directly before `function` (after `export`, `static`, or `override`), so
they remain ordinary names everywhere else.

```z
inline function numericAdd(a: Value, b: Value): Value { ... }

struct Runtime {
  cold function growRegisters(inout this, top: usize): void { ... }
}
```

- `inline function` is inlined into every caller. A function that calls
  itself, by name or through `this`, cannot be inline.
- `cold function` runs rarely: it stays out of line, apart from the hot code,
  and is optimized for size rather than speed.

Neither applies to `main`, an `@abi(c)` function, a `@raw` function, or an
async function, and one function takes at most one of them. They change only
where code goes, never what it does.

Cost: `inline` trades size at each call site for the call it removes; `cold`
trades the function's own speed for size and keeps its callers compact. The C
compiler is told directly (`always_inline`; `cold`, `noinline`, and
`minsize`).

### Dispatch loops

`dispatch while` marks an interpreter's loop, so its instructions can each be
compiled on their own. `dispatch` is a keyword only directly before a
statement `while`, so it stays an ordinary name everywhere else.

```z
dispatch while (true) {
  const inst = this.code[ip];
  ip = ip + 1;
  match (inst.op) {
    load => {
      this.regs[usize(inst.a)] = inst.b;
      continue;
    }
    halt => {
      result = this.regs[0];
      break;
    }
    _ => {}
  }
  if (steps >= limit) break;
}
```

The loop means exactly what it would mean without the mark. Like `inline` and
`cold`, the mark changes where code goes, never what it does. The body is a
prefix, one `match`, and a suffix:

- The prefix is declarations, assignments, and expressions. It runs before
  every instruction.
- The `match` subject is an enum without payloads.
- The suffix runs after an arm that falls off its end.

The loop's condition is `true`. It is left only by `break`: `return`,
`throw`, a `try` that propagates, `await`, `yield`, tasks, closures, and
nested dispatch loops are rejected inside it. A dispatch loop cannot be in an
async or generator function or in a closure. Locals from before the loop that
it uses, and locals its prefix declares, must be plain data: no cleanup, no
views, no fixed arrays. Parameters it uses must be values, and the receiver
cannot be `move this`. Owned values stay outside the loop or behind `this`.

Cost: where the C compiler has `musttail` and `preserve_none` (clang on
AArch64 and x86-64), each arm becomes a function of its own. At its
`continue`, or when it falls off its end, it runs the prefix and jumps to the
next instruction's function through a table. Dispatching an instruction is
then two loads and an indirect jump, with no frame and no stack growth. Each
arm gets its own register allocation, so code in one arm cannot slow another.
Locals the instructions hand on to each other travel in registers, up to
nine arguments in all. The others, and those set only on the way out of the
loop, stay in a record in the function's frame. Leaving the loop writes them
back once. Other C compilers get the ordinary loop. `Z_DISPATCH_THREADED=0`
asks for the ordinary loop. Size: about a prologue and one dispatch sequence
per arm.

## Enums and matching

Enums may be finite values or carry one typed payload per variant. Construction
uses `Enum.variant(value)`. `match` is exhaustive and uses inverse-constructor
patterns:

```z
const id = match (option) {
  some(user) => user.id;
  none => -1;
};
```

`Option.none` written without a type argument takes it from the expected
type, which must be an `Option<T>`: an annotation, a parameter, a return,
yield, or error type, a field, or a type parameter bound to an `Option`.
Anywhere else it is a type error (`expected i32, found Option`). Where nothing
supplies `T`, write `Option<T>.none`.

A final bare `_` is an exhaustive catch-all when only selected variants matter:

```z
const title = match (value) {
  string(text) => text;
  _ => "untitled";
};
```

`_` binds no payload and must be the final arm. Arms after it are rejected as
unreachable. A consuming `match (value)` still destroys any owned payload
discarded by the wildcard; `match (in value)` remains non-consuming.

A match can supply an assignment value as well as an initializer or return:

```z
let visible = false;
visible = match (in option) {
  some(user) => user.id > 0;
  none => false;
};
```

Native synchronous lowering also supports this direct RHS form for fields,
including captured class state. `return` and `throw` inside an arm leave the
destination unchanged. Replacing an owned value destroys the old value only
after the selected replacement has been produced successfully.
Owned indexed or computed destinations remain rejected by the native tier
until single-evaluation replacement storage is implemented.

An enum payload may be supplied directly by a value-producing match:

```z
return Response.text(match (selection) {
  some(text) => { select text; }
  none => "missing";
});
```

`select` supplies the payload; `return` inside an arm still exits the enclosing
function, and `throw` propagates its error. Arm-local owners and untransferred
payloads are destroyed on those exits.

In the native compiler a match value may sit wherever an expression may: a
call or method argument, an operand, a field or element initializer, a
template part, an `if` condition, a thrown value, a loop's source, a pattern's
source.

```z
console.log(describe(count, match (kind) {
  one => "single";
  two => "pair";
}));
```

It runs where it is written. Whatever is written before it in the expression
runs first, and a number, boolean, or plain enum read before it keeps the
value it had then, even if an arm changes the storage it came from. In an arm
of `?:` or the right operand of `&&` or `||` it runs only when that branch
does. `return`, `throw`, `break`, and `continue` in an arm keep their meaning,
and what the expression had already computed is released. A synchronous `try`
in the same expression runs where it is written in the same way. An `await`
(with any `try` or `attempt` of it) or a value-producing `async scope` in the
same statement keeps its own rule and runs ahead of the statement.

A closure's expression body is a statement of its own, `return <body>;`, or the
body itself when the closure returns `void`, so a match runs in it as it would
in a function:

```z
const read = move (): String => match (attempt source.get()) {
  success(value) => value;
  failure(_) => "fallback";
};
```

Two positions remain `Z1000`, with the same way out (bind the match with
`const` or `let` first): a `while` condition, which runs again on each pass;
and, inside the value of an arm of another value-producing match, anywhere but
that whole value. In an async function
the arms of such a match may not suspend. Stage 0 keeps its original rule that
a match value is the direct value of a binding, return, assignment, or
expression statement, so the compiler's own source does not use the wider
form.

Payload-free Z enums support `==` and `!=` by nominal tag. Payload-bearing
enums require `match`; Z does not implicitly synthesize equality for their
contents.

Class references support `==` and `!=` by **object identity**:

```z
const first = new Session({ id: 42 });
const alias = first;
const other = new Session({ id: 42 });
// first == alias is true; first == other is false.
// Comparing them does not consume any of these bindings.
```

Z classes must have the same nominal type (transparent aliases are accepted).
Native Objective-C class references may also compare across compatible
base/derived types, erased `objc.Object`, and nullable/non-null forms. Null is
still accepted only for nullable references. Unrelated classes, value structs,
weak references, and protocol existentials do not gain implicit equality.
There is no field comparison or hidden Objective-C `isEqual:` call.
`String` remains a value type with UTF-8 content equality; imported `NSString`
references use object identity and do not implicitly bridge in a comparison.

Named reference comparison lowers directly to a pointer comparison. Nontrivial
operands are evaluated left to right with lifetime-safe snapshots; owned
temporaries are released after comparison, including in short-circuit and loop
conditions. An explicit `move` still consumes its operand.

An expression arm may be concise or use a block with `select value`. `return`
and `throw` always target the enclosing function. `yield` is reserved for
generators rather than overloaded for match blocks.

## Explicit copy, move, and view

Z uses readable prefix keywords when ownership intent should be visible:

```z
const snapshot = copy library.current();
const transferred = move library;
const selected = view library.documents[index];
```

`copy value` produces an independent owned value and leaves its source usable.
The compiler currently synthesizes recursive copies for `String`, fixed and
growable arrays, and Z structs/enums whose entire value graph is copyable.
Cleanup-free values use their ordinary value copy. A `.zd` native value must
explicitly declare `copy`. A value that ordinary assignment shares (an ARC
class or Objective-C identity, an `Option` of either, a `Weak<T>`, a function
value, or a sending channel endpoint) is copied by sharing it the same
way: `copy` retains the identity and never deep-clones the object. A struct,
array, or generic `T` that holds one is therefore copyable, and its copy refers
to the same objects. A receiving channel endpoint and other uniquely owned
values still reject `copy`. The native compiler implements these shared copies;
Stage 0 rejects them.

`move value` transfers an existing unique owner and makes the source binding
unavailable. It applies to cleanup-bearing Z values, ARC owners, and native
values whose contract proves move construction. It is rejected for ordinary
scalars—where there is no unique ownership to transfer—and for `view T`, which
never owns the referenced value. To extract an element from a container, use an
owner operation such as `remove`; moving a field or indexed element directly
would leave a hole in its containing owner.

An owned generic parameter may also be forwarded with `move value`. The
operator consumes that binding inside the generic body; a concrete
ownership-bearing specialization transfers its owner, while a cleanup-free
specialization remains an ordinary by-value pass. The same holds for a value
whose type is built from an active type parameter, such as `Option<T>` or
`Box<T>`, and for a `move ...source` spread of one. This exception is limited to
active type parameters so `move` on a directly known scalar remains an error.

`view projection` creates a read-only, non-owning local projection without
duplicating the value. The owner remains usable for reads, but mutation,
movement, and destruction are rejected until the view's last use. Use `copy`
instead when the result must be independent of the owner.

The keywords are contextual: the ownership forms require whitespace
(`copy value`, `move value`, `view projection`), preserving unambiguous calls
such as `move(value)` or `view(value)` and the existing `move (...) =>` closure
capture syntax.

## Control flow and expressions

`if`, `while`, and `match` parenthesize their subject. Z supports ternaries and
value-producing `if` expressions. Statement blocks never return an implicit
last expression; value-producing blocks use `select` explicitly.

Statement `if`/`else` branches may contain one unbraced statement. `else` binds
to the nearest unmatched `if`. Conditions are always `boolean`; nullable pointers
and references require an explicit comparison with `null` rather than
truthiness.

A member name may be on the line after its `.`, unless that line starts with a
keyword that begins a statement, such as `const`, `if`, or `return`. The name is
then missing, which is an error at the `.`:

```zs
names.                      // error: expected a member name after `.`
const count = names.length;
```

Imported Objective-C object identity additionally supports the runtime nominal
check `value instanceof NativeClass`. The right operand must be an imported
Objective-C class or a Z class that extends one (Stage 0 accepts only an
imported class), and the true branch narrows the left binding to that class.
Nullable `id` evaluates false when it is `null`; no separate null guard or cast
is required:

```zs
const body = message.body;
if (body instanceof Foundation.NSString) {
  const text: String = body;
  consume(text);
}
```

Negated guards whose failing branch always leaves the block (`return`,
`throw`, or, in a loop, `break` or `continue`) preserve the same proof on the
continuing path, as `null` checks do:

```zs
if (!(body instanceof Foundation.NSString)) return;
const text: String = body;
```

The proof must hold on every continuing path. A check whose branches both
continue does not by itself narrow the binding after the `if`.

A C handle is asked the same way when its declaration file says how
(see [Handles that extend another](z-declarations.md#handles-that-extend-another)).
The type on the right must extend the handle's own, and null is false:

```zs
if (child instanceof gtk.GtkButton) gtk.gtk_button_set_label(child, "Save");
```

A COM object is asked for any interface its header gives an identity, and the
name then holds the object's answer
(see [COM objects](interop-model.md#com-objects)).

This first tier is intentionally not a general reflection operator: besides
these, `instanceof` accepts only Z trait values (see Trait values). Z class
hierarchies, Objective-C protocols, and primitive type categories are not
accepted by `instanceof` yet.

`while` and `for...of` may also produce values. A required `else` block handles
natural exhaustion, including a loop that executes zero times. `select` supplies
the loop expression's value and exits it:

```zs
const firstEven: Option<i32> = for (const value of values) {
  if (value % 2 == 0) {
    select Option.some(value);
  }
} else {
  select Option.none;
};

const state = while (attempts < 3) {
  attempts = attempts + 1;
  if (ready()) {
    select "ready";
  }
} else {
  select "exhausted";
};
```

All reachable `select` values and the exhaustion value must have one compatible
type. `continue` begins the next iteration. A plain `break` is invalid in a
value-producing loop because it would leave the expression without a value;
`return` and `throw` still exit the enclosing function. This first executable
tier is synchronous.

`select` gives its value to the nearest enclosing value-producing construct and
leaves it: an `if` branch, a `match` arm's block, an `unsafe` expression, a
loop expression, or a value-producing `async scope`. It may sit anywhere in that construct's own
statements, so a guard clause can give the value early. A plain loop, an `if`
statement, or a `match` statement in between is not a value and does not take
the `select`:

```zs
const label = if (user.active) {
  if (user.admin) { select "admin"; }
  select "member";
} else {
  select "guest";
};

const found = for (const row of rows) {
  for (const cell of row) {
    if (cell.ok) { select cell.id; }  // leaves the loop expression
  }
} else {
  select -1;
};
```

What the construct declared so far is released on the way out. Nothing may
follow a `select` in its block, and every path through a value-producing block
ends in a `select` or leaves with `return`, `throw`, `break`, or `continue`. A
block gives a value only through `select`; a bare last expression is not the
block's value. The native compiler implements these rules. Stage 0 predates
them: it takes a `select` only as a block's last statement or inside a loop
expression, and it accepts a bare last expression.

Integer arithmetic is checked. Intentional overflow uses explicit wrapping or
saturating operations.

The native compiler leaves out a check that can't fail. A `usize` or `u64` that
starts at 0 and that one line raises by 1, at most once in each pass of one
loop, can't get ahead of the number that counts the passes, so the loop is as
fast as the same one in C:

```zs
let found: usize = 0;
for (const item of items) {
  if (item == wanted) { found = found + 1; }
}
```

The loop is a `for` over a collection, or a `while` whose condition needs
`at < end` for an index that every pass raises. A smaller type, another start, a
second line that changes the number, or a closure that captures it keeps the
check.

### Compile-time conditions

`if comptime (condition)` chooses a branch while compiling, and only that
branch reaches the generated C. `comptime` is a reserved word.

```zs
import { build } from "std/build";

const VERBOSE = !build.release;

function trace(in message: String): void {
  if comptime (VERBOSE) {
    console.log(message);
  }
}
```

`std/build` exports `build` (by name only), whose facts describe the build
being compiled. Its one fact is `build.release: boolean`: `true` under
`z build --release` and `z run --release`, and `false` for every other command,
including `z test` and `z check`. Outside `if comptime`, `build.release` is an
ordinary boolean value.

`std/target` exports `target` (by name only), whose facts describe the
platform being compiled for:

- `target.macos`, `target.linux`, `target.windows`: the operating system named
  by `target.platform` in `z.json`, or the compiler's own when there is none;
- `target.arm64`, `target.x64`: the architecture of the compiler's machine,
  which is the one it builds for.

Each is a `boolean`, and outside `if comptime` an ordinary boolean value.

```zs
import { target } from "std/target";

function lineEnding(): String {
  if comptime (target.windows) {
    return "\r\n";
  } else {
    return "\n";
  }
}
```

The condition must be known at compile time. It may use:

- build facts, target facts, `true`, and `false`;
- boolean module constants whose initializers use only these forms, declared
  in the module or imported by name or through a namespace (`cfg.TRACE`);
- `!`, `&&`, `||`, and parentheses.

Anything else is `Z0620`, reported at the part that is not known at compile
time; a local binding counts as not known, even one that shadows a module
constant. Such a constant may itself be built from build facts
(`const VERBOSE = !build.release;`); the native compiler replaces its
initializer with the resulting literal.

A chain continues with `else if comptime (...)`. A plain `else { ... }` may hold
any statements, including a run-time `if`; `else if (...)` directly after an
`if comptime` branch is a syntax error.

When target facts decide the condition, the dead branch is dropped as soon as
the module is parsed: it is never resolved or checked, so it may call functions
and name types that exist only on another platform. Such a condition reads
target facts directly or through boolean constants of the same module (an
imported constant does not count), is still held to the forms above, and every
name in it must exist. `target.linux && build.release` is decided on macOS
(false) but not on Linux, where it behaves as a build condition.

Otherwise both branches are parsed and fully checked, like an ordinary `if`,
so each must be valid in every build mode; ownership and definite-assignment
rules treat the statement as an ordinary `if`. Once checking passes, the
compiler keeps only the live branch: native lowering and C emission never see
the other. The build mode is part of the build cache key.

`if comptime` is a statement inside function bodies. At module scope,
`@if(condition)` before a declaration keeps it only where the condition holds.
It goes on imports, re-exports, module constants, type aliases, functions,
classes, structs, traits, enums, and on the fields and methods of a class or
struct:

```zs
import { target } from "std/target";

@if(target.macos)
export { backendName } from "./macos/backend.zs";
@if(target.linux)
export { backendName } from "./linux/backend.zs";

@if(!target.windows)
export const SEPARATOR: String = "/";
@if(target.windows)
export const SEPARATOR: String = "\\";

export class Window {
  title: String;

  @if(target.windows)
  hwnd: i64;

  @if(!target.windows)
  surface: i32;
}
```

A dropped declaration or member is removed as soon as the module is parsed:
its imports never resolve, so a file or C header that exists only on another
platform is never opened, and its types and body are never checked. There is
no `else`; a fallback writes out its condition. Two kept declarations with the
same name are a duplicate binding or member, and a name no platform keeps is
missing where it is imported. A group of platform-only declarations can live in
its own file, chosen by one `@if` import or re-export. A plain `if` at module
scope is a syntax error.

A module-level condition is decided when the module loads, before its imports
resolve. It may use target facts, `true`, `false`, boolean constants of the
same module that these decide, and the forms above; build facts and imported
constants are `Z0620`. A constant marked `@if` counts only where its condition
keeps it: a later condition may read it, an earlier one may not. Every
condition is checked, so a misspelled fact in another platform's condition is
reported on this one. `@if` cannot go on a constructor, a `deinit` block, a
trait requirement, a type, an `if comptime` statement, or a file. Only the
native compiler accepts `@if`.

Stage 0 does not implement compile-time conditions: it reports `comptime` as a
syntax error and `std/build` and `std/target` as unknown standard modules.

### Wrapping left shift

All signed and unsigned integer types, including `isize` and `usize`, provide
`wrappingShiftLeft(count: usize): T`, where `T` is the receiver's exact type:

```z
const word: u32 = 3;
const shifted = word.wrappingShiftLeft(31); // 0x8000_0000; word stays 3
const negative: i32 = -1;
const signBit = negative.wrappingShiftLeft(31); // -2147483648
```

The method discards high bits and zero-fills low bits. Signed results preserve
the resulting two's-complement representation. It does not mutate the receiver,
allocate, or perform reference counting.

Only the **result bits** wrap. The count must be in `0..bitWidth-1`: known invalid
counts are compilation errors, including when the receiver is a parameter;
dynamic invalid counts trap. Counts are never masked or reduced modulo the
width. A typed count must be `usize`, not necessarily the receiver's type.
Zero is valid and returns the original value. This is not rotation.

Ordinary `<<` is unchanged: it checks both the count and whether the complete
mathematical result fits. Use wrapping shifts for bit packing or a
[rolling byte window](../examples/language/basics/wrapping-shift.zs), not as a way
to bypass count validation. Optimized valid constant-count calls can become
one native shift.

### Numeric construction

Non-literal numeric types never convert implicitly. Calling the target numeric
type constructs the same mathematical value:

```z
const byte: u8 = 42;
const widened = i32(byte);
const nativeCount = isize(values.length);
const narrowed = u8(widened);
const nativeWidth = f64(narrowed);
```

When the source type's complete range and precision fit the target, this lowers
to a direct native cast. Otherwise Z emits a representability check and traps if
the value would change. Float-to-integer construction rejects fractional,
infinite, NaN, and out-of-range values. Integer-to-float construction rejects
precision loss. Integer literals remain contextually typed and receive a
compile-time diagnostic when they do not fit. `math.trunc` from `std/math`
rounds an `f32` or `f64` toward zero while preserving its floating type, and
`math.floor` rounds one toward negative infinity (native compiler only); either
can be composed with checked construction when deliberate rounding is desired.
`math.toF32` rounds an `f64` to the nearest `f32` (native compiler only), where
`f32(value)` traps unless the `f32` holds the value exactly. A value beyond the
`f32` range becomes an infinity, and NaN stays NaN.
Boolean conversion and implicit widening remain unavailable.

### Vectors

A `Vector` from `std/simd` holds several numbers that one processor instruction
works on together (native compiler only). There are four, each 16 bytes, so
the same program uses NEON on arm64 and SSE2 on x86-64:

| Type | Holds |
| --- | --- |
| `Vector<f32, 4>` | four `f32` |
| `Vector<f64, 2>` | two `f64` |
| `Vector<i32, 4>` | four `i32` |
| `Vector<u8, 16>` | sixteen `u8` |

```zs
import { Vector } from "std/simd";

function dot(left: Slice<f32>, right: Slice<f32>): f32 {
  let total = Vector<f32, 4>.zero;
  let i: usize = 0;
  while (i + 4 <= left.length) {
    total = total + Vector<f32, 4>.load(left, i) * Vector<f32, 4>.load(right, i);
    i = i + 4;
  }
  let sum = total.sum();
  while (i < left.length) {
    sum = sum + left[i] * right[i];
    i = i + 1;
  }
  return sum;
}
```

- `Vector<f32, 4>.zero` is all zeros, and `Vector<f32, 4>.fill(value)` has the
  same value in every place.
- `Vector<f32, 4>.load(values, start)` reads the numbers from `start` on, and
  `v.store(inout values, start)` writes them back. Each checks once that the
  whole vector is inside `values`, and stops the program when it is not.
- `+`, `-`, `*`, and `/` work on each pair of numbers. Both sides are the same
  vector type. Integers are checked as everywhere else: the program stops when
  any result does not fit, and on a division by zero. `wrappingAdd`,
  `wrappingSubtract`, and `wrappingMultiply` are the unchecked forms.
- `sum()` adds the numbers of one vector. For integers it is the exact total,
  which has to fit the number type. For `f32` it is `(0 + 1) + (2 + 3)`, so
  every platform rounds it the same way.
- `==`, `!=`, `<`, `<=`, `>`, and `>=` give a mask, `Vector<boolean, 4>` for
  two vectors of four. `mask.any()` and `mask.all()` answer for the whole
  vector, and `mask.select(a, b)` takes each number of `a` where the comparison
  holds and of `b` where it does not.

A vector is a plain value, copied like a number, and goes wherever a number
does: a field, a list, a closure, an `Option`. `Vector` is the only type that
takes a number between `<` and `>`. Reading one number of a vector, `&` and `|`
on masks, and writing a vector to the console are not available.

## Collections and views

- `T[N]` is a fixed-size owned array.
- `Array<T>` is an intrinsic growable owned buffer and requires no import.
- `Map<K, V>` is owned associative storage imported from `std/collections`.
- `Set<T>` is owned unique-value storage imported from `std/collections`.
- `Slice<T>` is a non-owning contiguous view.
- `view T` is a read-only projection tied to its owner's inferred lifetime. It
  remains local except for the fixed one-owner value-composite Arena rule.

Indexing is bounds-checked in safe code. Owned elements are destroyed in reverse
initialization order. Mutation that may reallocate requires exclusive mutable
storage. A slice borrow cannot outlive its backing storage or cross a mutation
that invalidates it.

Array-rest destructuring is the narrow local-Slice exception:

```z
let values = Array<i32>(10, 20, 30);
const [first, ...remaining] = view values;
inspect(remaining);
values.push(40); // valid after remaining's last use
```

The Slice descriptor is two words and performs no allocation or cleanup. It is
tied to the named source owner, cannot escape, and prevents moves or
reallocating mutation until its last use.

`values.slice(start, end)` borrows the half-open element range `[start, end)`
of a stored fixed array, `Array<T>`, readonly Array, or `Slice<T>` as a
`Slice<T>` for exactly one call. It may appear only directly as an argument
whose parameter is a by-value `Slice<T>` (including `Array.append`), so it
never needs a stored lifetime:

```z
function checksum(bytes: Slice<u8>): u32 { ... }

const header = checksum(packet.slice(0, 12));
output.append(source.slice(origin, origin + length));
```

Both bounds are `usize`. The range traps unless `start <= end <= length`;
`values.slice(values.length, values.length)` is a valid empty range. The call
borrows the receiver's storage `in` through the ordinary call-loan check, so
`values.append(values.slice(0, 1))` is a compile-time overlap error. Binding,
returning, or storing a range, chaining `.slice` on a range, and ranges in async
functions are rejected in this first tier.

Cost: one bounds comparison pair and a two-word descriptor; no allocation or
copy.

Inside `unsafe`, an element whose index the program has already bounded can be
read and written without the per-access check:

```z
function reg(index: u8): Value {
  // Frame entry established base + registerCount <= registers.length.
  return unsafe { select this.registers.uncheckedAt(this.base + usize(index)); };
}
```

`uncheckedAt(index: usize): T` works on a stored fixed array, `Array<T>`,
readonly Array, or `Slice<T>`; `uncheckedSet(index: usize, value: T): void` on
mutable fixed-array or `Array<T>` storage, under the same rules as element
assignment. Both require an enclosing `unsafe` block and a cleanup-free element
type. The program asserts `index < length`: a debug build checks it and traps
as ordinary indexing does, while a release build (`--release`, which defines
`NDEBUG`) skips the check, so a wrong assertion there is undefined behavior.
Outside `unsafe` both methods are errors; ordinary `values[index]` is always
checked.

`Array<T>()` constructs an empty growable array. Values may be supplied directly
without a sequence of `push` calls:

```z
const names = Array<String>("lexer", "parser", "emitter");
const oneNumber = Array<i32>(42);
```

Arguments are evaluated in source order and enter the array under the same
copy/move rules as `push`. The one-argument form contains one element; it does
not reserve capacity. Use the explicit capacity operations when the expected
element count is known:

```z
let bytes = Array<u8>.withCapacity(1024); // length == 0; capacity >= 1024
bytes.push(65);
bytes.reserveCapacity(4096); // length == 1; capacity >= 4096
bytes.reserveCapacity(bytes.length + 100); // room for 100 additional elements
```

`withCapacity(minimumCapacity: usize): Array<T>` and
`reserveCapacity(minimumCapacity: usize): void` use **minimum total capacity in
elements**, not additional elements or bytes. They construct no elements, never
shrink storage, and may provide more capacity than requested. A sufficient
capacity requires no allocation; `withCapacity(0)` is an unallocated empty Array.
Existing values and their ownership are preserved by growth, with native C++
move operations and Objective-C strong slots handled as for `push`.

`reserveCapacity` needs addressable mutable `let` storage and is unavailable through
`readonly Array<T>`, a live element view/slice, or an active iteration borrow,
even when the requested capacity might already be available. Capacity is not an
escape hatch for borrowing or indexing. Allocation failure and capacity-size
overflow trap, consistently with ordinary Array growth. Known negative or
out-of-range capacities are diagnosed before emission; typed capacities must be
`usize` (or a transparent alias).

Normal `push` already grows geometrically. Reserving a known size avoids
intermediate growth allocations; it does not eliminate allocations inside the
elements or create valid indices beyond `length`. `T[N]` and `Slice<T>` do not
have capacity reservation methods.

`append(items: Slice<T>): void` copies a run of elements onto the end in one
step. Any argument that converts to `Slice<T>` works: a stored `Array<T>`, a
fixed `T[N]`, a `Slice<T>` parameter, or `embed.StaticBytes` for `u8`:

```z
let output = Array<u8>.withCapacity(64);
const header: u8[2] = [0x7B, 0x22];
output.append(header);
output.append(body); // body: Array<u8> or Slice<u8>
```

The first tier requires a cleanup-free element type: numbers, `boolean`, and
value structs, enums, and fixed arrays built only from those. An element that
owns storage, holds ARC identity or a stored view, or embeds native value
storage is rejected; push each element with an explicit copy instead. The
receiver needs addressable mutable `let` storage, as for `push`, and the call
borrows the receiver `inout` and the elements `in` through the ordinary call
loan check. Appending an Array to itself, or to storage it contains, is
therefore rejected at compile time rather than detected at run time.

Cost: one capacity check, at most one growth of the buffer, and one block copy
of the elements. An empty argument does nothing. Capacity-size overflow and
allocation failure trap as for `push`.

`appendRepeated(value: T, count: usize): void` stores one value `count` times
onto the end in one step: a zeroed table, a run of empty slots, or the missing
tail up to an index.

```z
let buckets = Array<u32>.withCapacity(size);
buckets.appendRepeated(0, size);

// Grow to hold `index`, filling what is missing.
if (flags.length <= index) flags.appendRepeated(DEFAULT, index + 1 - flags.length);
```

It has the same first tier as `append`: a cleanup-free element type, and
addressable mutable `let` storage for the receiver. `value` is an ordinary
by-value argument of the element type and `count` a `usize`. The method only
adds elements; it never shortens the Array.

Cost: one capacity check, at most one growth of the buffer, and `count`
stores. A run of sixteen or fewer is stored inline; a longer one is a fill loop
the C compiler may vectorize or hand to its library. A count of zero does
nothing. Capacity-size overflow and allocation failure trap as for `push`.

`copyWithin(target: usize, start: usize, end: usize): void` copies the
elements in `[start, end)` to the positions from `target` on, as if through a
temporary, so the two ranges may overlap: the form a compaction that slides
live entries down over dead ones takes, or a shift that opens or closes a gap.

```z
// Close the gap at `index`, then forget the last element.
items.copyWithin(index, index + 1, items.length);

// Slide a live run down to where the kept data ends.
bytes.copyWithin(cursor, origin, origin + length);
```

It has the same first tier as `append`: a cleanup-free element type, and
addressable mutable `let` storage for the receiver. The three positions are
ordinary `usize` arguments. The method neither grows nor shortens the Array:
`start <= end <= length` and `target + (end - start) <= length` must hold, or
it traps, as an out-of-range index does. Unlike JavaScript's `copyWithin`, it
neither clamps positions nor counts them from the end.

Cost: three comparisons, then the move: a run of sixteen or fewer is copied
inline, front to back or back to front as the overlap needs; a longer one is
one `memmove`. It never allocates. An empty run, or one moved onto itself,
does nothing after the checks.

`Array<T>` supports move-only native C++ values. `push(value)` transfers the
element into the buffer. Growth allocates native storage, move-constructs each
live element into the new allocation, destroys the old elements, and releases
the old allocation. An indexed element is borrowed rather than extractable;
moving the whole array transfers its buffer without relocating its elements.

`clear()` destroys every live element immediately in reverse order and sets
`length` to zero while retaining the allocation and `capacity` for reuse. It
requires addressable mutable `let` storage and is unavailable through
`readonly Array<T>`, a live element view, or an active `for...of` borrow.

`pop(): Option<T>` removes and transfers the last element, or returns `none`
when empty. Its container work is O(1): it retains capacity without allocating
or resizing the buffer and transfers rather than clones the element.
The returned owner is responsible for cleanup; clearing or reusing
the array does not destroy it. Like any ownership-bearing result, it must be
bound or transferred rather than silently discarded. Native C++ elements use
move construction and retire the moved-from slot; those type-defined operations
can have their own cost. ARC elements preserve shared identity.

```z
let history = Array<String>("Draft", "Published");
const previous = history.pop();
match (previous) {
  some(title) => console.log(title);
  none => console.log("No previous revision");
}
```

Like `clear`, `pop` requires mutable storage and is rejected while the array
is borrowed by a live view or iteration. Popping an element that contains an
arena view transfers the element, not the arena: its original provenance and
lifetime restrictions remain.

A completed collection can permanently surrender mutation without copying its
allocation:

```z
let routes = Map<String, Handler>();
routes.set("open", openHandler);
const handlers: readonly Map<String, Handler> = routes.freeze();
// routes has moved; handlers exposes length, has, get, iteration, and cleanup.
```

`freeze()` consumes named owned `Array`, `Map`, or `Set` storage and returns the
corresponding type-position `readonly` value. The buffer or hash buckets are
transferred unchanged: there is no element copy, allocation, or retain pass at
the freeze boundary. Read operations and iteration remain available; `push`,
`pop`, `set`, `update`, `add`, `remove`, `delete`, `clear`, and a second `freeze`
are absent.
There is no implicit thaw. Construct mutable storage, finish initialization,
then freeze at the publication boundary.

The first `Map` API makes ownership visible without exposing its storage:

```z
import { Map } from "std/collections";

let users = Map<String, User>();
users.set("ada", User({ id: 1 }));

const found = users.get("ada");
const id = match (in found) {
  some(user) => user.id;
  none => 0;
};
```

`set` transfers unique cleanup-bearing keys and value types into the map.
Replacing an entry destroys its previous value. For value types, `get` returns
`Option<view V>`, so lookup does not copy or transfer the stored value;
structural mutation is rejected until that view's last use, also in a `match`
written directly on the lookup:

```zs
match (users.get("ada")) {
  some(user) => {
    users.set("grace", User({ id: user.id + 1 })); // user's last use
  }
  none => {}
}
```

`remove` returns owned `Option<V>`. `delete`
destroys the matching key and value and reports whether they existed, while
`clear` destroys every entry. `has` and `.length` do not mutate storage.

Z classes and Objective-C objects instead preserve their shared reference
identity. `set` retains the identity while the caller remains free to use its
own reference, and `get` returns `Option<V>` with an independently retained
reference. `remove` transfers the map's retained reference into `Option<V>`.

`update` changes an entry in one lookup (native compiler only). It takes the
key, a value to start from when the key isn't there, and an inline closure that
is lent the value:

```z
counts.update(word, 0, (inout n): void => { n = n + 1; });

groups.update(kind, Array<String>(), (inout lines): void => { lines.push(copy line); });

const id = ids.update(name, ids.length, (in id): usize => id);
```

As with `Mutex.withLock`, the closure runs once, before `update` returns, and
the value it is lent cannot leave it. `update` returns what the closure returns,
and `try` inside a closure that `throws` works as it does there.

- `update` borrows the key. It copies the key only when it adds an entry, so a
  key that is already there costs no allocation.
- The starting value is made on every call, also when the key is there.
- A closure that throws on a new key adds nothing. What it changed in an entry
  that was already there stays changed.
- The closure cannot use the map it is updating. The compiler refuses the map's
  name there. If something that the closure calls changes the same map through
  another name, the program stops and names both lines.

Move-only native C++ values use the value contract again: `set` transfers the
owner, `get` returns `Option<view V>`, `remove` move-constructs an owned
`Option<V>`, and replacement, deletion, clearing, growth, and final map cleanup
run the required native moves and destructors. Native keys and copy-only native
values are not supported in the current map tier.

If `V` is cleanup-free and ordinarily copyable, using the matched payload where
an owned `V` is required performs the same implicit by-value load described
above. A cleanup-bearing `view V` never becomes owned implicitly.

Use `copy viewValue` when a cleanup-bearing but recursively copyable value must
become an independent owner. This is an explicit allocation/copy boundary; the
view and its original owner are not consumed.

`Set` uses the same explicit ownership vocabulary:

```z
import { Set } from "std/collections";

let visited = Set<String>();
const inserted = visited.add("settings");
const present = visited.has("settings");
const removed = visited.remove("settings");
const deleted = visited.delete("obsolete");
visited.clear();
```

`add` transfers the value and reports whether it was inserted. If an equal
value is already stored, the existing value remains and the incoming owned
value is destroyed. `remove` borrows its lookup argument and transfers the
stored value through `Option<T>`; ignoring that result destroys it normally.
`delete` destroys the stored value directly and returns whether it existed.
`clear` destroys every stored value, while `has` and `.length` are read-only.

Both collections support direct read-only iteration:

```z
for (const { key, value } of users) {
  console.log(`${key}: ${value.name}`);
}

for (const path of visited) {
  console.log(path);
}
```

A whole Map binding has the displayed type `Map.Entry<K, V>` and exposes
borrowed `.key` and `.value` fields. The same fields may be selected directly by
an object binding pattern. Cleanup-free fields load by value; cleanup-bearing
fields stay borrowed from the entry. A Set binding borrows its stored `T`.
Neither whole elements nor borrowed fields can be moved out, and structural
collection mutation is rejected until the loop ends; use `copy` explicitly when
an independently owned copy is supported. Iteration order is unspecified.

User-defined synchronous iterators implement `Iterator<T>`:

```z
import { Iterator } from "std/iteration";

struct Countdown implements Iterator<i32> {
  current: i32;

  function next(inout this): Option<i32> {
    if (this.current == 0) return Option.none;
    const value = this.current;
    this.current = this.current - 1;
    return Option.some(value);
  }
}

let countdown = Countdown({ current: 3 });
for (const value of inout countdown) {
  console.log(value);
}

for (const value of Countdown({ current: 2 })) {
  console.log(value);
}
```

The explicit `inout` is required for a stored iterator because `next` mutates
its traversal state. A stored value iterator must therefore use `let`; a class
iterator may keep a `const` identity while lending its mutable receiver.
Temporary iterators already have unique compiler-owned storage, so their loop
syntax omits `inout`. Each `some` payload becomes an owned immutable loop
binding and receives normal end-of-iteration cleanup. The stored iterator
survives the loop. Each pass steps the iterator its place holds then, so a body
that assigns a new one there continues with the new one.

`Iterator<T>` is an ordinary trait, so it bounds a type parameter. The body
steps the iterator as it would any stored one:

```z
function sum<I: Iterator<i32>>(inout source: I): i32 {
  let total = 0;
  for (const value of inout source) {
    total = total + value;
  }
  return total;
}

let countdown = Countdown({ current: 3 });
const total = sum(inout countdown); // 6
```

A trait value, as in `let steps: Iterator<i32> = Countdown({ current: 3 });`,
is stepped the same way, by a loop or as the argument of `sum`.

Built-in arrays, slices, maps, and sets keep the borrowed collection semantics
described above and reject `of inout`. Consuming iteration, mutable element
access, cleanup-bearing object-pattern extraction, move-only foreign iterator
elements, and async iteration are not in this tier.

Synchronous generators provide compiler-managed iterator state:

```zs
import { Generator } from "std/iteration";

function noteIdentifiers(count: i32): Generator<i32> {
  let identifier = 1;
  while (identifier <= count) {
    yield identifier;
    identifier = identifier + 1;
  }
}

const identifiers = noteIdentifiers(3);
for (const identifier of identifiers) {
  console.log(identifier);
}
```

The function call returns a cold, move-only `Generator<i32>`; its body starts
when `.next()` or `for...of` first advances it. `.next()` returns `Option<T>`,
and `Generator<T>` satisfies `Iterator<T>` when passed to generic iterator
algorithms. Stored generators deliberately hide cursor mutation, so a `const`
handle uses plain `of identifiers` rather than the `inout` required by a
user-defined value iterator. A function that borrows one with `in` steps it the
same way and leaves it with its owner. Exhaustion, `return;`, and early handle
destruction clean every live suspended local exactly once.

A yielded value that owns storage is transferred to the loop: the `for...of`
binding owns it for one pass and releases it when the pass ends, including on
`break`, `continue`, `return`, and a propagated error, unless the body moved it
away. A generator the loop itself made is destroyed when the loop is left.

`yield` is what selects suspended-frame lowering. A function returning
`Generator<T>` without `yield` remains an ordinary function and may return or
forward an existing generator value.

Generators may explicitly carry a terminal value with a second type argument:

```zs
struct ScanSummary {
  values: i32;
  total: i32;
}

function scanValues(count: i32): Generator<i32, ScanSummary> {
  let current = 1;
  let total = 0;
  while (current <= count) {
    total = total + current;
    yield current;
    current = current + 1;
  }
  return ScanSummary({ values: count, total });
}

const scanner = scanValues(3);
match (scanner.next()) {
  yielded(value) => consume(value);
  complete(summary) => consumeSummary(summary);
}
```

Here `.next()` returns the compiler-provided
`GeneratorStep<i32, ScanSummary>` enum. `yielded(value)` carries one stream
element and `complete(summary)` carries the terminal return exactly once.
Every reachable path in a two-argument generator must `return` its declared
terminal type. Calling `.next()` again after consuming `complete` is a runtime
contract violation.

`Generator<Yield, Return>` deliberately does not satisfy `Iterator<Yield>` and
cannot be used directly with `for...of`: ordinary iteration would silently
discard `Return`. Advance it explicitly and match both outcomes. The
one-argument `Generator<T>` remains the ergonomic sequence form and continues
to satisfy `Iterator<T>`. A loop with `inout` leaves a stored one where it
stopped, so a later loop continues from there:

```z
let lines = readLines();
for (const line of inout lines) {
  if (line.byteLength == 0) break; // the end of the header
}
for (const line of inout lines) {
  console.log(line);
}
```

Generator errors occur during advancement, not cold construction:

```zs
struct ReadError {
  code: i32;
}

function readValues(): Generator<i32> throws ReadError {
  yield 20;
  throw ReadError({ code: 7 });
}

const values = readValues();                 // does not execute or throw
const next = attempt values.next();          // Result<Option<i32>, ReadError>
```

Use `try values.next()` inside a function throwing the same error to propagate,
or `attempt values.next()` to retain the `Result`. A fallible handle is written
explicitly as `Generator<Yield, Return, Error>` when it crosses another type
boundary; `void` occupies the terminal slot when there is no terminal value:

```zs
function consume(
  values: Generator<i32, void, ReadError>
): i32 throws ReadError {
  return match (try values.next()) {
    some(value) => value;
    none => 0;
  };
}
```

Direct `for...of` over a throwing generator is rejected until an explicit
propagation form is designed. This keeps generator errors consistent with Z's
rule that throwing work always appears beneath `try` or `attempt`.

The synchronous lowering supports ordinary statements, `if`, `while`, multiple
`yield` points, owned parameters, and owned yielded values. A `for...of` over
`Array`, fixed arrays, `Slice`, `Map`, or `Set` may suspend: its cursor and
borrowed element projection are stored in the generator frame. Statement
`match` may also suspend; payload bindings remain live in the frame and retain
their normal exact-once cleanup semantics. A value that `get` found stays
readable across the wait, and the collection stays borrowed for the arm. An arm
that waits cannot yet bind a part of a C union, a C++ value, or a struct or enum
with an Objective-C object in it (`Z1000`). Suspending custom-iterator loops,
value-producing match expressions, generator methods and closures (`Z0700`),
borrowed parameters or yielded views, and bidirectional sent values are deferred.

Async generators use the same yield/terminal-result protocol while explicitly
authorizing suspension with `async`:

```zs
import { AsyncGenerator } from "std/iteration";
import { delay } from "std/time";

async function values(): AsyncGenerator<i32, i32> {
  yield 20;
  await delay(1);
  yield 22;
  return 42;
}

async function consume(): i32 {
  const values = values();             // cold: no body execution yet
  const first = await values.next();   // Task<GeneratorStep<i32, i32>>
  const second = await values.next();
  const terminal = await values.next();
  return 0;
}
```

`async` determines which operations are legal in the body; the declared return
shape determines the calling protocol. An ordinary `async function ...: T`
produces a one-shot `Task<T>`. An `async function ...:
AsyncGenerator<Yield, Return>` produces a reusable cold stream handle instead.
Each `.next()` creates one awaited advancement task and resumes the same
persistent frame until the next `yield`, terminal `return`, or `throw`.

Fallible async generators keep cold construction non-throwing and attach the
error to advancement:

```zs
async function rows():
  AsyncGenerator<Row, void, DatabaseError> throws DatabaseError {
  yield row;
  throw error;
}

const rows = rows();
const observed = attempt await rows.next();
```

One-argument, nonthrowing async generators have a natural sequential loop:

```zs
for await (const event of events()) {
  await record(event);
  if (event.complete) break;
}
```

The loop awaits one `.next()` advancement at a time. `continue`, `break`,
`return`, and suspension in the body preserve exact-once yielded-value cleanup.
A temporary stream such as `events()` is owned and destroyed by the loop. A
stored handle remains usable after an early `break`. Async generators with a
terminal return remain explicit `.next()` consumers so the terminal value
cannot be discarded.

A throwing async sequence makes propagation visible on the complete loop:

```zs
async function loadRows(): i32 throws DatabaseError {
  let count = 0;
  try for await (const row of rows()) {
    count = count + 1;
  }
  return count;
}
```

`try for await` accepts `AsyncGenerator<Y, void, E>` and requires the enclosing
async function to declare the same `throws E`. It is the loop equivalent of
`try await stream.next()`: an advancement error ends the loop, cleans the
active yielded value and stream frame exactly once, and propagates `E`.
Nonthrowing streams reject the unnecessary `try`. Local recovery remains
explicit `attempt await stream.next()` so its control flow and partial progress
are visible.

Async iteration also supports object patterns for yielded value structs:

```zs
for await (const { topic: selectedTopic, value } of events()) {
  await record(selectedTopic, value);
}
```

The yielded aggregate is consumed by the loop. Selected owned fields move into
their pattern bindings; unselected fields remain in hidden iteration storage.
Both sets are cleaned exactly once on normal advance, `continue`, `break`,
`return`, propagation, or cancellation. Moving a selected binding again inside
the body transfers that field normally. A yielded struct with custom `deinit`,
native RAII value storage, or opaque foreign cleanup must instead be bound and
moved as a complete value because partial destruction would violate its
contract.

The executable tier supports persistent `if` and `while`, `break` and
`continue`, built-in `Array`/fixed-array/`Slice`/`Map`/`Set` `for...of`
cursors, borrowed `match (in value)` statement payloads, and consuming owned
enum matches across both `yield` and ordinary awaits such as `delay`.
Only the selected arm runs. A value-producing arm may suspend before its final
expression or explicit `select`; `return` and `throw` still exit the enclosing
async function directly:

```zs
return match (lookup) {
  found(job) => {
    const score = await calculate(job.id);
    select job.id + score;
  }
  missing(code) => throw LookupError({ code });
};
```

The enum subject is moved into hidden frame storage exactly once. A whole
payload binding becomes the selected arm's owner; object-pattern fields remain
borrowed from the hidden payload. Live-state cleanup covers normal selection,
`break`, `continue`, return, error propagation, and cancellation. The selected
result may itself own ARC identity, a `String`, a Z value with `deinit`, or
move-only native storage. A directly awaited owned value transfers from its
hidden suspension slot without copying. Async generator methods, async patterns
beyond value-struct object fields, and borrowed parameters/yields remain
explicit follow-up layers.

An async function that is not a generator may `await` inside a `for...of` over
an `Array`, fixed array, `Slice`, or `Map` in the native compiler: the loop's
position and its borrowed element stay in the task frame across the wait, and
the collection stays borrowed for the whole loop, so the body cannot change
it. Stage 0 allows a suspending collection loop in an async generator only and
reports `Z0704` elsewhere.

```zs
async function upload(files: Array<File>): i32 {
  let sent = 0;
  for (const file of files) {
    const size = await send(file);
    sent = sent + size;
  }
  return sent;
}
```

In either kind of async function the native compiler rejects a loop that
suspends when its collection is reached through a class reference
(`for (const item of cart.items) { await ...; }`, or `this.items` in a class
method): another holder of the reference can change the collection during the
wait. This is `Z0704`. The end of a block that started a worker or a task, and
the end of an `async scope`, suspend too. A loop over such a collection that
does not suspend is accepted. The same holds for a `match` on a class object's
field, and on a value that `get` found through a class reference: the arm cannot
`await` and then read the value, so copy it first (`const kept = copy found;`).
A number or a boolean is a copy already. A `view` local follows the same rule.
One that looks into a value the function owns, or was lent, can be used before
and after a wait:

```z
async function show(rows: Array<Row>): void {
  const first = view rows[0];
  await delay(1);
  console.log(first.name);
}
```

One that looks through a class reference (`view page.rows[0]`) has to be done
with before the wait. An async function's `for...of` steps a
collection only; a `Generator<T>` or an `Iterator<T>` there is `Z0700`.

`Map` and `Set` use open-addressed hashed buckets for amortized O(1) lookup and
membership. Owned entries remain in compact storage, while rehashing moves only
bucket indices; it does not copy or duplicate user-owned values. Built-in
keys/elements include integers, `boolean`, `String`, and payload-free Z or
native enums. Floating-point keys remain excluded because `NaN` does not supply
the required equivalence relation.

Readonly value structs can opt into nominal custom hashing:

```z
import { Map } from "std/collections";
import { Hashable, Hasher } from "std/hash";

readonly struct ProjectKey implements Hashable {
  workspace: String;
  path: String;

  function equals(in other: ProjectKey): boolean {
    return this.workspace == other.workspace && this.path == other.path;
  }

  function hash(inout hasher: Hasher): void {
    hasher.add(this.workspace);
    hasher.add(this.path);
  }
}

let projects = Map<ProjectKey, i32>();
```

The standard `Hashable` requirement conceptually uses
`equals(in other: this)` and `hash(inout hasher: Hasher)`. Equal values must
feed identical components in identical order. `Hasher` owns mixing and final
hash production; implementations feed supported scalars, Strings, enums, or
nested `Hashable` values through `add`. Requiring readonly value keys prevents
mutation from making an inserted bucket unreachable.

`Set<T>` applies the same contract to its element because the stored value is
also the lookup key. The fixed-point compiler supports scalar, String, enum,
and readonly nominal `Hashable` elements across `add`, `has`, `remove`,
`delete`, and `clear`; `remove` transfers the owned element through
`Option<T>`, while `delete` destroys it in place.

Natively an object is a key or an element too, found by its identity. A type
that can't be hashed, such as an `Array`, an `Option`, an enum with payloads, or
a struct that isn't `Hashable`, is refused where the `Map` or `Set` is written;
in a generic function, for each type it is used with.

`Map` supports ordinary Z values, shared Z-class and Objective-C identity,
ARC-managed function values, and move-only native C++ values. Inserting a
function value retains its callable handle, `get` returns an independently
retained `Option<Handler>`, and `remove` transfers the Map's retained handle.
Replacement, `delete`, `clear`, and Map destruction release stored handlers
exactly once. An owned capturing handler must use a `move` closure because a
borrowed closure cannot escape into collection storage. Weak values, native
keys, and copy-only native C++ values still wait for their distinct storage
rules. A Z value struct may provide an explicit owned wrapper where that is
already safe.

## Ownership-preserving replacement

`std/memory` exports `replace` for exchanging initialized storage while
transferring its previous value to the caller:

```z
import { replace } from "std/memory";

let current = Resource({ id: 1 });
const next = Resource({ id: 2 });
const previous = replace(inout current, move next);
```

The first argument is an exclusive `inout` loan and must name mutable,
initialized storage. The replacement must have exactly the same type. A named
ownership-bearing replacement uses explicit `move`; a freshly constructed
value may be passed directly. The old owner becomes the return value and the
target remains initialized, so both are cleaned exactly once unless moved
again. This is not synchronization: shared cross-thread state must still be
exchanged while protected by `Mutex<T>` or an executor.

The generated operation is a direct native exchange—load the old value, store
the replacement, and return the old value—with no allocation, retain, release,
or copy. Direct ARC class bindings carry their alias identity and local-
uniqueness evidence with the corresponding owner. View-bearing stored values
and aggregates containing nested ARC class references are rejected in the
first tier because exchanging them also requires complete provenance transfer.

## Arena regions

`std/memory` provides the first explicit region allocator without a new keyword
or source-level lifetime parameter:

```z
import { Arena } from "std/memory";

let scratch = Arena({ initialCapacity: 65536 });
const header = scratch.create(Document({ id: 20 }));
const body = scratch.create(Document({ id: 22 }));
const answer = inspect(header) + inspect(body);
scratch.reset();
```

`Arena` is a move-only value owner and therefore uses `let`: both `create` and
`reset` mutate its descriptor. `create(value)` follows ordinary ownership
rules—copyable values may copy while cleanup-bearing and move-only values
transfer—and returns an inferred read-only `view T`. Addresses remain stable,
so later `create` calls are permitted while earlier views are live. A view can
be read directly or passed to a synchronous `in T` parameter.

`reset()` destroys tracked values in reverse creation order, releases all arena
pages, and leaves the arena reusable. Scope exit performs the same cleanup.
Cleanup-free values carry no per-value destructor record; Z `deinit`, ARC
fields, owned native handles, and C++ RAII fields are tracked when present.
Reset, move, and scope destruction are rejected while a view has a later use.
The options object is optional. `initialCapacity` reserves the first page size
and remains a performance hint: the arena is still growable and uses the same
safety and cleanup rules after it adds more pages.

Native lowering uses aligned stable pages plus type-specific create
helpers; cleanup-bearing values register one reverse-order cleanup record while
cleanup-free values register none. A selective import may give a standard type
another name, as `import { Arena as Region } from "std/memory";` or
`import { Map as Dict } from "std/collections";` does: it is the same type
wherever that name is written.

A local value struct may retain multiple views from one proven owner and then
move directly into that same Arena:

```z
struct Span {
  first: view Coordinate;
  last: view Coordinate;
}

const pending = Span({ first, last });
const stored = scratch.create(pending);
const answer = inspect(stored); // synchronous `in Span`
```

The composite must be an inferred `const`, cannot be copied, and cannot mix
owners. Its `view` fields lower to borrowed pointers and are never destroyed;
any ordinary owned fields still receive normal reverse cleanup. This permits
fixed compiler-shaped relationships without exposing lifetime parameters.

A populated `Array` can collect several such composites when all elements have
that same owner:

```z
const firstSpan = Span({ first, last });
const secondSpan = Span({ first: last, last });
const pendingSpans = Array<Span>(firstSpan, secondSpan);
const spans = scratch.create(pendingSpans);
const answer = inspect(spans[0]);
```

Construction consumes each view-bearing element. The Array is an inferred
`const`, carries one Arena's provenance, and may move only into that Arena.
Its buffer receives normal Arena cleanup, while the view fields remain borrowed
pointers.

A synchronous function can close an Arena and its dependent graph into one
move-only returned owner. The bundle is an ordinary `readonly struct`: it must
declare exactly one direct `Arena` field, while its other fields may contain
views or view-bearing `Array`, `Map`, and `Set` storage proven to come from that
Arena.

```z
struct SyntaxNode {
  kind: i32;
}

struct NodeRef {
  node: view SyntaxNode;
}

readonly struct ParsedFile {
  arena: Arena;
  roots: Array<NodeRef>;
}

function parse(): ParsedFile {
  let arena = Arena();
  const node = arena.create(SyntaxNode({ kind: 42 }));
  const roots = Array<NodeRef>(NodeRef({ node }));
  return ParsedFile({ arena: move arena, roots: move roots });
}
```

Construction is the visible region-closing proof: the named Arena is moved
explicitly, every dependent field must already carry that same Arena identity,
and any old local views into the Arena become unavailable. The completed bundle
can return across module boundaries, move into an owned synchronous parameter,
or be inspected through `in ParsedFile`. Field projections inherit the bundle
as their owner, so the internal views remain valid for exactly as long as the
bundle remains live. Dependent fields are destroyed before the Arena regardless
of declaration order. The bundle itself adds no heap allocation, retain, or
runtime provenance tag: both emitters lower it to an ordinary C value struct
containing the Arena descriptor and dependent owners.

The first closed-region tier deliberately rejects mutable bundle fields,
multiple direct Arenas, mixed owners, struct spread, nesting the bundle inside
another owner or collection, closure capture, generators, and async suspension.
Those are separate provenance relationships rather than reasons to weaken the
safe synchronous return path.

An empty `let` Array starts without provenance. Its first consuming `push`
establishes the owner, and every later element must come from that Arena:

```z
let spans = Array<Span>();
spans.push(Span({ first, last }));
spans.push(secondSpan);
const stored = scratch.create(spans);
```

The first push may also appear in exhaustive `if` or `match` branches when every
continuing path establishes the same Arena:

```z
let spans = Array<Span>();
if (preferPrimary) {
  spans.push(primarySpan);
} else {
  spans.push(fallbackSpan);
}
```

A missing branch or a branch using another Arena is rejected at the join. A loop
body cannot establish provenance because it may execute zero times. Once
provenance is established, later same-owner pushes may occur in control flow.
`push` remains forbidden while an element view or iteration loan is live because
growth can relocate the buffer.

An enum may carry one region edge in variants that contain a named one-owner
view-bearing value struct, while alternatives such as `none` carry no active
edge:

```z
enum StoredSpan {
  primary Span,
  none,
}

struct Node {
  span: StoredSpan;
}

const pendingSpan = StoredSpan.primary(Span({ first, last }));
const pending = Node({ span: pendingSpan });
const node = scratch.create(pending);
const active = node.span;

return match (in active) {
  primary(span) => inspect(in span);
  none => 0;
};
```

The payload constructor consumes its payload and the active enum value inherits
that payload's single Arena identity. An ownerless constructor records that no
region is currently reachable. The enum may nest through value structs;
owner-bearing values can be stored only in their Arena, while a proven
ownerless value can be stored in any Arena. `match (in value)` is required and
gives the direct payload binding the same provenance for the arm.

`if` and `match` expression joins use a small provenance lattice: ownerless plus
Arena A becomes conservatively Arena A, two Arena A paths remain A, and Arena A
plus Arena B is rejected. This is compile-time flow evidence, not a runtime tag
or reference-counted region handle. The first tier still rejects direct
`view T` payloads, mixed-owner payloads, object destructuring, copying,
consuming matches, mutation, escape, and suspension.

Recursive Arena graphs use `Option<view T>` for a nullable same-region edge:

```z
struct Node {
  value: i32;
  next: Option<view Node>;
}

const tail = scratch.create(Node({
  value: 22,
  next: Option<view Node>.none,
}));
const head = scratch.create(Node({
  value: 20,
  next: Option<view Node>.some(tail),
}));
```

`none` is ownerless. `some(tail)` consumes no pointee; it records the same Arena
provenance as `tail`, making `head` storable only in `scratch`. Only a proven
borrowed view may enter this Option. The runtime representation is exactly one
nullable pointer in both compiler frontends, so inspection adds no tag or ARC
traffic.

A mutable local `Map<K, V>` or `Set<T>` can establish the same single-Arena
provenance when its stored view-bearing value is a named value struct:

```z
let symbols = Map<String, SymbolLink>();
symbols.set("main", SymbolLink({ declaration }));
const storedSymbols = scratch.create(symbols);
```

For a Set, `T` must additionally be readonly and implement `Hashable`; its
`equals` and `hash` methods may inspect the embedded views synchronously. The
first `set` or `add` fixes the collection's Arena owner; later values and the
eventual `Arena.create` transfer must agree. `Map.get` returns `Option<view V>`
into Map storage and therefore loans the Map against structural mutation.
Empty view-bearing Maps and Sets require `let`; direct view values, mixed
owners, and first insertion inside a loop are rejected. Native fixed-point
lowering covers the complete hashed mutation surface for both shapes.
`Map.get` uses the nullable view niche; `Map.remove` and `Set.remove` return
tagged owned Options whose Arena proof follows the transferred value. `delete`
destroys one match and returns `boolean`; `clear` destroys all entries but
retains allocated storage and the established Arena proof for compatible reuse.

The first region tier is synchronous and single-threaded. Arena views cannot be
returned, captured by stored or escaping closures, passed as owned or mutable
values, or held across `await`. View-bearing composites additionally cannot
enter classes; ordinary collection storage is limited to compatible-owner
Arrays, Map values, and Set elements, enum storage is limited to the variant-sensitive
one-owner rule above, and recursive edges are limited to same-Arena
`Option<view T>`. Their
only eventual owning destination is their provenance Arena. A synchronous
inline closure accepted through an `in`
function parameter may read the view and ends its loan when the call returns.
Direct class/reference-identity roots are excluded, although an arena-owned
value struct may contain ARC fields. Allocation failure currently traps.
Loop-carried establishment, broader recursive enum graphs, async
regions, thread transfer, page reuse, and allocator parameters remain later
tiers.

## Generics and traits

Generics use TypeScript-shaped angle brackets and are monomorphized for native
values. Call sites infer type arguments from ordinary arguments where possible.
Multiple nominal constraints use intersections:

```z
function describe<T: Measured & Named>(in value: T): String { ... }
```

A bound may also be an imported Objective-C class. The class and its
subclasses meet it, imported or written in Z. In the body, a value of the type
parameter has that class's members, works with `instanceof`, and converts to the
class and to the classes it extends:

```z
@thread(main)
function hide<V: AppKit.NSView>(view: V): V {
  view.hidden = true;
  return view;
}

hide(closeButton).setTitle("Close");   // the result is still an NSButton
```

A class can extend such a type parameter, which gives several Objective-C
classes one subclass body. Each instance is an Objective-C class of its own:

```z
@thread(main)
class Tracked<Base: AppKit.NSWindow> extends Base { ... }

const main = new Tracked<AppKit.NSWindow>(frame);
const hud = new Tracked<AppKit.NSPanel>(frame);
```

See [One body for several superclasses](objc-subclass-design.md#one-body-for-several-superclasses).

Traits may also be generic. `trait Source<T>` describes a family of nominal
contracts, and `implements Source<i32>` is checked against that concrete
specialization. A constraint may name the same specialization:

```z
trait Source<T> {
  function next(inout this): Option<T>;
}

function inspect<T: Source<i32>>(inout source: T): i32 {
  return match (source.next()) {
    some(value) => value;
    none => 0;
  };
}
```

Generic traits remain statically dispatched. The fixed-point compiler
specializes a constrained generic for its concrete argument and emits a direct
call to that concrete method; it does not allocate a trait object or consult a
vtable, unless the argument is itself a [trait value](#trait-values). The
concrete demand may originate in another module, including a
private downstream type: the specialization remains owned by the generic's
declaring module while its semantic type identity and cleanup contract come
from the consumer. This works for generic free functions and independently
generic methods.

A type argument may be `void` where it names only a result. In the fixed-point
native compiler, a call such as `around((): void => { ... })` infers `R = void`
for `function around<R>(body: () => R): R`. A `void` local
(`const result = body();`) has no storage: its initializer runs as a statement.
In a function returning `void`, `return result;` and `return body();` run the
value, then return. `void` is still not a value type, so a parameter or field
whose type is `void`, or becomes `void` through a type argument, is rejected
("void is not a value type"). Stage 0 cannot infer `R = void` and rejects
returning a `void` value.

### Trait values

A trait name used as a type is a trait value: it holds any implementor, and a
call through it dispatches to that implementor's method at run time. It follows
the rules a generic `T: Trait` value follows; only the call is dynamic.

```zs
trait View {
  function measure(width: f64): f64;
  function render(inout frame: Frame): void;
}

let children = Array<View>();
children.push(Split({ ratio: 0.5 }));   // a struct moves into a box
children.push(pane);                    // a class reference or object is shared
for (const child of children) { total = total + child.measure(width); }
```

- An implementor becomes a trait value wherever the trait is expected: an
  initializer, an assignment, an argument, a return, or an element. It must name
  the trait in `implements`.
- In a generic body, a value of a type parameter becomes a value of any trait
  that bounds it, type arguments included: `T: Source<i32>` gives a
  `Source<i32>`. The rules here apply to the type each caller chooses, so a
  caller that chooses a `@thread(main)` type for a trait that isn't gets the
  error, with a note where the body converts the value.
- A trait value meets a bound on its own trait: the type parameter is then the
  trait, and the body calls through the value. With
  `function total<V: View>(in views: Array<V>): f64`, `total(children)` takes
  the `Array<View>` above. A trait with a requirement that has type parameters
  does not meet its own bound, because a trait value cannot call it; the error
  names the requirement.
- A trait value owns what it holds. It moves by default and cannot be copied
  with `copy`; dropping it runs the implementor's cleanup.
- A stored implementor passed to an `in` parameter of the trait type is lent
  without a box. An `inout` or `out` parameter of the trait type needs a binding
  of the trait type, because the callee may store a different implementor.
- Every non-static requirement without type parameters can be called. `inout
  this` needs a `let` binding, `move this` consumes the trait value, and a
  throwing requirement is called with `try` or `attempt`.
- A trait value does not cross threads. `@thread(main) trait View` binds every
  requirement to the main thread; an implementor marked `@thread(main)` becomes
  a value only of such a trait.
- A generic trait instance is its own trait type. `Source<i32>` holds
  implementors that name `Source<i32>` in `implements`, directly or as
  `Repeat<T> implements Source<T>` at `T = i32`; a `Source<String>` is a
  different type.

`value instanceof Type` checks which implementor a trait value holds, and the
true branch narrows a named local or parameter to that type, as it does for
Objective-C classes:

```zs
let child: View = Label({ text: "hi" });
if (child instanceof Label) {
  child.text = "hello";        // the held struct, in place
  const owned: Label = child;  // moves it out; `child` is moved
}
```

- `Type` must be a struct or class, an Objective-C subclass written in Z
  included, that names the trait in `implements`, with
  its type arguments (`child instanceof Box<i32>`); any other type is an error,
  because the check could never be true. The value must be in storage.
- The narrowed binding reads, borrows, and (through `let`) mutates the held
  implementor in place; nothing is copied.
- Passing it to an owned parameter, returning it, or binding it moves the
  implementor out: the box is freed and the trait value counts as moved. A
  struct with no cleanup is copied out instead, and a class reference is
  shared, so the trait value stays usable.
- Assigning to the narrowed binding takes any value of the trait; it stays
  narrowed only when given the narrowed type again.
- A closure cannot capture the narrowed binding; capture a copy.
- The check is one compare of the trait value's vtable pointer. It is constant
  `false` when the program never converts that type to the trait.

An async requirement awaits through a trait value like any async method,
including `task value.method()`:

```zs
trait Loader {
  async function load(key: i32): String;
}

async function show(in loader: Loader): String {
  return await loader.load(1);
}
```

- Each implementor's method then runs in its general async frame, which the
  trait value's vtable entry starts. A struct implementor's async method takes
  `move this`, so its requirement does too: the call consumes the trait value.
- A method whose body that frame cannot hold yet is a located `Z1000` on the
  method, with the reason. A method of a `@thread(main)` type is a `Z1000` too.
- A program that never awaits the requirement through a trait value leaves
  its implementors' methods as they are.

Trait values are native-only: Stage 0 reports the trait as an unknown type.

Transparent aliases name an existing type without changing representation,
ownership, ABI, or assignability:

```zs
export type Operation = (left: i32, right: i32) => i32;
type Values = Array<i32>;

function apply(operation: Operation, left: i32, right: i32): i32 {
  return operation(left, right);
}
```

Aliases may be exported and imported selectively or through a namespace.
Construction and static lookup through an aggregate alias resolve directly to
the underlying aggregate. Alias chains are supported, while recursive cycles
are compile-time errors. Generic alias declarations such as `type Lookup<T> =
Map<String, T>` remain deferred. An alias is not an opaque type or newtype and
therefore adds no conversion or runtime boundary.

The native compiler replaces every alias in a written type before it checks
the program, so a rule about a type, such as what may hold a `view`, is the
same under each of its names. Errors and the types that editors show for
locals spell the type itself.

Methods may introduce type parameters independently of their owner. Natively a
type parameter needs a name that isn't a type already in view: a declared or
imported type, an alias, a built-in type, or its owner's type parameter.
Arguments are inferred at the call site or supplied explicitly:

```z
struct Slot {
  occupied: boolean;

  function choose<T>(primary: T, fallback: T): T {
    if (this.occupied) return primary;
    return fallback;
  }
}

struct Utility {
  static function preserve<T>(value: T): T { return value; }
}

const inferred = slot.choose(20, 22);
const explicit = Utility.preserve<i32>(42);
```

When arguments do not mention every type parameter, a direct call may use its
result contract as inference evidence. Local annotations, assignment targets,
and enclosing function returns provide that context:

```z
function absent<T>(): Option<T> { return Option<T>.none; }

const local: Option<i64> = absent();

function load(): Option<i32> {
  return absent();
}
```

An unannotated `const local = absent();` remains ambiguous and requires either a
destination type or explicit type arguments. Context narrows inference; it does
not create a default generic argument.

A closure or named function passed where a function type is expected binds the
type parameters that type mentions, from its parameter, result, and error
types. This covers call arguments and the fields of a generic struct literal:

```z
struct Computed<T> { compute: () => T; }
function wrap<T>(run: () => T): Computed<T> { return Computed<T>({ compute: run }); }

const wrapped = wrap(move () => "x");               // Computed<String>
const counted = Computed({ compute: move (): i32 => 42 }); // Computed<i32>
```

A closure's own parameter types still come from its annotations or from
settled context, never from an unbound type parameter. Stage 0 refuses this
inference and requires explicit type arguments.

An instance of a generic owner may also call a separately generic instance
method. A static method whose owner and method both introduce independent type
parameters is deliberately deferred until that two-level specialization syntax
is designed. The fixed-point compiler demand-specializes direct generic free
functions and executes independently generic instance methods on concrete
generic value structs plus independently generic static or instance methods on
non-generic owners. It also materializes demand-driven generic ARC classes with
synthesized object initialization, specialized ordinary instance methods,
atomic retain/release, custom `deinit`, and automatic cleanup of concrete owned
fields. Custom constructors, weak-reference lowering, and class-field defaults
for those specializations remain staged. Inferred and explicit calls share one concrete body;
cross-module aliases preserve the declaring module's identity, and ordinary
ownership-bearing results and typed `throws` keep their existing semantics.
Calls from one generic free-function body into another recursively propagate
their concrete demand, including across module boundaries. Method lowering keeps
the owner's substitutions separate from the method's own inferred or explicit
substitutions.

`|` is reserved for union-like type composition; it is not the spelling for
requiring multiple trait conformances.

## Closures and function values

Arrow closures follow TypeScript-shaped parameter and return syntax. Captures
borrow by default. `move` creates an owned capture when a closure must escape:

```z
const deferred: () => i32 = move () => resource.value;
```

A `move` closure owns its captures, but lends them to its body, which can run
again. Passing a captured value on, returning it, or capturing it in another
`move` closure is an error where that would move it; `copy` gives each run its
own:

```z
function announce(name: String): () => void {
  // move () => keep(name)            // error: cannot move captured value "name"
  return move (): void => keep(copy name);
}
```

A captured class object, function value, `Weak` handle or `Option` of one is
shared: plain use passes on a reference, and the closure keeps its own. An
explicit `move` of it is the same error; leave out the `move`.

A closure passed directly to `thread.spawn`, to `Mutex.withLock`, or, when it is
async, to `TaskScope.schedule` runs once, so its body may give its captures
away.

A borrowed capture observes the original binding rather than a creation-time
snapshot, regardless of whether the closure has an expression or block body:

```z
let count = 10;
const read = (): i32 => count;
count = 42;
const observed = read(); // 42
```

A closure passed straight to a call may borrow in any function. One stored in a
local may borrow only where its function never waits: an async function that
awaits, an async closure, and a generator can't keep what it reads in place, so
the native compiler reports `Z0700`. Write such a closure with `move`.

Calling a closure that borrows counts as making the changes in its body. A
change that can't be written at some place can't be made there by calling a
closure either:

```z
let items = Array<String>("one", "two");
const reset = (): void => { items = Array<String>(); };

for (const item of items) {
  // reset();                 // rejected: it changes "items", which this loop is reading
  console.log(item);
}
reset();                      // accepted
```

The same goes for a value that `match (in value)` looks into, for one with a live
`view`, and for one that the same call lends as `in` or `inout`:

```z
function each(in items: Array<String>, in work: () => void): void { work(); }

// each(items, (): void => { items = Array<String>(); });
//                            // rejected: the call is using "items"
```

A check ends where a closure may take it back. `forget()` below stores null, so
`link` may be null again after it:

```z
let link: Foundation.NSURL | null = start;
const forget = (): void => { clear(out link); };
if (link != null) {
  open(link);
  forget();
  // open(link);              // rejected: link may be null
}
```

A `move` closure has its own copies, so calling it changes nothing outside it.

The native compiler executes synchronous borrowed scalar and cleanup-free
value-aggregate captures with stack-backed environments, including mutation
through `inout` helpers. Cleanup-bearing borrowed captures and environments
inside async enclosing functions remain explicit native lowering boundaries;
see [bootstrap status](bootstrap-status.md).

A read-only `view` may be captured only where the destination proves that the
closure cannot escape:

```z
const item = store.at(0);
const observed = inspect(() => item.value); // inspect takes `in operation`
store.append(next);                         // valid after inspect returns
```

For a capturing inline callback passed to a synchronous Z `in` parameter, both
checkers inspect the receiving implementation. Direct invocation and forwarding
to another proven synchronous named helper are accepted. Returning, storing,
aliasing, or capturing that callback is not a nonescape proof. Recursive,
dynamic, raw, and deferred forwarding remain conservative: use an owned `move`
closure when the call cannot be proven bounded. This proof is attached to the
known implementation, not to the structural function type.

The same proof carries executor isolation. A closure literal passed to a proven
non-escaping callback parameter runs only during the call, on the caller's
executor, so its body receives the caller's executor proof. A thread-free helper
can therefore take a callback from `@thread(main)` code that uses main-isolated
state:

```z
function measure(in run: () => i32): i32 { return run(); }

@thread(main)
function render(in box: Box): i32 {
  return measure(move (): i32 => box.get()); // Box is `@thread(main)`
}
```

A callee that keeps or returns the callback grants nothing, and a closure nested
inside the callback gets proof only from its own destination. Stage 0 grants the
caller's executor to every closure passed to an `in` parameter. That is sound
only while executor-local function values cannot cross threads, so the native
compiler requires the nonescape proof.

`in` does **not** promise that every callable can never be retained. An already
owned callback can be copied safely; an inline stack-backed environment cannot:

```z
function preserve(in callback: () => i32): () => i32 {
  return callback;
}

const count = 42;
// preserve((): i32 => count);       // rejected: borrowed environment may escape
const saved = preserve(move (): i32 => count); // owns its captured snapshot
```

Imported Objective-C blocks with ARC-backed retain/release hooks remain
retainable. The nonescape check does not replace their native ownership contract
with the rules for a stack-backed Z closure. No runtime escape check is added.

Owned closure environments use ARC. Noncapturing closures can lower directly to
native function pointers where the foreign ABI permits it. `weak` captures may
break class/closure cycles.

A closure in a method or constructor captures `this` as it would a parameter
named `this` whose capability is the receiver's mode; a constructor's `this` is
mutable. A borrowed callback may read the receiver and, under `inout this`,
mutate it. A `move` closure retains a class receiver, copies a struct receiver
whose fields are all Copy, and takes ownership of a `move this` receiver. It
cannot move a struct with owned fields out of `in this` or `inout this`, and a
captured `in this` gains no mutable access. A class that stores a closure
capturing `this` keeps itself alive; capture a weak reference instead:

```z
const owner = weak this;
const handler = move (): void => {
  match (attempt owner.upgrade()) {
    success(button) => console.log(button.label);
    failure(error) => {}
  }
};
```

Stage 0 refuses every `this` capture.

Function types carry their error effect:

```z
struct DecodeError {
  code: i32;
}

type Decoder = (bytes: Slice<u8>) => Message throws DecodeError;

function decode(in operation: Decoder, bytes: Slice<u8>): Message throws DecodeError {
  return try operation(bytes);
}
```

A named throwing function or a closure with the same signature can initialize
`Decoder`. When a destination function type supplies `throws DecodeError`, the
closure body is checked in that error context, so it may use `throw` without
repeating the effect on the literal. An unconstrained closure can spell the
effect explicitly as `(bytes: Slice<u8>): Message throws DecodeError => { ... }`.
Calling either form still requires `try` or `attempt`; function values do not
erase error handling. The error type is part of the function type and ABI.

A function that cannot fail, synchronous or `async`, is accepted where the same
function type plus `throws E` is expected: as an argument, initializer,
assignment, return value, field, or element. It never fails there, and callers
still use `try` or `attempt`:

```z
function refresh(): void {}
async function fetch(): i32 { return 6; }

function register(effect: () => void throws NotReady): void { ... }
async function load(work: async () => i32 throws NotReady): i32 throws NotReady {
  return try await work();
}

register(refresh);                        // a named function
const effects = Array<() => void>(refresh);
register(effects[0]);                     // a function value
try await load(fetch);                    // an async function
```

Only the error effect may be added. Parameters and their capabilities, the
result type, `async`, and the executor must match exactly; one error type does
not convert to another; and a collection keeps its element type, so an
`Array<() => void>` is not an `Array<() => void throws E>`. An async function
that returns an `AsyncGenerator` does not convert. A named function converts
without allocating. A function value is held by a small reference-counted
adapter that returns its result as success, so the converted value is a new
callable rather than the original. Each call through a converted async function,
named or a value, also allocates a small task that awaits the function's own:
cancelling the call cancels that task, and its result moves out as success.
Stage 0 requires the exact function type.

Nested closures forward free captures automatically:

```z
const save = move (): void => {
  const control = scope.schedule(thread.main, async move (): void => {
    const worker = thread.spawn(async move (): void => {
      await presenter.saved();
    });
    await worker;
  });
  if (!control.accepted) presenter.closing();
};
```

`presenter` is captured through every intervening closure without relay
bindings. Each boundary still applies its own rules: borrowed closures cannot
escape, escaping closures require `move`, native-thread captures must be
transferable, and executor-isolated identity remains opaque off its executor.
Parameters and locals in an intervening closure shadow outer names normally.

## Strings and console

`"text"` and `'text'` are ordinary string literals. Backticks are template
strings and use `${expression}` interpolation. `String` is an owned UTF-8 value;
`cstring` is a borrowed native C string view. The standard console is explicit:

```z
import console from "std/console";
console.log(`answer=${answer}`);
```

`${...}` accepts the values console formats: numbers, booleans, `String` and
`view String`, `cstring` (its bytes up to the NUL, or `null`), and Z structs,
enums, classes, `Option`/`Result`, and arrays or Slices of them. On Apple
targets a non-null `NSString` part is copied in as its UTF-8 bytes; a
nullable `NSString` must be narrowed first, for example with `if (name != null)`
(`Z0401`), so nil never reaches the text.

String storage operations name their unit explicitly:

```z
const source = "export function main() {}";
const bytes: usize = source.byteLength;
const first: u8 = source.byteAt(0);
const keyword = source.copyBytes(0, 6);
if (source.isEmpty) console.log("empty source");
```

`byteAt(index)` checks its index. `copyBytes(start, end)` uses a half-open range,
creates an independently owned `String`, and checks both bounds and UTF-8
boundaries. Binary-facing code and internal text slicing should use these
explicit byte operations. `String.length` is reserved for a Unicode
grapheme-counting text API; it is not implemented by treating UTF-8 bytes or
JavaScript UTF-16 code units as characters. `byteLength` is constant-time; the
eventual grapheme-aware `length` may require a text scan.

`viewBytes(start, end)` looks at the same bytes without copying them (native
compiler only). It takes the same range as `copyBytes`, makes the same checks,
and gives a `view String`:

```z
const line = "name=ada".copyBytes(0, 8);
const name = line.viewBytes(5, 8);     // view String, tied to line
if (name == "ada") console.log(name);
const kept = copy name;                // an independent String
```

While the view is in use, the text it looks into can't be changed, moved, or
freed. The text needs a name for that: a call result or a template is stored in
a `const` first. A part of a part is tied to the same text. To keep a part
longer, in a field, a list, or a `move` closure, copy it. A struct field of type
`view String` takes a whole text, not a part of one.

A function can return a `view String` when it looks into a text the caller
lends:

```z
function scheme(in url: String): view String {
  if (!url.contains(":")) return "";
  return url.viewBytes(0, url.byteIndexOf(":") ?? 0);
}
```

The caller's text stays as it is for as long as the result is used. When the
result may look into more than one input, all of them do. The `return` names the
text itself, or gives a literal, which is never freed; a view kept in a local
first can't be returned (`Z0206`). The function is synchronous and doesn't
throw, and a struct's method can return a part of the struct's own text the same
way. Such a function can't be used as a function value, and an `Option` of a
part can't be returned yet.

`startsWith(prefix)` and `endsWith(suffix)` report whether a string begins or
ends with another string's exact UTF-8 bytes (native compiler only). The
argument is borrowed and nothing is allocated. An empty prefix or suffix always
matches, and one longer than the string never does.

Four more methods look for one string's bytes in another (native compiler only):

```z
if (path.contains("..")) return none;
const dot = path.lastByteIndexOf(".");   // Option<usize>
const parts = header.split(", ");        // Array<String>
```

`contains(needle)` reports whether the needle occurs. `byteIndexOf(needle)` and
`lastByteIndexOf(needle)` give the byte offset where its first or last match
starts, or `none`. An offset always falls between characters, so it can be
passed to `copyBytes`. An empty needle matches at the start, and last at the end.

`split(separator)` gives the text between the separators as independently owned
strings, so `"a,,b".split(",")` is `a`, an empty string and `b`. A string without
the separator gives one part, and so does an empty string. An empty separator
stops the program.

Three methods convert between byte offsets and UTF-16 offsets, which
JavaScript, `NSString` ranges, Windows and most editors count in (native
compiler only). The two agree only for ASCII text:

```z
const text = "héllo";
const there = text.byteToUtf16(3);       // 2
const back = text.utf16ToByte(2);        // some(3), an Option<usize>
const found = text.utf16IndexOf("l");    // some(2), as JavaScript's indexOf
```

`byteToUtf16(byte)` counts the UTF-16 units before a byte offset. It stops the
program when the offset is past the end or inside a character, as `copyBytes`
does. `utf16ToByte(units)` gives the byte offset that many units into the text.
A count usually comes from outside the program, so one that is past the end, or
that falls between the two units of a character such as an emoji, gives `none`.
A count that ends exactly at the end of the text gives its `byteLength`.
`utf16IndexOf(needle)` gives where the first match starts, or `none`.

Both conversions take a second argument, a byte offset to count from:

```z
const column = text.byteToUtf16(cursor, lineStart);        // in this line
const length = text.byteToUtf16(matchEnd, matchStart);     // of this range
```

Each call reads the text it counts and allocates nothing.

Public source locations deliberately use one-based lines and columns plus
zero-based UTF-16 code-unit offsets. UTF-16 is a protocol coordinate—not Z's
text representation or character model—and matches LSP/VS Code plus the
bootstrap compiler. Native frontend code keeps a separate UTF-8 byte cursor for
`copyBytes`; it must not use public source offsets to slice a `String`.

`String == String` and `String != String` compare exact UTF-8 byte sequences.
Equality performs no locale folding, Unicode normalization, or JavaScript-style
coercion. Comparing text from different normalization domains therefore remains
an explicit text-processing operation.

`String.fromBytes(bytes)` validates borrowed `Slice<u8>` input and returns an
independently owned `String`, or throws `Utf8Error` from `std/text`:

```z
import { Utf8Error } from "std/text";

function decode(bytes: Slice<u8>): String throws Utf8Error {
  return try String.fromBytes(bytes);
}

function inspect(): usize {
  const bytes = Array<u8>(111, 107);
  return match (attempt String.fromBytes(bytes)) {
    success(text) => text.byteLength;
    failure(error) => error.byteOffset;
  };
}
```

Dynamic and fixed byte arrays use the existing borrowed-Slice conversion. The
Slice already expresses borrowing: do not add `in` or `move`. The source remains
usable on success and failure; the result does not borrow its lifetime. Empty
input succeeds, embedded NUL bytes are preserved, and no Unicode normalization
occurs. `Utf8Error` is a value struct with a readonly `byteOffset: usize` field.
The offset is the zero-based end of the valid UTF-8 prefix: the start of the
malformed or truncated sequence, not necessarily the
later continuation byte that revealed it. Overlong sequences, surrogate code
points, and values above U+10FFFF are rejected.

The borrowing form scans for validity and copies the bytes, with one allocation
for nonempty successful input. Empty input and invalid input do not allocate
output storage. Additional encodings (UTF-8 remaining the default) and consuming
buffer conversion are future API work; no configuration or zero-copy promise is
part of this signature. `String.from(cstring)` remains the separate trusted
NUL-terminated native conversion.

Repeated text construction uses the explicit `std/text` value type rather than
repeatedly allocating intermediate `String` values:

```z
import { TextBuffer } from "std/text";

let output = TextBuffer();
output.append("answer=");
output.appendBytes(source, start, end);
output.appendAscii(10);
output.appendCodePoint(128640); // U+1F680 ROCKET
const text = output.finish();
```

`TextBuffer` is move-only mutable construction storage. It must be bound with
`let` before appending, cannot be logged as if it were completed text, and
`finish()` consumes it into an immutable owned `String`. `appendBytes` uses a
checked half-open byte range and requires both offsets to be UTF-8 boundaries;
`appendAscii` accepts only the ASCII range. `appendCodePoint` accepts a checked
Unicode scalar value, rejects surrogate and out-of-range values, and encodes it
as UTF-8. `byteLength` and `isEmpty` read what it holds so far. The explicit
import keeps this specialized construction API out of
the language prelude.

## JSON values

JSON is an explicit source-backed standard module rather than a compiler-global
object:

```z
import json from "std/json";

function read(in source: String): String throws json.JsonError {
  const value = try json.parse(source);
  return json.stringify(in value);
}
```

`JsonValue` is an owned recursive enum with `nullValue`, `boolean`, `number`,
`string`, `array`, and `object` variants. Its number payload is the nominal
`JsonNumber`, not `f64`: parsing preserves the validated source spelling, and
stringification therefore forwards arbitrarily large integers, decimals, and
exponents without rounding. Dynamic consumers choose an explicit checked
conversion through `toU64()`, `toI64()`, or `toF64()`; `text()` returns an owned
exact spelling. Validated construction is available through `JsonNumber.parse`,
`fromU64`, `fromI64`, and finite `fromF64`. The stored spelling is private, so
ordinary Z code cannot manufacture an invalid number representation.

Arrays own their elements and objects own `Map<String, JsonValue>` entries, so
ordinary `move`, `in`, matching, and deterministic cleanup rules apply. `parse`
accepts exactly one JSON value, decodes Unicode escapes into UTF-8, limits
nesting, and throws `JsonError` with zero-based byte `offset` plus one-based
`line` and `column`. `stringify` emits compact JSON and borrows the complete
value graph while retaining each number's original spelling.

For application data, Stage 0 and the native compiler derive a codec directly
from an ordinary Z value struct:

```z
struct User {
  id: u64;
  name: String;
  active: boolean = true;
  tags: Array<String>;
}

function readUser(in source: String): User throws json.JsonError {
  return try json.decode<User>(source);
}

function writeUser(in user: User): String throws json.JsonEncodeError {
  return try json.encode(in user); // T is inferred as User
}
```

The derived encoder and decoder support public, non-optional `String`,
`boolean`, signed or unsigned integer, `f64`, nested value structs, and arrays of
strings or those structs, including `readonly Array<T>` and recursive trees
whose recursion passes through an array. `Option<T>` fields can wrap any of
those supported field types. JSON `null` maps to `none`; a non-null value maps
to `some(value)`. Encoding a `none` field writes `null`, rather than omitting
the key. Missing fields are still errors unless the field declares a default:

```z
struct Request {
  directory: Option<String>; // required key; null is allowed
  label: Option<String> = Option<String>.none; // omission uses this default
}
```

Nested `Option<Option<T>>` is rejected because JSON `null` cannot distinguish
`none` from `some(none)`. Arrays of Options remain a later codec tier; arrays of
structs that contain Option fields are supported. The decoder parses integers directly
into their requested Z width, so even `u64.max` does not require a dynamic intermediate value.
Missing fields with defaults evaluate those defaults; other missing fields
throw `JsonError`. Unknown fields are skipped recursively, duplicate known
fields are rejected, names match exactly, and encoding follows declaration
order. Source field names remain the JSON keys even when generated C must use
an internal name for fields such as `signed` or `unsigned`; that spelling change
adds no runtime work. Classes, custom constructors or `deinit`, optional property syntax (`?`),
`f32`, other collections, and field-name policies remain later
derived-codec tiers.
The decoder accepts `f64` fields, including nested structs and `Option<f64>`:
fractions and exponents round to binary floating point, overflow to infinity
throws `JsonError`, and tiny values may underflow to zero. Conversion uses the
C numeric locale without changing the process-wide locale.

`json.encode<T>(in value)` always declares `throws JsonEncodeError`, even for a struct
containing only strings or integers. Use `try` to propagate the error or
`attempt` to handle it locally. Finite `f64` values encode with enough digits
to round-trip (including negative zero); NaN and either infinity fail instead
of trapping or silently becoming `null`. The error contains an owned `path`
and `message`; for example, `items[3].position.x` identifies a non-finite
field inside an array. A failed encoder releases partial output and leaves
the borrowed input unchanged. Unsupported field types remain compile-time
errors. Successful encoding builds no field-path strings or intermediate tree.
`json.stringify(in value)` stays nonthrowing because `JsonValue` already
contains validated numbers.
`json.parse` / `json.stringify` remain the implemented dynamic route for those
shapes. Stage 0 and the native compiler materialize the same direct
streaming codecs without an intermediate dynamic JSON tree.

## Files, processes, and program arguments

System facilities are explicit standard-module imports. File operations and
child launch use ordinary Z typed errors; `try` propagates them and `attempt`
materializes their `Result` for local handling:

```z
import console from "std/console";
import fs from "std/fs";
import process from "std/process";

function stage(in path: String): i32 throws String {
  const cacheLock: fs.Lock = try fs.lock(".z-cache/build.lock");
  const source = try fs.readText(path);
  const bytes = try fs.readBytes(path);
  try fs.createDirectories(".z-cache");
  try fs.writeText(".z-cache/input.zs", source);
  try fs.writeBytes(".z-cache/input.bin", bytes);
  try fs.writeText(".z-cache/output.pending", source);
  try fs.replace(".z-cache/output.pending", ".z-cache/output.zs");
  cacheLock.unlock(); // optional early release; scope exit also releases it
  console.log(`read ${bytes.length} raw bytes`);
  const clangArguments = ["--version"];
  return try process.run("clang", clangArguments);
}
```

`fs.readText(path)` returns an owned UTF-8 `String`; `fs.readBytes(path)`
returns an owned `Array<u8>` without text decoding; `fs.writeText(path,
contents)` borrows both strings for the call; `fs.writeBytes(path, bytes)`
borrows the path and an `Array<u8>` for the call and writes those bytes
exactly, with no text encoding or added newline. Both writes create or
truncate the file and copy the contents once into it; they allocate nothing
beyond the C stdio stream that carries the OS write, except the owned `String`
message of a typed OS failure; `fs.exists(path)` performs a
non-throwing existence probe; and `fs.isDirectory(path)` distinguishes an
existing directory from a file or missing path. `fs.createDirectories(path)`
creates every missing parent, succeeds when the complete directory already
exists, and throws if an existing component is not a directory or the
operating system rejects creation. `fs.realPath(path)` returns an owned
canonical absolute path, resolving relative components and filesystem links,
or throws a typed `String` OS failure. Returned paths and text contents must be
valid UTF-8; `readBytes` deliberately accepts arbitrary file bytes.
Both reads go on until the file ends, whatever size the system reports, so a
pipe or a file under Linux's `/proc` is read whole.
A path is UTF-8 on every system. On Windows the native compiler gives it to
the system as UTF-16, so a name outside the computer's own encoding, such as
`größe` or `日本`, works there too.
`fs.lock(path)` blocks the current OS thread until it owns an exclusive
interprocess lock associated with that file. Its move-only `fs.Lock` result
releases the operating-system lock deterministically on scope exit, including
error propagation and early `return`. Calling `lock.unlock()` releases it
earlier and consumes the owner, so a later use or second unlock is a compile
error. The lock file may remain on disk; process termination still releases the
kernel lock, so this is not a stale lock-file protocol. This primitive protects
cross-process artifacts. The current `std/sync` `Mutex<T>` tier provides
scoped synchronous in-process mutual exclusion; `RwLock<T>`, public guards,
atomics, condition variables, and semaphores remain later tiers. `Once<T>`
serializes publication and retrieval of main-lifecycle or safely shareable ARC identity;
it does not protect mutable fields inside that identity, which still belong
behind `Mutex<T>` or an executor contract.

`fs.replace(source, destination)` publishes a completely written artifact with
one atomic same-filesystem directory-entry replacement. On success the source
path disappears and an existing destination names the source contents. It
throws a typed `String` OS failure rather than silently copying across
filesystems. On Windows, where a virus scanner or another program can hold a
file open for a moment, the native compiler retries a refused replacement for
about a second before it throws. The result has the permissions and tags of the
source, and a power loss right after it can leave the destination incomplete.
To change a file that belongs to a person, use `fs.saveText`.

`fs.saveText(path, text)` and `fs.saveBytes(path, bytes)` save over a file
(native compiler only):

```z
import fs from "std/fs";

function rename(in path: String, in name: String): void throws String {
  try fs.saveText(path, `name = ${name}\n`);
}
```

The file holds its old text or the new one, whole, also after a crash or a
power loss. The text goes to a second file in the same folder, named
`.z-save-` and a number, which then takes the old one's place.

- The file keeps what it has besides its text: permissions, access rules and
  tags (extended attributes, on Windows streams), its owner on macOS and Linux,
  and its creation date on macOS and Windows. The second file gets the access
  rules before the text, so nobody reads the text who couldn't read the file.
  If the permissions or tags can't be kept, the call throws.
- A file that isn't there is created as `fs.writeText` creates it.
- A read-only file, a directory and a device are refused.
- A symbolic link stays, and the file it names is saved. A link to nowhere is
  refused.
- After an error the old file is as it was, and the second one is gone. A
  program that is stopped in the middle can leave the second one behind.
- On Windows a refused swap is retried as `fs.replace` does. If the system
  fails after it removed the old file, the error says that the new one is still
  beside it.

The folder has to allow new files, which `fs.writeText` doesn't need for a file
that is there. Other names of the same file (hard links) keep the old text. On
Linux a label that the system gives, such as SELinux's, is the one for a new
file.

`fs.list`, `fs.delete`, and `fs.deleteTree` list a directory and remove files
(native compiler only):

```z
import console from "std/console";
import fs from "std/fs";

function clean(in directory: String): void throws String {
  const names = try fs.list(directory); // ["a.txt", "drafts", "z.txt"]
  for (const name of names) {
    const path = `${directory}/${name}`;
    if (!fs.isDirectory(path)) console.log(path);
  }
  const existed = try fs.delete(`${directory}/a.txt`); // false if nothing was there
  try fs.deleteTree(directory);
}
```

`fs.list(path)` returns the names in one directory as an owned
`Array<String>`: names rather than paths, hidden files included, `.` and `..`
left out, and sorted by their bytes. It throws if the path is missing or is
not a directory, or if a name is not valid UTF-8.

`fs.delete(path)` removes one file or one empty directory, and throws if a
directory still has contents. `fs.deleteTree(path)` removes a file, or a
directory and everything in it. Both return whether anything was there, so
deleting a path that may be missing needs no check first. Deletion is
permanent; nothing moves to a trash folder. Links are never followed: a
symbolic link is removed itself and what it points to is left alone, whether
the path names the link or `fs.deleteTree` meets it inside the tree.

`fs.deleteTree` refuses an empty path, a path that ends in `.` or `..`, and
the root of a filesystem or drive, before it removes anything. If it fails
partway it throws, and what it had already removed stays removed. An entry
that another process removes meanwhile is not an error. It never enters a
filesystem mounted inside the tree. It descends at most 512 levels and, except
on Windows, keeps one file open for each, so a deeper tree fails. On Windows
it works by path, so don't use it there on a tree that an untrusted process can
change: a directory swapped for a link at the right moment would be followed.

`process.args()` returns an owned `Array<String>` containing
the arguments after the executable name, as UTF-8 on every system and, on
Windows, with `*` and `?` left as they are. `process.run(program, arguments)`
borrows a stored fixed array or `Array<String>` as a non-escaping
`Slice<String>`, launches the executable directly without a shell, inherits the
parent standard streams, and returns its exit code. Failure to launch or wait is
a typed failure; a child program's nonzero exit is a successful `i32` result.
A Windows program receives one command line and splits it itself, so there the
arguments are quoted by the C runtime's rules and arrive as given. A program
with rules of its own, such as `cmd.exe` or a batch file, may read them
differently.
`process.executablePath()` returns the canonical absolute UTF-8 path of the
currently running executable or throws a typed operating-system `String`
failure. It is intended for locating resources and helper tools distributed
beside an application; it does not expose the compiler host's executable.
`process.args()` and `process.executablePath()` currently require an executable
target, because only Z `main` receives and installs the process argument vector.
Static and shared libraries receive a source diagnostic; their host should pass
required arguments through an explicit `@abi(c)` function until an embedding
argument contract is designed.

`process.environment(name)` returns the value of an environment variable as an
`Option<String>`: `none` when it isn't set, and an empty string when it is set to
nothing (native compiler only). It throws a `String` when the value isn't valid
UTF-8. It works in libraries too.

```z
const address = (try process.environment("APP_DEV_URL")) ?? "app://index.html";
```

Z has no way to change a variable: C allows that only while no other thread reads
one.

`std/io` reads standard input and writes standard output as bytes, for
programs that speak a byte protocol over pipes (native compiler only):

```z
import io from "std/io";

function copyInput(): void throws String {
  let chunk = Array<u8>();
  chunk.appendRepeated(0, 4096);
  let received = Array<u8>();
  while (true) {
    const count = try io.stdin.read(inout chunk);
    if (count == 0) break;
    received.append(chunk.slice(0, count));
  }
  try io.stdout.write(received);
  try io.stdout.flush();
}
```

`io.stdin.read(inout buffer)` stores the bytes one operating-system read
returns at the start of `buffer`, at most `buffer.length` of them, and returns
how many it stored. It waits until some input is available, not until the
buffer is full, so a pipe's message arrives as soon as it is written. It returns
0 at the end of input, and for an empty buffer. The buffer's length is the
request size: the read neither grows nor shrinks it. `io.stdout.write(in bytes)`
writes every byte of the Array exactly, with no text encoding or added newline,
and `io.stdout.flush()` hands buffered output to the operating system. Standard
output is the stream `console.log` writes too, so the two keep program order;
console flushes after each call, std/io only when asked. Each operation throws
a typed `String` OS failure, as std/fs does. On Windows the first use of a
stream switches it to binary mode, so bytes pass unchanged. The streams are not
values: `io.stdin` and `io.stdout` appear only as the receivers of these calls.

`z run file.zs -- one two` forwards `one` and `two` to the native program.
The compiler lowers these APIs to a small cross-platform C runtime. The portable
standard-library layers are intended to become ordinary Z modules; OS/ABI calls
remain a thin platform substrate.

## Async and structured concurrency

`async function` returns a task conceptually, while `await` observes its
completion. `task` starts child work immediately. Every child task belongs
to a lexical task scope; an async function body is an implicit root scope and an
`async scope` creates a narrower join boundary.

```z
async function refresh(): void throws NetworkError {
  async scope {
    task refreshUser();
    task refreshPosts();
  }
  publishRefreshedUI();
}
```

Leaving a scope joins its children. A `return` inside a scope evaluates its
value first, so it may await one of the scope's own tasks; the scope then joins
the children that value did not already join. Failure propagation, including a
failed `try` inside a scope, cancels live siblings and a named scope's
operations before the failing task completes. Domain errors remain `T throws E`;
cancellation is a structural task outcome, not an invented member of `E`.

A scope used as an expression produces a value:

```z
const total = async scope {
  const a = task load(1);
  const b = task load(2);
  const first = await a;
  const second = await b;
  select first + second;
};
```

`select` leaves the scope with that value, which the binding receives after
the scope's children have joined. It may sit in a branch; nothing may follow it
in its block, and every path through the scope must end in a `select`, a
`return`, or a failure. Every `select` has the same type, the binding's
annotation when there is one. `return` still exits the function, and `break`
and `continue` cannot leave a value-producing scope.

Inside a larger statement (`return async scope { ... }`, an assignment, an
argument, an operand, an `if` condition) the scope runs ahead of the
statement, as a nested `await` does; several run in source order. In an arm
of `?:` or the right operand of `&&` or `||` it runs only when that branch
does. Its value may also be the source of an object pattern
(`const { a, b } = async scope { ... };`). A scope in a loop condition, a
positional pattern, or a closure's expression body is `Z1000` in the native
compiler: bind it with `const` or `let` first.

`attempt` makes the scope an error boundary:

```z
const outcome = attempt async scope {
  const a = task load(1);
  const b = try await check(2);
  select (await a) + b;
};
match (outcome) {
  success(value) => console.log(`loaded ${value}`);
  failure(error) => console.log("failed");
}
```

Inside an attempted scope a `try` or `throw` fails the scope, not the
function. The scope cancels and joins its children, as a failure leaving a
scope always does, and the expression gives `failure(error)`; a `select` gives
`success(value)`. The result is `Result<T, E>`. `T` is the selected type; a
scope with no `select` has none and succeeds by reaching its end, giving
`Result<void, E>`. `E` is the error type of the binding's annotation, or the
first `try` or `throw` in the scope decides it, and every other one must
agree. Something in the scope must be able to fail. `return` still exits the
function. A `try` in a closure inside the scope belongs to
that body, and an attempted scope inside another catches its own failures.
The enclosing function needs no error type of its own, and a `try` outside
the scope still propagates to it. Only the native compiler implements the
attempted form. In it, `for try await` inside an attempted scope is `Z1000`.

Code performing long synchronous chunks inside an async task can cooperate
with its current executor explicitly:

```z
import { scheduler } from "std/async";

async function index(in records: Array<Record>): void {
  for (const record of records) {
    indexRecord(record);
    await scheduler.yield();
  }
}
```

This requeues the current task and creates a cancellation-observation point. It
does not create a timer, switch executors, or produce a generator value.

A scope can optionally expose its compiler-owned handle:

```z
import { TaskControl, TaskScope } from "std/async";
import { thread } from "std/thread";

async scope updates {
  registerNativeCallback(move (value) => {
    const control: TaskControl = updates.schedule(
      thread.main,
      async move (): void => {
        const worker = thread.spawn(async move () => calculate(value));
        publish(attempt await worker);
      }
    );
    if (!control.accepted) reportClosing();
  });
} // rejects new submissions and joins every accepted operation
```

The unnamed form retains its allocation-free static lowering when all children
are lexically visible. `async scope updates {}` binds `updates: TaskScope` for
dynamic submission by callbacks. `TaskScope.schedule` returns a `TaskControl`;
its `accepted` property is `false` if close has won the submission race. The
explicit form is `new TaskScope()`, followed by
direct `await scope.close()` or `await scope.cancel()` when an earlier boundary
is useful. Its owning async function otherwise closes it on return and cancels
it on throw. In the native compiler, a scope made in a worker in any other way,
such as by a helper function or in a class field, closes when the worker ends:
the worker waits for its accepted operations, or cancels them if the worker
was cancelled or failed, and a later `schedule` is not accepted. In the native
compiler, dropping the last reference to a scope
that was not closed, such as one held in a class field, cancels it: every
accepted operation is cancelled, and the thread that dropped it waits for them
to finish. Dropped by one of its own operations or from another thread, the
scope cancels its operations without waiting; they unwind where they run. In a
program that awaits work on `thread.main`, a scope made on the main thread
outside an async function runs on the main thread's one executor: waiting for
it also runs work other threads post to main, and a drop from inside any
main-thread operation cancels without waiting.
`TaskScope` owns lifetime; `thread.main` selects placement.
`schedule` accepts nonthrowing synchronous `(): void` or explicitly async
`async (): void` operations. An async operation can suspend and start
structured children. It handles fallible work locally with `attempt await`;
there is intentionally no unobserved error channel back to the synchronous
submitter. The scheduled closure receives proof for the executor passed to
`schedule`; in the current tier that executor must be `thread.main`.

An escaping `.zd` callback or Objective-C block declared `thread any`
automatically enters the Z runtime captured at registration for the duration of
callback invocation and native release. This includes block APIs surfaced by a
generated Swift Objective-C header and enables synchronized application-root
lookup and ARC cleanup without a manual attach call. The callback is still
synchronous and off-main: it uses `TaskScope.schedule(thread.main, ...)` for
structured UI work rather than calling main-isolated members directly or
awaiting in place.

### Task, TaskScope, and TaskControl

These types deliberately expose different kinds of authority:

| Surface | Created by | Owns completion/join? | Carries a value or typed error? | Cancellation |
|---|---|---:|---:|---|
| Direct `await operation()` | Async call | Current task waits directly | Yes | Parent cancellation propagates structurally |
| `Task<T, E>` | `task operation()` or `thread.spawn(...)` | Yes, for one child; `await` consumes the join handle | Yes | `await task.cancel()` requests cancellation and joins |
| `TaskScope` | `async scope name {}` or `new TaskScope()` | Yes, for every accepted dynamic operation | No per-operation result | `await scope.cancel()` cancels and joins the entire scope |
| `TaskControl` | `scope.schedule(...)` | No; the scope remains the sole join owner | No | `requestCancel()` requests cancellation of only that operation |

`TaskControl` is a shared, cleanup-bearing identity rather than a second task
handle. It may be stored in an `Option<TaskControl>` or ARC-managed controller
for UI cancellation:

```z
const save = updates.schedule(thread.main, async move (): void => {
  const result = attempt await persist(note);
  publish(result);
});

if (!save.accepted) {
  showClosing();
  return;
}

// A later callback may request cancellation without taking join ownership.
if (save.requestCancel()) showCancelling();
```

`requestCancel()` returns `true` only for the first accepted request while the
operation is still live. It returns `false` when scheduling was rejected, the
request was already made, or the operation has completed.
`isCancellationRequested` reports whether this control issued a request; it is
not a completion flag. Dropping a `TaskControl` does not detach or cancel work.
The owning `TaskScope` still rejects, cancels, and joins safely at its boundary.
In the native compiler, an operation's bookkeeping is freed when the operation
finishes, whether or not its control is still held, so the memory of a
long-lived scope that is never closed follows its live operations.
In the native compiler a `schedule` call may therefore be a statement of its
own, discarding the control (`updates.schedule(thread.main, move () => save());`);
Stage 0 asks for a binding, as for other ownership-bearing values. A control
read where the call returns it (`updates.schedule(...).accepted`) lives to the
end of that statement.

CPU work that must leave the inherited executor uses the explicitly imported
native-thread launcher:

```z
import { thread } from "std/thread";

const calculation = thread.spawn(move () => calculate(input));
doOtherWork();
const answer = await calculation;

const fallible = thread.spawn(move (): i32 throws CalculationError => {
  const value = try calculateOrThrow(input);
  return value;
});
const result = attempt await fallible;

const threadAffine = thread.spawn(async move (): i32 throws CalculationError => {
  const value = try await calculateForMain(input); // a @thread(main) function
  return value;
});
const published = try await threadAffine;
```

This is distinct from keyword `task`: `task operation()` schedules an async
child on the current executor, while `thread.spawn(operation)` starts exactly
one OS thread. A synchronous closure runs once; an explicitly `async` closure
owns a private executor bound to that worker, may suspend, and resumes on the
same worker after an awaited hop to main. Child `task` operations inherit the
worker executor. The transfer classifier copies recursively cleanup-free
values, moves unique owners, and retains deeply readonly ARC class identity
atomically. A main-isolated Z class, or natively a `@thread(main)` function
value, may instead cross opaquely: the worker can use it only in an awaited
hop, or natively through its `@thread(any)` members,
and its transferred retain is released on main. A capturing closure
must spell `move`. Copy and shareable ARC captures, `@thread(any)` function
values included, remain valid in the parent; moved unique owners do not.
`Array`, owned `String`, mutable `TextBuffer`, and supported aggregates
containing them use the consuming path and may return ownership through
`await`. Other mutable classes,
borrows, views, raw native references, `Arena`, unannotated custom `deinit`, and
cross-thread `Weak<T>` remain rejected. Results follow the same rules.

A `@thread(main)` callee runs on the main thread. From an async caller on
another thread, `await` hops to it and waits, and `task` creates a hot
structured child there:

```z
@thread(main)
function refreshUI(in model: Model): Status { /* ... */ }

@thread(main)
async function loadUI(model: Model): void { /* ... */ }

const updated = await refreshUI(in model);
const child = task loadUI(model);
```

The callee's attribute decides where it runs, and `await` marks the hop. The
hop evaluates its arguments on the calling thread first, and only the call runs
on main. Work that needs several statements on main is a named `@thread(main)`
function; its parameters state what it takes from the caller. `in` is read-only
access until the call completes, `inout` is an exclusive mutable loan until
then, and a value parameter receives a copy or a moved owner. A borrowed
argument to `task` requires an enclosing `async scope`; `await` already joins
it. Value-storage `inout` requires `let`; a `const` ARC class reference may use
`inout` to invoke mutable instance behavior because binding immutability and
object mutation are separate. Async callees run as their own frame, so the
result is `T`/`Result<T, E>` when awaited or `Task<T, E>` when forked—never a
nested task. An async `@thread(main)` callee keeps main-executor proof across
its own suspensions; after it completes, a native-worker caller resumes on its
original private executor. Code already proven to run on main accesses
isolated state directly. A native worker can create a main child with `task`
without blocking main. While a loop the program handed the main thread to owns
it, main still runs that work: AppKit and Win32 message loops do so on their
own, and a Linux loop watches `thread.mainWakeDescriptor()` and calls
`thread.drainMain()` ([Executor placement](executor-placement.md) has the
details). Other ownership shapes and platform UI-loop adapters remain bounded
work. The returned task remains scope-bound and is joined explicitly by `await`
or implicitly at scope exit.

The current fixed-point slice can execute ordered main segments around more
than one timer suspension:

```z
@thread(main)
async function publish(value: i32): i32 {
  let progress = beginLoading(value); // main segment 1
  await delay(10);                    // cancellable worker wait
  progress = refreshWindow(progress); // main segment 2
  const result = finishWindow(progress);
  await delay(10);                    // cancellable worker wait
  return result;                      // final main segment
}
```

One top-level braced conditional may instead own the suspensions:

```z
@thread(main)
async function publish(value: i32, refresh: boolean): i32 {
  let progress = value;
  if (refresh) {
    progress = beginRefresh(progress);
    await delay(10);
    progress = finishRefresh(progress);
  } else {
    await delay(1);
    progress = keepCurrent(progress);
  }
  return progress;
}
```

One top-level statement match may do the same. This first example uses
cleanup-free payloads:

```z
enum Direction {
  increase i32,
  decrease i32,
  unchanged,
}

@thread(main)
async function publish(value: i32, direction: Direction): i32 {
  let progress = value;
  match (direction) {
    increase(amount) => {
      progress = beginRefresh(progress, amount);
      await delay(10);
      progress = finishRefresh(progress);
    }
    decrease(amount) => {
      await delay(10);
      progress = removeRefresh(progress, amount);
    }
    unchanged => {
      await delay(1);
    }
  }
  return progress;
}
```

An owned payload uses the same source shape. The match consumes its enum
subject, and returning `message` transfers the payload out:

```z
enum Delivery {
  publish String,
  idle,
}

function ownedText(in value: String): String {
  return value.copyBytes(0, value.byteLength);
}

@thread(main)
async function forward(delivery: Delivery): String {
  match (delivery) {
    publish(message) => {
      await delay(10);
      return message;
    }
    idle => {
      return ownedText("");
    }
  }
}
```

The subject may also be computed. It still runs exactly once; its owned result
is adopted directly by the invocation frame:

```z
match (Delivery.publish(ownedText("ready"))) {
  publish(message) => {
    await delay(10);
    return message;
  }
  idle => return ownedText("");
}
```

An `await` may appear inside `if`, `match`, `while`, and `for...of`, also when
they are nested, and as `try await` within a loop. This holds for a function
isolated to the main thread too. When a worker calls one, its synchronous code
runs on main, and its waits don't block main. A value that needs cleanup lives in the function's one heap-allocated
frame across a wait. It is destroyed exactly once, on the thread that owns the
frame, also when the call is cancelled.

The native compiler doesn't yet lower a value-producing loop inside an async
function. It reports `Z0700`; assign to a variable declared before the loop
instead.

Executor-isolated declarations carry the `@thread(main)` attribute on the line
above them. Its argument names a built-in thread, so it needs no `std/thread`
import:

```z
@thread(main)
class NotesController { /* ... */ }

@thread(main)
struct WindowState { /* ... */ }

@thread(main)
function updateWindow(): void { /* ... */ }
```

Stored fields and methods take the same attribute:

```z
class Application {
  readonly name: String;
  readonly state: Mutex<ApplicationState>;

  @thread(main)
  window: AppKit.NSWindow;

  function revision(): i32 { /* any-thread synchronized read */ }

  @thread(main)
  function show(): void { /* may access window */ }
}
```

The isolated field makes construction and destruction main-bound without
automatically isolating every member. An unannotated field is accessible
off-main only when it is readonly and transitively thread-safe; mutable or
non-shareable fields are conservatively main-only. Unrestricted methods are
checked without main proof and bare `this` cannot escape from them. A whole
`@thread(main) class Application` remains wholly isolated.

`@thread(any)` marks a function callable from any thread, and a function type
takes the attribute in front:

```z
@thread(any)
function double(value: i32): i32 { /* callable from any thread */ }

type Refresh = @thread(main) () => void;
```

`@thread(any) deinit` is the any-thread cleanup contract, and `@thread(main)
test` runs a test with main proof. A constructor, enum, import, module
constant, or type alias cannot carry the attribute.

`@thread(main);` on its own line at the top of a file, before its imports,
makes main the default thread of every function, test, class, and struct in the
file. A declaration's own attribute overrides it: `@thread(any)` opts a function
into the any-thread contract and leaves a class or struct unpinned. Function
types, C-layout structs, and `@abi(c)` functions do not take the file default.
Trait affinity (`@thread(main) trait`, or the default on a trait) is native-only.

An attribute sits directly on its declaration: the declaration starts on the
attribute's line or the line below it, and a blank line or comment between them
is an error. Doc comments go above the attributes, and stacked attributes chain
the same way. In a class, a blank line goes above each attributed member, so
the attribute opens that member's paragraph. A file attribute such as
`@thread(main);` ends with `;` and is the only one that stands alone.

`@thread(any)` on a member of a `@thread(main)` class opts that member out of
main (native-only). Other threads read an opted-out field directly, so it must
be `readonly` and of a type threads share. An opted-out method is callable from
any thread without a hop, and it uses `this` only to reach the type's
`@thread(any)` members; it never passes, returns, or keeps `this`. In a class
that extends an Objective-C class, native code may call it on any thread.
`@thread(any)` on a member of a type that is not `@thread(main)` is an error.

```z
@thread(main)
class Window {
  title: String;

  @thread(any)
  readonly id: i32;

  @thread(any)
  function doubledId(): i32 {
    return this.id * 2;
  }
}
```

A closure literal takes the attribute in front, as its function type does
(native-only): `@thread(main) (value: i32): i32 => show(value)`. The closure's
body is checked on that thread. With no expected type, the closure's type
carries the attribute; with one, the two must name the same thread.

An isolated aggregate establishes main proof inside all of its methods and
lifecycle bodies. A struct or class that stores an isolated aggregate inherits
that affinity transitively; hover shows the originating type and field path.
Calls, construction, member access, and cleanup must remain on main.

An async function on another thread calls a main-isolated function with
`await`. The callee's attribute decides where it runs, and `await` marks the
suspension, so it is written even when the callee is synchronous:

```z
@thread(main)
function show(window: Window, model: Model): void { /* ... */ }

async function save(window: Window, model: Model): void {
  await show(window, model); // runs show on thread.main, then resumes here
}
```

The arguments are evaluated where the call is written, on the calling thread,
in order, before the hop; only the call itself runs on thread.main. An argument
that needs thread.main hops on its own:

```z
async function retitle(window: Window): void {
  await show(await window.currentTitle()); // two hops: read the title, then show it
  await show(window.currentTitle());       // error Z0711: currentTitle needs thread.main
}
```

Each argument crosses to thread.main as its parameter takes it: a value moves
or is copied there, a main-isolated value goes back opaquely, and an `in` or
`inout` argument lends the caller's storage, which waits for the hop. An
argument whose type cannot cross threads is rejected (Z0704 in the native
compiler). So is a call through such a value, `this` included: the caller's
other tasks could use the object while main does. Mark its class
`@thread(main)`, or make it a `readonly class` that threads can share.
`task f()` hops the same way. On thread.main the call is direct,
and `await` on a synchronous `@thread(main)` call there is an error (Z0701),
since nothing can suspend. Synchronous code on another thread
cannot wait for main: make the caller `async`, or queue the work with
`tasks.schedule(thread.main, ...)`. A main-isolated C function or
Objective-C method hops the same way, whether Clang or a `.zd` file marks it,
and so does a function value whose type is `@thread(main)` when a local,
parameter, or capture names it (native-only). The hop cannot hand a
main-isolated value back to another thread (Z0712).

A field of a main-isolated value hops the same way when it is read with
`await` (native-only). The read runs on thread.main and only the value comes
back; an ownership-bearing field is copied there with `copy`, as any read of
one is. The hop covers the read alone, so the rest of the expression runs on
the calling thread. A field path in front of a hopped call or read is read on
thread.main in the same trip, since reaching a field does no work; a call in
that path needs its own `await`:

```z
async function report(app: Application): usize {
  const count = await app.window.count;          // one hop reads the path and the field
  const size = (await copy app.window.title).byteLength; // byteLength runs here
  await app.window.measure();                    // app.window is read on thread.main
  await app.currentWindow().measure();           // error Z0711: currentWindow needs thread.main
  return size;
}
```

Without `await`, such a read from another thread is Z0711, and a field whose
value is itself main-isolated cannot come back (Z0712). Writes do not hop: a
worker changes main-isolated state by calling a method with `await`. On
thread.main the read is direct, and `await` on it is Z0701. A worker that
carries a main-isolated object opaquely may also read its `@thread(any)
readonly` fields and call its `@thread(any)` methods directly, without
`await`, since they reach no main-only state.

Native declarations use the same contract. Explicit Clang
`swift_attr("@UIActor")` and `swift_attr("@MainActor")` facts automatically map
to `@thread(main)`. Swift-generated Objective-C headers omit the source
`@MainActor` attribute, so a Swift target declared in `z.json` also emits a
compiler-consumed symbol graph; its actor-isolated Objective-C types and methods
enter the same FIIR fact automatically. A reviewed `.zd` fallback handles
external, legacy, or incompletely annotated surfaces:

```z
declare module "LegacyUI.h" {
  @thread(main)
  export type LegacyWindow;
  @thread(main)
  export function LegacyWindow.refresh(): _;
}
```

Native affinity appears in class, binding, property, method, and function hover.
A Z aggregate that stores an isolated native identity inherits the same
affinity. The ABI call remains direct; the contract adds compile-time placement
and transfer checks rather than a runtime wrapper.

Throwing worker closures return `Task<T, E>`; `try await` propagates `E` and
`attempt await` produces `Result<T, E>`. Error slots have the same explicit
liveness as result slots, so transferable String/Array ownership, containing
aggregates, readonly ARC identity, and contracted native owners are moved or
shared according to the ordinary thread classifier and destroyed exactly once.
Synchronous worker bodies may use `const value = try operation();`, direct
`return try operation();`, or `attempt operation()` followed by `match`.

## Native interop

Native declarations come from toolchain-owned headers and module interfaces.
Z's foreign semantic model adds facts absent from those declarations: ownership,
nullability, lifetime, callback retention, threading, and async behavior.
Those facts normalize through the
[`Foreign Interface IR`](foreign-interface-ir.md) before semantic checking.

### Unsafe native calls

`unsafe { ... }` keeps Z syntax and types while accepting a local,
unverified native proof:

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

An explicit `cstring` context may reinterpret a native character-pointer
result. Other unsupported pointers become opaque scope-local identities. They
may be compared with `null` and passed only to native parameters with the exact
same pointer spelling. They cannot be dereferenced, indexed, inspected,
returned, stored outside the block, captured by a closure, passed through an
ordinary Z function to conceal their unsafe origin, or used directly in async
functions. Exact matching native calls remain available. The first tier does
not add raw-pointer syntax or infer ownership, mutation, initialization,
cleanup, or threading facts.

Imported C unions are a separate narrow case. A checked `.zd` `out Union*`
contract may initialize ABI-preserving union storage without `unsafe`. A
`discriminant tag { ... }` type contract may additionally map producer-proven
constants to payloadless variants or cleanup-free struct members. Such values
are inspected with `match (in value)`: payload bindings are non-escaping
`view NativeStruct` values, the fallback binds the raw tag, and lowering is one
native switch with no wrapper allocation. Pointer-bearing payload records are
view-only. Their safe scalar/enum fields remain readable while raw pointer
fields are hidden. A `.zd` type-field projection may expose a compatible
`const char *` field as `view cstring` or `view cstring | null`, with provenance
from a declared native `lifetime`. Without a reusable discriminant contract,
Clang's layout still does not prove which union member is active; after
validating the API's tag, `unsafe` may read a supported scalar or enum member.
Imported-union construction and by-value pointer-bearing record use remain
unavailable in this tier.

An unsafe expression gives its value with `select value;`, under the rules of
any value-producing block: a guard may `select` early, and every path ends in
a `select` or leaves. `return` continues to exit the enclosing function.
Representable scalars and independently owned Z copies may be selected.
Opaque native identities and locally asserted borrowed `cstring` values may
not. Copy borrowed text with `String.from(value)` before selecting it.

Prefer an adjacent `.zd` contract whenever the fact is reusable or should make
the call safe. Use raw native source when the operation cannot be represented
through Z types at all. Pointer-bearing native records passed by value are one
such current boundary: checked and unsafe Z both reject them. The field
projection vocabulary exposes only non-escaping views into existing native
storage; it does not change the record's ABI representation or make the record
constructible.

### Native handle addresses

Some native APIs give back a pointer passed to them earlier, typed as an
integer. A Carbon hotkey event names its `EventHotKeyRef` only by address, in
the system-defined `NSEvent`'s `data1`; Win32 messages carry handles in
`WPARAM` and `LPARAM`. `usize.addressOf(in handle)` reads a native handle's
address, so code can tell which of its handles the integer names:

```zs
function isHotKey(in hotKey: Carbon.EventHotKeyRef, data1: i64): boolean {
  return data1.toBits() == u64(usize.addressOf(in hotKey));
}
```

The operand is a stored, non-null value of an imported native pointer type:

- a C opaque or pointer typedef handle from header import or a `.zd`
  contract, including an owned `.zd` resource with `deinit` and a
  reference-counted `share` handle;
- an Objective-C object reference, including an instance of a Z class that
  extends an Objective-C class, and a C type that is one, such as `CGColorRef`.

The handle is borrowed for the read. It is not retained, released, consumed,
or moved, and stays usable afterward. As for any `in` parameter, the `in` may
be left off; `inout` and `out` are rejected. The operand is a binding or a
field path that holds the handle, including a class field such as
`in this.hotKey`, so bind a call's result before reading its address. These
are rejected, each at the operand:

- `T | null` and `Option<T>`: narrow the handle first, for example with a
  `!= null` check;
- Z values (structs, classes, enums, `Array`, `String`, closures, and
  numbers): Z does not expose the address of its own storage;
- imported values that are not pointers, such as C records, enums, and
  scalars.

The result is a `usize`. It lowers to `(uintptr_t)handle`, with no call or
allocation, in synchronous code, async frames, and `@thread(main)` code. There
is no conversion from an integer back to a handle.

The number is only a number. It does not keep the handle alive, and once the
handle is released the system may give the same address to another object, so
compare it only while the handle is alive. `usize.addressOf` is native-only:
Stage 0 rejects the call.

### Raw native source

Use raw source only when header import plus `.zd` cannot represent the native
operation. `@raw(c)` before a top-level function makes its body native source,
and its ordinary Z signature is the boundary:

```z
@raw(c)
function add(left: i32, right: i32): i32 {
  return left + right;
}

@raw(c)
function accumulate(in input: i32, inout state: i32, out output: i32): i32 {
  *state += *input;
  *output = *state;
  return *output;
}
```

A value parameter arrives as a native value. `in` permits reads, `inout`
permits reads and replacement, and `out` must initialize a mutable binding
without relying on its prior value; the body reaches each of these through a
pointer. Native `return` returns from the raw function only. Native code that
needs Z values from a caller gets them as parameters.

The supported language tags are `c`, `cpp`, and `objc`, as in `@raw(objc)`. A
raw function may also be `@thread(main)`. The first tier rejects `async`,
`throws`, generics, raw methods, `move` operands, and Z-owned representations.
Boundary types are currently ABI-stable scalars, `cstring`, and imported native
types. An `in` Objective-C reference passes the object pointer itself, including
when the caller borrows a stored reference with `in resource.file` or
`in this.file` in `deinit`. It does not pass a pointer to the ARC storage slot.
Scalar/value borrows and writable capabilities still use the appropriate
storage address. This does not permit projecting through arbitrary Objective-C
properties or relax the restrictions on hidden Z class alias identity.
Owned structs containing these references can be returned through `Option`
and throwing results. For nested ARC-bearing value payloads, both compilers
use separate payload slots instead of a C union, which Clang ARC cannot safely
copy or destroy. This is inline storage, not an additional heap allocation;
multiple alternatives can require more space than a union.

Embedded source cannot reference compiler-owned private symbols. Legitimate
native symbols such as zlib's `Z_OK` remain usable; sharing a vendor prefix does
not by itself make a name compiler-owned. Native compile errors point to the
original `.zs` body.

A project may explicitly configure `target.platform` and
`target.minimumVersion` together in `z.json`. The target is compile-time project
configuration, not a nullable runtime global. Native declarations introduced
after that minimum version or obsoleted by it are unavailable; applicable
deprecations produce warnings. The same minimum version reaches header import,
generated native compilation, and local Swift compilation. If no target is
configured, Z does not invent one for version comparisons. Stage 0 accepts only
the host platform, and cross-compilation remains future work.

A program can still use something newer than its minimum version where the
system has it. `if available` asks while the program runs:

```zs
if available (AppKit.NSGlassEffectView) {
  window.contentView = AppKit.NSGlassEffectView.alloc().init();
} else {
  window.contentView = plain;
}
```

The parentheses hold one name that an Apple header declares: a class, a method
or property of a class (`AppKit.NSView.prefersCompactControlSizeMetrics`), or a
C function. Z takes the version that brought it from the header. Inside the
block, everything up to that version may be used, so one check covers a whole
feature; anything newer is still an error, and a second check inside the block
allows it. The closures and async code written in the block may use the same.

- A name whose header gives no version is an error: there is nothing to ask.
- Where the minimum version is already as new, the answer is always yes. That
  is not an error, because a library can't know the minimum version of the
  program that uses it.
- `available` is a word only between `if` and `(`. It stays an ordinary name
  everywhere else.
- The condition stands alone: it doesn't combine with `&&`, `||` or `!`, and
  `if available` doesn't produce a value.

`if available` is native-only.

Native library selection is explicit project configuration:

```json
{
  "target": {
    "name": "native-example",
    "entry": "main.zs",
    "includeDirectories": ["vendor/include"],
    "link": {
      "directories": ["vendor/lib"],
      "libraries": ["sqlite3"],
      "frameworks": ["AppKit"]
    }
  }
}
```

Each validated, deduplicated library name is translated to the host toolchain's
native library argument. `target.includeDirectories` supplies compiler and
language-server header search paths; `target.link.directories` supplies native
library search paths. Relative entries resolve from the directory containing
`z.json`, absolute entries remain absolute, and configured paths must be
existing directories. Raw linker flags are intentionally not part of this
contract. A header import supplies declarations while `target.link.libraries`
supplies link-time implementations.

Apple targets may additionally list framework names in
`target.link.frameworks`; each becomes one checked `-framework <name>` pair.
This native-link contract is independent of `target.swift.frameworks`.

A reusable systems package owns the native requirements needed by its exported
source surface:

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

`library.native` uses the same checked vocabulary as a target, but travels with
the library whenever it is consumed. Paths resolve relative to the package's
own `z.json`; transitive include directories, library search directories,
library names, and frameworks are merged and deduplicated with the consuming
target.

Requirements that differ by platform go under `platforms`, in `target` and in
`library.native`, keyed by `macos`, `linux`, and `windows`; each entry takes
`includeDirectories`, `link`, and `pkgConfig`. The entry for the platform being built, which
is `target.platform` or else the compiler's own, joins the common requirements
and composes through dependencies like them. Other entries are not applied, so
their directories need not exist. An unknown platform key, a repeated one, or
an unknown field is a manifest error. Frameworks are Apple's: one listed for
`linux` or `windows`, or a common one in a build for either, is a manifest
error naming the framework. Source that differs by platform uses
`if comptime` over `std/target` facts instead.

`pkgConfig`, in `target`, `library.native`, or a `platforms` entry, lists
pkg-config package names; a name follows the library-name rule. For a build
on the compiler's own platform, the driver runs `pkg-config --cflags` and
`--libs` (or `$PKG_CONFIG`) per package and maps each flag: `-I` and `-isystem`
to include directories, `-D` to preprocessor definitions, `-L` and `-l` to
library directories and libraries, `-framework` and `-Wl,-framework,` to
frameworks on macOS, `-pthread` to the threading flag, and `-Wl,-rpath,` to a
runtime search path (not used on Windows). Tuning and warning flags in
`--cflags` (`-m…`, `-f…`, and `-W…` other than `-Wl,`) are skipped. Any other
flag, an unknown package, or a missing `pkg-config` is a manifest error naming
the package. A library's results compose through dependencies like its other
requirements, and all of them join the build cache key and header import.

Every manifest target also supplies a portable `target.name` and a `.zs`
`target.entry`. Omitting `target.kind` selects an executable; `static-library`
and `shared-library` entries are export-only graphs using checked `@abi(c)`
boundaries. Project-directory `check`, `run`, and `build` select that entry,
while an explicit `.zs` argument is an entry override that retains the
surrounding target configuration.

C imports may be direct and zero-wrapper. Imported non-null Objective-C classes
are nominal types such as `AppKit.NSWindow`; references use ARC and can be stored
in Z aggregates or named in signatures. Objective-C references stored by a Z
class are strong by default: construction retains each field and deterministic
class cleanup releases it. Native APIs with an independent close-time release
policy, such as `NSWindow.releasedWhenClosed`, must disable that policy when Z
is intended to remain the sole owner. Inferred nullable Objective-C
references display as `T | null`, require a null check before member access,
and narrow in the non-null control-flow path without a runtime wrapper. This
spelling is accepted for imported Objective-C reference fields, parameters,
returns, and locals. General Z values use `Option<T>` while representation and
matching are unified. `Option.fromNullable(reference)` explicitly converts the
native nullable form into `Option<T>` for `some`/`none` matching. Objective-C
references and `.zd`-declared C handles use `nil` or `NULL` as the `none` niche
and remain one pointer with no wrapper allocation; general options use the
ordinary tagged enum layout.

Imported readonly Objective-C class properties keep their familiar member
spelling and are direct message sends:

```zs
const app = AppKit.NSApplication.sharedApplication;
```

The fixed-point compiler emits `[NSApplication sharedApplication]`; there is no
Z wrapper call or allocation. Writable class-property assignment remains a
staged surface, while writable instance properties already use ordinary Z
assignment.

An imported Objective-C property or method returning dynamic `id` remains an
Objective-C reference rather than becoming an untyped Z value. Test its runtime
class with `instanceof`; the compiler lowers the check directly to
`isKindOfClass:` and narrows the true branch to the selected imported class.
This adds no wrapper allocation and keeps ordinary member access statically
checked after the guard.

In the native compiler, a C type that Apple's headers mark as an object is an
Objective-C object too, and ARC keeps it. This covers Core Foundation, Core
Graphics, Core Text, Security, and every other framework that uses the marks:

```zs
import AppKit from "AppKit/AppKit.h";
import CG from "CoreGraphics/CoreGraphics.h";

class Swatch {
  // Kept like any object: no release, and no declaration file.
  color: CG.CGColorRef;
}

function swatch(in color: AppKit.NSColor): Swatch {
  return new Swatch({ color: color.CGColor });
}
```

- A type that is bridged to a class is another name for that class:
  `CFStringRef` is `NSString`, and `CFMutableDictionaryRef` is
  `NSMutableDictionary`. `CFTypeRef` is `objc.Object`.
- A type without a class of its own, such as `CGColorRef`, keeps its name. It
  goes wherever an `objc.Object` does, and has no members. `CGMutablePathRef`
  extends `CGPathRef`.
- `value instanceof CG.CGColorRef` asks Core Foundation which type the object
  has, so a wrong guess is never taken for a color. It needs the function that
  gives the type's ID, `CGColorGetTypeID`; for a type whose header has none,
  such as `CGMutablePathRef`, it is an error.
- A function's result is retained or taken over as the header says, or as Core
  Foundation's naming rule does where the header follows it: a function with
  `Create` or `Copy` in its name gives its caller the object. Where the header
  says neither, the call is an error until a
  [declaration](z-declarations.md#apples-c-objects) says who releases it.
- An object that a function hands back through a pointer is an output, and is
  null when C leaves it unwritten:

  ```zs
  let code;
  const status = Security.SecStaticCodeCreateWithPath(url, 0, out code);
  if (code != null) inspect(code);
  ```

  The header says who releases it, or a declaration does. A name doesn't count
  here.
- A function that ends in a `CFErrorRef *`, and returns false or null when it
  fails, throws the `NSError` instead, as a method with an `NSError **` does:

  ```zs
  try CoreText.CTFontManagerRegisterFontsForURL(url, scope);
  const reachable = attempt CF.CFURLResourceIsReachable(url);
  ```

  Any other result can't show a failure, so there the error is an output. A
  declaration that names the parameter, `out error: _ | null`, makes it one too.
- A result is `T | null` unless the header marks it nonnull. A constant, such as
  `kSecAttrAccount`, is never null.
- `CFRetain`, `CFRelease`, `CGColorRelease`, and the other functions that only
  count references can't be called, because Z already does that.
- A Z class can't yet override or implement a method that takes or returns one
  of these C types, and a block can't take one.

An owner-tied `.zd` child pointer instead lifts to
`Option<view native.Child>`. `Option` still means present or absent; `view`
independently records that the present child is borrowed from its named native
owner. The owner must remain live and cannot move while that optional view is
in use. In contrast, `Option<native.Child>` contains an owned or ordinary value
according to the capabilities of `native.Child` itself.

An imported Objective-C block parameter accepts a contextual Z closure. Escaping
blocks require `move`; the generated ARC adapter keeps the owned closure
environment alive for exactly as long as the native block. When `.zd` marks the
block `thread any`, the adapter also retains and enters the active Z runtime
around invocation and final release; this grants synchronized runtime access,
not main-executor proof. APIs such as
`NSNotificationCenter` return their ordinary native observer token; Z code
keeps that token and explicitly unregisters it according to the API contract.
Weak capture can keep the persistent block from strongly cycling back to its Z
application state. A computed Z `String` converts
contextually to `NSString` for Objective-C arguments and properties using its
explicit byte length. The non-null Z value may satisfy either a non-null or
nullable `NSString` parameter; this does not introduce null into `String`.
Objective-C class and protocol identity follows the imported runtime name, so
the same `NSString` surfaced through independent headers remains one nominal
type. A non-null `NSString` converts to a fresh owned Z copy when the
destination is explicitly `String`; nullable values must be narrowed first.
Null proofs flow through short-circuit `&&`, `||`, and `!` conditions. Console
formatting can inspect a non-null `NSString` directly without creating that
owned copy.

An Objective-C protocol callback may also receive a block. It is written as an
ordinary function type with `in`:

```zs
function decide(
  in webView: WebKit.WKWebView,
  in action: WebKit.WKNavigationAction,
  in decisionHandler: (policy: WebKit.WKNavigationActionPolicy) => void
): void as "webView:decidePolicyForNavigationAction:decisionHandler:" {
  decisionHandler(WebKit.WKNavigationActionPolicyAllow);
}
```

The adapter preserves the native block under ARC. Synchronous invocation uses
the borrowed callable directly; an ordinary managed function-value copy may
retain it beyond the callback.

Imported Foundation `NSData` exposes an explicit Z safety bridge for byte
storage:

```zs
const bytes = Array<u8>(1, 2, 3, 4);
const data = Foundation.NSData.copy(bytes);
```

`copy(bytes: Slice<u8>): Foundation.NSData` accepts a stored `Array<u8>`, fixed
byte array, or existing Slice. It allocates one ARC-managed `NSData` and copies
the exact byte range once. It does not retain or consume the source. Hover and
completion expose that cost. No no-copy ownership transfer is inferred.

Files that belong in the executable itself use the `std/embed` compile-time
API instead:

```zs
import embed from "std/embed";
import Foundation from "Foundation/Foundation.h";

export const INDEX_HTML: embed.StaticBytes =
  embed.bytes("./assets/index.html");

const data = Foundation.NSData.borrow(INDEX_HTML);
```

`embed.bytes` requires a string literal and resolves it relative to the module
containing the call, which may be any expression, including one inside a
function body. A missing path or a directory is a compile error, and `z build`
builds a package again when an embedded file has changed.
The bytes go directly into the native binary, and the compiler records the
canonical source path in `NativeArtifact.embeddedFiles` for build tooling.
`z build`, `z run`, and `z test` have the assembler copy each file into a section
of its own, so a large file costs little time and memory. `z emit` writes the
bytes into the C instead, which then compiles on a machine without the files.

`embed.StaticBytes` is nominal immutable process-lifetime storage. It is
cleanup-free, copyable, thread-shareable, and cannot be constructed from a
runtime `Array` or `Slice`. It supports `.length`, checked indexing, and an
implicit immutable `Slice<u8>` borrow for synchronous calls.

`NSData.borrow(asset)` is a zero-byte-copy bridge that uses the asset's static
lifetime and asks Foundation not to free the storage. It accepts only
`embed.StaticBytes`. Runtime storage must use `NSData.copy(bytes)`, preserving
the distinction between a statically proven lifetime and an ordinary scoped
borrow. A future consuming runtime transfer remains a separate operation.

An owned opaque C handle with a complete `.zd` release contract is nameable
through its import namespace:

```zs
import sqlite from "sqlite3.h";

class Database {
  private handle: sqlite.sqlite3;
}
```

`sqlite.sqlite3` is the non-null owned handle and
`sqlite.sqlite3 | null` is its nullable form. The namespace name is a safe Z
spelling for the header's native identity, not a wrapper or a copy of the
pointer ABI. Fields and ordinary value parameters own it, `in` borrows it, and
`move` consumes or transfers it. If stored in an ARC class, the contracted
native deinitializer runs exactly once when the final class reference is
released.

Runtime conventions that cannot be represented as an ordinary imported call
use explicit standard-library adapters. `import objc from "std/objc";` is not
needed for normal classes, methods, properties, constants, nullability, or
blocks.

`objc.Object` is the source type for Objective-C's erased `id` reference.
It is non-null; `objc.Object | null` admits `nil`. This is not `NSObject *`, a Z
`any`, or a raw pointer: alternate-root objects such as `NSProxy` qualify, but
ordinary Z structs/classes/primitives do not. There is no `new objc.Object()`.
Null guards remove nullability; `instanceof ImportedClass` proves the concrete
class before member access. Owned references use native ARC without an erasure
wrapper or deep copy, and `in` borrows. Erasure does not grant thread transfer
or executor permissions. Import aliases and exported type aliases preserve
this identity. An inherited `id` override parameter can be written
`in sender: objc.Object | null`. Checked synchronous full-expression `super`
delegation snapshots native object arguments with native ARC before releasing
the current receiver entry guard, and restores it before those snapshots are
destroyed. It does not permit escaping storage loans, nested-expression
handoffs, or native-subclass async composition.

`objc.pool(() => { ... })` runs one synchronous inline closure inside a lexical
Objective-C autorelease pool. It returns independently owned or cleanup-free
values and preserves typed failures, draining before either leaves. Borrowed
views and Slices cannot escape, and the closure cannot be async. Lowering emits
`@autoreleasepool` directly without allocating a pool object.

`objc.optionalCall(super.method(...))` conditionally invokes a synchronous native
superclass implementation. It returns `Option<T>` for value results and `void`
for void methods. The runtime lookup starts at the lexical superclass, not at
the receiver's override. Missing implementations skip all argument evaluation.
Nullable results preserve `some(null)` separately from an absent method.
The compiler checks the imported signature, availability, executor, and ownership
as for ordinary superclass calls. Only a direct `super` call is accepted;
initialization cannot be conditional. This intrinsic adds no closure and does
not bypass the native entry guard or claim support for custom message forwarding.

`objc.connect(control, move () => { ... })` owns the
native target/action control and Z closure, installs the target plus selector,
and returns an `objc.Connection`. The connection must remain bound while the
callback is desired; its precise scope lifetime and teardown prevent a weak
target from silently disappearing after a helper returns.

The lifetime may be owned by a longer-lived aggregate rather than a local:

```zs
import objc from "std/objc";

class Application {
  @thread(main)
  actionConnection: objc.Connection;
}
```

Qualified standard-module types keep this canonical source spelling across Z
module boundaries. The field is ordinary ARC identity; releasing the
application tears down the connection, clears the native target/action pair,
and releases the Z closure environment.

A menu item connection can also own its validation:

```zs
const connection = objc.connect(item, move (): void => { document.save(); },
  validate: move (in menuItem) => document.dirty);
```

The generated target then answers `validateMenuItem:` (`NSMenuItemValidation`)
by calling the `validate:` closure, which borrows the item being validated and
returns whether it is enabled. AppKit asks right before showing the menu and
before matching a key equivalent. The control must be an `NSMenuItem`; the
closure is owned, synchronous, and non-throwing, and it is released with the
connection. `validate:` is native-only.

`objc.action("copy:")` names a standard responder-chain action for a menu item
or control with a nil target:

```zs
const copy = AppKit.NSMenuItem.alloc().initWithTitle("Copy",
  action: objc.action("copy:"), keyEquivalent: "c");
```

The argument is a string literal spelling a one-argument selector (`name:`).
An Objective-C class or protocol in the program, or a native subclass method's
`as` selector, must declare it with the action shape `- (void)name:(id)sender`.
A misspelling is a compile-time error that suggests the closest declared action
within two edits. `undo:` and `redo:`, which AppKit documents but no public
header declares, are also accepted. The result is an `objc.Selector` that lowers
to `@selector(name:)` with no runtime lookup. A responder that handles the
action is not guaranteed: AppKit disables a nil-target menu item that no
responder answers. A registration that also takes a target still requires
`objc.selector(Type.method)`. `objc.action` is native-only; Stage 0, and
editor diagnostics built on it, report `objc has no method "action"`.

Zeroing `weak` Objective-C delegate and data-source properties use
`objc.bind`:

```zs
const binding = objc.bind(tableView, {
  dataSource: controller,
  delegate: controller,
});
```

The object literal names real imported writable protocol properties. Each value
must be a stored Z class implementing the property's protocol. The returned
`objc.Binding` retains the native object, generated `NSObject` adapter, and Z
controller, so the native weak property cannot dangle while the token is live.
The current adapter rejects `assign` and `unsafe_unretained` properties:
releasing their adapter would otherwise leave a dangling native pointer because
those storage conventions do not zero themselves.

An imported method may instead accept and retain an `id<Protocol>` directly,
without a weak property or a paired remove call. `objc.adapt` creates the owned,
storable protocol carrier for that shape:

```zs
const controller = new SchemeHandler({});
const adapter = objc.adapt<WebKit.WKURLSchemeHandler>(controller);
configuration.setURLSchemeHandler(adapter, forURLScheme: "zapp");
```

The controller must be a stored Z class implementing the exact imported
protocol. The adapter also answers the methods that protocol inherits: an
`NSTextViewDelegate` adapter conforms to `NSTextDelegate` and receives
`textDidChange:`. The result has the nominal type
`objc.Adapter<WebKit.WKURLSchemeHandler>` and may be kept in an ARC class field.
Its native representation is the direct `id<WKURLSchemeHandler>` reference:
the generated `NSObject` adapter retains the Z controller, and normal ARC
storage retains the adapter. There is no second wrapper or dispatch layer.
Passing an adapter for a different protocol is a compile error even though both
native values erase to Objective-C object references. An adapter has no methods
of its own: call the controller directly rather than the protocol method on the
adapter.

Protocol existential values may widen to an ordinary Objective-C `id`
parameter without allocation or a source-level cast. The reverse direction is
not implicit: narrowing untyped `id` to a specific class still uses
`instanceof`, and a specific protocol requires checked protocol provenance.

This first tier is conservatively main-thread-bound for construction, use,
and destruction. It is intended for stored handler properties such as
`WKWebViewConfiguration.setURLSchemeHandler`. Use `objc.bind` for zeroing weak
protocol properties, `objc.register` when add/remove calls define the lifetime,
and `objc.connect` for target/action.

Retained method-based protocol registrations use `objc.register`:

```zs
const registration = objc.register({
  add: contentController.addScriptMessageHandler(handler, "zapp"),
  remove: contentController.removeScriptMessageHandlerForName("zapp"),
});
```

Both fields are checked imported Objective-C method calls on the same stored
receiver. The add method must contain exactly one `id<Protocol>` parameter, and
the supplied stored Z class must implement that imported protocol. Registration
is immediate. `objc.Registration` then owns the receiver, generated adapter,
and Z controller; during cleanup it invokes the remove method exactly once
before releasing the adapter. The token must be bound or stored. In the first
tier, remove arguments must reuse stable add-time names or literals with the
same native ABI type, preventing teardown from evaluating arbitrary source.

Adjacent `.zd` contracts can safely restrict native pointer surfaces without
introducing a raw pointer into Z. `parameter: null` permits only the native null
value for that parameter. A `view cstring | null` result denotes borrowed,
NUL-terminated native text tied to the function's single borrowed pointer
input. It must be checked for null before `String.from` makes an owned copy;
the owner cannot be consumed while the view remains live.

A fixed C `const char *` input inferred as `cstring` is also call-scoped. Z may
pass an owned `String` directly: its existing NUL-terminated byte storage is
projected for that invocation, the native callee receives one `const char *`,
and ownership plus cleanup remain with the Z caller. Persisting that pointer
after the call still requires an explicit native lifetime contract.

A part of a text from `viewBytes` can be passed the same way. C text ends at a
zero byte, and a part usually has more text after it, so Z then passes a
temporary copy of the part. It frees the copy after the call, or at the end of
the block when the call gives a pointer back, since that may point into the
copy. A part that reaches the end of its text needs no copy.

Some native operations keep the owner alive while invalidating storage exposed
by earlier views. A `.zd` function fact such as `invalidates statement;` makes
that effect explicit. The call is rejected until every view derived from
`statement` reaches its last use. Copying borrowed text with `String.from`
creates independent owned storage and therefore ends the loan normally. This
is not `inout`: the C ABI may still receive the same `sqlite3 *` value rather
than writable pointer-slot storage.

Runtime-owned storage may instead be named once in the declaration module:

```z
lifetime eventMemory;

export type NativeTextEvent {
  project text: view cstring | null {
    borrowed from eventMemory;
  }
}

export function native_poll(out event: _): _ {
  invalidates eventMemory;
}
```

This `lifetime` is a compile-time `.zd` identity, not a general Z lifetime
parameter or runtime object. The projected field is available only through a
view-only native record. `native_poll` is rejected while the view is live;
`String.from(text)` makes an independent owned copy when persistence is needed.
Clang verifies the record field and compatible `const char *` ABI. The contract
author remains responsible for the behavioral claims that the bytes actually
belong to `eventMemory` and that the listed calls invalidate it.

A declaration parameter may also use `{ fixed NATIVE_CONSTANT; }`. The
parameter remains part of the header-verified native ABI but is omitted from Z
calls; code generation inserts the named header constant. This is intended for
legacy conventions such as SQLite's `SQLITE_TRANSIENT`, where the C type alone
does not express the safe ownership policy. For an explicitly typedef-cast
integer sentinel, Clang canonicalizes the cast type and Z accepts the fact only
when it matches the hidden native parameter; a function-pointer-shaped
sentinel does not become a general safe Z value.

```z
const rowStatus: i32 = sqlite.SQLITE_ROW;
const bytes = sqlite.sqlite3_column_text(statement, 1);
if (bytes == null) return "missing";
const title = String.from(bytes);
```

The first C-macro tier imports active object-like integer-literal and composable
integer-expression macros defined directly by the requested header. Clang's
target integer rules determine their Z type, namespace and selective imports
treat them like other native constants, and generated source preserves the
original macro token. There is no runtime wrapper or textual expansion in Z.
Header-defined top-level `static const` scalar values are imported through the
same typed constant surface. This includes SDK conventions such as AppKit's
`NSModalResponseOK`; the Clang-derived typedef or builtin scalar type is kept,
and generated native source references the symbolic declaration directly.
So are `extern const` numbers, such as AppKit's `NSFontWeightBold`, whose values
a library holds.
Explicitly typedef-cast integer sentinels additionally participate in checked
`fixed` facts as described above. Function-like macros, strings, aliases, and
general constant expressions remain outside ordinary Z values.

C++ values use their native construction and destruction rules. Swift
interop uses interfaces generated by the Swift toolchain rather than a
reimplementation of the Swift ABI. Unsafe pointer operations, when added,
remain explicit escape hatches rather than the default interop path.

C++ free functions preserve their namespace hierarchy. A unique leaf name may
also be called through a short module alias; colliding leaf names require their
qualified namespace path. Imported overloads are selected from argument count
and type, with integer literals preferring `i32` and floating literals
preferring `f64`. If no unique best native signature exists, compilation fails
with `Z0803` and lists the remaining candidates.

Imported C++ records and opaque values use that same hierarchy. For example,
`cpp.zcpp.Point` is both a valid type annotation and record constructor path.
`cpp.Point` is available only when `Point` is unique across the imported module;
otherwise completion omits it and the qualified native namespace is required.

An adjacent `.zd` file may constrain an opaque native value's lifecycle:

```z
declare module "library.hpp" {
  export type zcpp.ManagedValue {
    copy;
    deinit;
  }
}
```

This does not define a Z type or repeat C++ layout. It names an existing native
type and records which of `copy`, `move`, and deterministic `deinit` are safe.
Capabilities must agree with Clang. Copyable native values follow ordinary C++
copy construction. A value declaring `move` without `copy` follows Z's
single-owner rules: an owned binding, argument, return, or containing Z struct
is consumed at the Z level and emitted with native C++ move construction.
Borrowing with `in` does not consume it. The moved-from C++ object's destructor
still runs normally, while Z rejects later source use.

Lifecycle and thread safety are separate contracts. A native owner may cross an
explicit thread only when its declaration adds:

```z
thread {
  transfer;
  deinit;
}
```

`transfer` authorizes moving one unique owner to another thread; inner `deinit`
authorizes destruction on that receiving thread. The first executable tier
supports move-only C++ values and owned C handles. `share` is reserved for a
future retained/shared native identity and is not executable yet. Because these
facts are not encoded by ordinary C/C++ ABI types, declaring them is a trusted
FFI assertion.

Public constructors plus static and instance methods on contracted C++ values are
imported from the header without wrapper declarations. Construction and static
calls live on the native type:

```z
const direct = native.zcpp.ManagedValue(20);
const made = native.zcpp.ManagedValue.from(22);
```

`Type(args)` constructs an owning native value. It intentionally omits `new`,
which is reserved for ARC-managed Z classes. A native `const` instance method
borrows its receiver; a non-const method requires addressable `let` storage:

```z
let copied = owner;
copied.value.add(2);       // C++ mutable receiver
const answer = copied.value.value(); // C++ const receiver
```

Calls lower to ordinary C++ construction, static calls, or member calls. Native
overloads use the same exact selection and `Z0803` diagnostics as imported free
functions. Copy/move constructors are ownership mechanics rather than ordinary
constructor overloads. The synchronous move-only tier supports locals, owned
parameters and returns, whole Z value structs, growable `Array<T>` buffers, and
named Z enum payloads. Array growth uses native move construction and reverse
destruction. Named enums borrow their payload under `match (in value)` and move
it into the arm under consuming `match (value)`; their active native payload is
destroyed automatically. These storage shapes also compose with ordinary
Z-managed fields such as `String`.

Compiler-provided `Option<T>` and `Result<T, E>` use the same non-trivial
tagged-union lifetime machinery, including borrowed and consuming matches.
Direct async frame locals, whole Z value structs/enums containing them, and
fallible task results also support move-only native storage through `try await`
and `attempt await`. Unqualified owned async parameters move native values or
whole native-owning Z aggregates into the child frame at `await`/`task`; the
source is unavailable immediately after task creation. ARC class fields, owned
closure environments, ownership-bearing async output, and child-task output remain
later construction paths. Immutable `in` value/native parameters may suspend: direct
await bounds the borrow to its join, while task requires an explicit `async
scope` and keeps the owner immutable and unmovable until each borrowing task is
joined. ARC class parameters omit `in` and use their ordinary retained-reference
behavior. Value/native `inout` parameters may suspend when called through direct
`await`; the caller's mutable storage remains stable and inaccessible until the
join. An explicit async scope also permits one `inout` child task to hold
exclusive access. Consuming that task through await or cancellation releases the
borrow early; otherwise scope exit releases it. Async `Slice<T>` parameters copy
only their pointer/length descriptor and borrow fixed-array or growable
`Array<T>` backing storage under the same direct-await or scoped-task rules.
The owner may contain Z cleanup-bearing or move-only C++ elements; task-frame
cleanup destroys initialized elements in reverse order on success, failure, or
cancellation. A live Slice loan prevents `Array.push` and other owner mutation
that could invalidate its data pointer. ARC-reference rebinding is not
implemented. Non-throwing
direct-awaited `out` parameters may initialize cleanup-free caller storage and
must do so on every successful path; child-task and ownership-bearing output remain
deferred. Mutations made before failure or cancellation are not rolled back.

Swift-generated C++ compatibility values use this same surface. For example,
the current owned-value probe supports `Swift.OwnedCounter.init(40)`,
`counter.getValue()`, and `counter.setValue(42)`. A generated const method is an
`in` receiver borrow; a generated mutating method requires addressable `let`
storage and is presented as `inout this` in editor help. This is direct generated
C++ member interop, not Swift property syntax: property sugar, generics,
protocols, errors, async, and packages remain separate slices.

A generated `swift::String` return converts when its destination is explicitly
Z `String`:

```z
const description: String = Swift.describeOwnedCounter(counter);
```

This creates a fresh owned UTF-8 copy and preserves the native byte length,
including embedded NUL bytes. Omitting `: String` is diagnosed so that the copy
is visible in source. Swift `String` parameters are not yet accepted: Apple’s
current C++ overlay constructs them through a null-terminated input path, which
cannot represent every Z `String` safely.

Named C++ value references reuse Z's existing parameter capabilities. No C++
reference punctuation enters Z source:

```z
native.inspect(value);              // const T&: call-scoped in borrow
native.adjust(inout value, 2);      // T&: explicit mutable borrow
native.consume(value);              // T&&: owned move-only transfer
```

The same mapping applies to receiver-qualified methods. `const &` borrows an
immutable receiver, `&` requires addressable `let` storage, and `&&` consumes a
move-only receiver. Hover and signature help show `in`, `inout`, or `move this`
using Z terminology. C++ references do not prove non-escape behavior; imported
native code remains a trusted boundary and the first tier treats reference
borrows as call-scoped.

Reference returns, builtin scalar references, copyable `T&&`, and overload sets
whose only distinction changes an argument or receiver capability remain
deferred. The last case is diagnosed rather than silently choosing borrow or
consume. Conversions and general templates also remain later tiers.

Native namespaces may also be selected and aliased with ordinary import syntax:

```z
import { zcpp as math, alpha, beta } from "cpp_math.hpp";

const origin = math.Point({ x: 20, y: 22 });
const moved = math.translate(origin, 1, -1);
```

The binding is a compile-time Z namespace for the native C++ namespace; it does
not create a runtime object or wrapper. Selecting the namespace is preferred
when leaf declarations collide across C++ namespaces.
