# Executor placement

Status: a `@thread(main)` declaration states where its code runs, and an async
caller on another thread reaches it with `await f(...)` or `task f(...)`, which
hop to the main executor through structured task frames. Async callees use
their own task frame without nesting `Task`; plain values, String copies, Z ARC
classes, and Objective-C identity from an owning async task cross as their
parameters take them. Native-worker handoff and main-thread work inside a loop
that owns the main thread (AppKit, a Win32 message loop, or a Linux loop through
`thread.drainMain()`) are implemented. Executors other than `thread.main` are
not implemented.

This document describes how executor placement relates to structured
concurrency, task results, and explicit operating-system threads. Native
compiler coverage is tracked in [`bootstrap-status.md`](bootstrap-status.md).

## Design goal

Z should keep three concerns orthogonal:

1. **Placement:** where an operation is allowed or scheduled to execute.
2. **Concurrency:** whether the current task waits or forks a child task.
3. **Lifetime:** which structured scope owns and joins that child task.

The central source-level invariant is:

> `task` is the construct that visibly forks concurrent work. A declaration's
> `@thread(...)` attribute states where its code runs. `async scope` owns
> child-task lifetime.

This avoids conflating executor affinity with thread creation or lexical task
joining.

## Executor values

The attribute's argument names a built-in thread, so `@thread(main)` needs no
import. Library APIs that take a target, such as `tasks.schedule(thread.main,
...)`, use the typed capability from the standard thread namespace:

```z
import { thread } from "std/thread";
```

`thread.main` is the only executor target. Pools and application executors are
not implemented.

## Two execution forms

Executor proof comes from the enclosing declaration. Code already running
under a declaration such as `@thread(main) function title(): String` accesses
main-isolated state directly; there is no block that runs a few statements on
another executor. Work that runs on main is a named `@thread(main)` function,
and its parameters state what it takes from the caller.

### Hop, wait, and receive a value

```z
@thread(main)
function readWindowTitle(window: Window): String {
  return copy window.title;
}

async function refresh(window: Window): void {
  const title = await readWindowTitle(window);
}
```

When the callee runs on `main` (a `@thread(main)` function or method, a
main-only C or Objective-C function, or a `@thread(main)` function value), an
off-main async caller writes the plain `await f(...)` or `task f(...)`, and the
callee decides where it runs. The parameters are the transfer and loan
boundary. If necessary, the call is scheduled on `main`, the current task
suspends, and it resumes with the value. It does not expose a task handle
because the operation is immediately awaited.

This awaited hop evaluates its arguments on the calling thread, in order,
before it hops; only the call itself runs on `main`. An argument that needs
`main` hops on its own:

```z
await show(await readWindowTitle(window)); // two hops
```

`await show(readWindowTitle(window))` from another thread is an error (Z0711):
`readWindowTitle` would run on the caller. Each argument crosses as its
parameter takes it, so its type must be able to cross threads; an `in` or
`inout` argument lends the caller's storage, which waits for the hop.

A field of a main-isolated value is read the same way (native-only):
`await window.count` or `await copy window.title` reads the field on `main` and
brings the value back, copying an ownership-bearing field there as any read of
one does. Only the read hops, so `(await copy window.title).byteLength` measures
the copy on the caller. A field path in front of a hopped call or read, such as
`await app.window.measure()`, is read on `main` in the same trip; a call in that
path needs its own `await`. A field whose value is itself main-isolated cannot
come back (Z0712), and writes never hop: they go through an awaited method.

On code proven to run on `main`, the call is direct, and `await` on a
synchronous `@thread(main)` call there is an error (Z0701), since nothing can
suspend. `await scheduler.yield()` explicitly cooperates with the current
executor instead.

An async `@thread(main)` callee keeps main-executor proof across its own
suspensions, so its continuations resume on `main`:

```z
@thread(main)
async function refreshOnMain(): Status {
  return await mainIsolatedOperation();
}

const value = await refreshOnMain();
```

The two `await` keywords describe different boundaries. The caller's hops to
`main` and joins the call. The callee's suspends the operation while retaining
main-executor proof.

### Fork a structured child on an executor

```z
const titleTask = task readWindowTitle(window);

doOtherWork();
const title = await titleTask;
```

This form starts a hot child task on `main` and immediately returns its handle.
The expression has type `Task<T>` or `Task<T, E>`. The parent continues without
waiting, while the enclosing structured scope retains responsibility for
joining or cancelling the child. From code already on `main`, `task f(...)`
follows ordinary `task` scheduling.

When the callee is async, the hop schedules that callee's task frame directly.
`task load()` therefore has type `Task<T, E>`, never `Task<Task<T, E>>`. A
synchronous callee is wrapped in a minimal one-shot placed frame. The current
bootstrap requires an async adapter for a throwing synchronous callee because
synchronous `try` lowering inside task frames is still pending.

An ordinary async ARC-class method may use a placed async method call as its
tail result:

```z
readonly class PublishService {
  @thread(main)
  async function publish(): i32 {
    await delay(10);
    return 42;
  }

  async function invoke(): i32 {
    return await this.publish();
  }
}
```

The fixed-point compiler keeps `invoke` and `publish` as separate heap-owned
task frames. Cancellation of `invoke` is forwarded to the active main-isolated
child, and both frames run their ordinary ownership cleanup exactly once. The
same nonblocking shape works for a free function:

```z
@thread(main)
async function publish(service: PublishService): i32 {
  await delay(10);
  return 42;
}

async function invoke(service: PublishService): i32 {
  return await publish(service);
}
```

The placed child can also produce one frame-owned local before a synchronous
suffix:

```z
async function invoke(service: PublishService): i32 {
  const status = await publish(service);
  return status == 42 ? 0 : 1;
}
```

A throwing child uses the ordinary Z propagation spelling:

```z
async function invoke(
  service: PublishService
): i32 throws PublishError {
  const status = try await publishChecked(service); // @thread(main), throws
  return status == 42 ? 0 : 1;
}
```

The suspended child returns its full `Result<i32, PublishError>` across the
executor boundary. On success the frame extracts `i32` and runs the suffix. On
failure it moves the owned `PublishError` into the parent result, skips the
suffix, and performs the same child, argument, and local cleanup as an ordinary
`try` propagation. Cancellation remains structural rather than becoming a
`PublishError`.

The fixed-point tier also composes an ordinary service await with an explicit
publication await:

```z
async function handle(
  service: SearchService,
  request: Request
): i32 {
  const routed = await service.route(in request);
  const published = await publish(routed);
  return published.status;
}
```

Both child operations use the same heap-owned parent frame. A value parameter
lent to the first child is borrowed directly from stable frame storage rather
than from a temporary poll-stack alias. The routed result can then move into
the main-isolated child, and the published result remains owned until the
synchronous suffix consumes or destroys it. Parent cancellation is forwarded
to whichever child is active. Arbitrary suspension counts, nested suspension,
and broader suspending control flow remain staged.

## Result and error types

The callee's declared signature is the operation's contract. The execution form
determines the outer expression type:

| Form, for `@thread(main) function f(): T throws E` | Expression type |
|---|---|
| `try await f()` | `T` |
| `attempt await f()` | `Result<T, E>` |
| `task f()` | `Task<T, E>` |

## Errors and acknowledgement

A fallible placed child preserves Z's normal typed error channel:

```z
@thread(main)
function keyWindow(): AppKit.NSWindow throws WindowError {
  const window = application.keyWindow;
  if (window == null) {
    throw WindowError({ message: "No key window" });
  }
  return window;
}

const windowTask = task keyWindow();
const observed = attempt await windowTask;
```

A throwing child task must be explicitly acknowledged with `try await`,
`attempt await`, cancellation, or a future explicit scope error policy. A bare
fallible `task` must not silently discard its error.

## Structured concurrency, not detachment

`task f()` on a `@thread(main)` callee is "fire and continue," not true
fire-and-forget:

```z
async scope {
  task window.updateDashboard(result);

  continueBackgroundWork();
}
// The main-executor child is finished here.
```

Even when its handle is not bound, the child is owned and implicitly joined by
the enclosing `async scope`. The enclosing async function's root task scope
provides the same ownership rule outside an explicit nested scope.

Truly detached work has different lifetime and error semantics and remains a
separate future facility. A library operation such as `main.post(...)` may be a
better shape than weakening `task`; it would require owned captures, an
explicit error sink, and runtime-owned lifetime.

## Capture and transfer safety

An executor can run on the current thread, another thread, or a pool. Placement
alone must not imply that arbitrary storage is sendable.

The transfer rules reuse Z's ownership vocabulary and unified loan checker:

- recursively plain values may copy;
- uniquely owned values may explicitly move;
- proven readonly ARC identity may share through atomic ARC;
- mutable shared state requires isolation rather than unchecked aliasing;
- native values require trusted transfer/share/destruction-affinity facts;
- borrows, views, and slices require a proven cross-executor loan lifetime; and
- the parent may not use a uniquely moved value after the fork.

The callee's parameters state how the placed operation may access the caller's
bindings, in Z's ordinary capability vocabulary:

```z
@thread(main)
function apply(in config: Config, inout value: i32, buffer: Buffer): i32 {
  value = value + config.increment;
  consume(move buffer);
  return value;
}

const updated = await apply(in config, inout value, move buffer);
```

- a value parameter receives its argument copied or moved, as in any call;
- `in` is a readonly loan of the caller's storage; and
- `inout` is one exclusive mutable loan.

For value storage, `inout` requires a mutable `let` binding. ARC class binding
immutability remains distinct from instance mutation: a `const` class reference
may be passed `inout` when the callee invokes mutable class behavior, while the
reference itself is not rebound.

An `in` or `inout` loan remains active until the call completes: through the
`await`, or for `task`, through an explicit `await`/cancelling join or the
enclosing `async scope`'s implicit join. Merely requesting cancellation does
not release a loan. The parent may use the binding again after that join; a
moved argument remains moved unless ownership is explicitly returned as the
result. A borrowed argument to `task` requires an explicit `async scope`:

```z
const value = await refresh(inout state);
const loading = task load(model);
```

The current executable tier applies these concrete rules:

- recursively plain arguments copy into the placed task frame;
- `in` borrows read-only until join;
- `inout` exclusively borrows mutable caller storage until join;
- `move` transfers a unique owner into the placed task frame;
- a native worker may capture a deeply readonly/shareable Z class normally;
- it may carry a `@thread(main)` Z class or `@thread(main)` function
  value opaquely, use it only in an awaited hop of its methods and field reads
  or as an argument to a `@thread(main)` callee, and release that transferred
  retain back on main; natively it may also read the class's `@thread(any)
  readonly` fields and call its `@thread(any)` methods directly;
- it may not carry raw Objective-C identity through itself merely to place it
  back on main; and
- the only executable placement target is currently `thread.main`; pool
  executors remain planned.

The application-shaped path keeps UI identity in its main async task, lets a
worker return owned Z data, and then passes both to a main-isolated function:

```z
@thread(main)
async function main(): i32 {
  const app = currentApplication();
  const work = thread.spawn((): String => buildStatus());
  const status = await work;

  publishStatus(app, status); // already on main: a direct call
  return 0;
}
```

## Relationship to existing execution primitives

| Syntax | Meaning |
|---|---|
| `task operation()` | Fork a structured child on the inherited executor |
| `async scope { ... }` | Own and join lexical child tasks |
| `await operation()`, `operation` `@thread(main)` | Hop to main if necessary, wait, and produce `T` or `E` |
| `task operation()`, `operation` `@thread(main)` | Fork a structured child on the existing main executor |
| `thread.spawn(operation)` | Allocate and start one dedicated OS thread |

`thread.spawn` is not defined by whether the OS thread has a debugging name.
Naming can be optional metadata:

```z
thread.spawn({ name: "image-decoder" }, move () => decode(image));
```

It still means one new dedicated OS thread, unlike `task` on a `@thread(main)`
callee, which targets an existing executor.

### Dispatching from a native worker

`task f()` on a `@thread(main)` callee is legal inside the synchronous closure
passed to `thread.spawn`. This is Z's structured analogue of dispatching
asynchronously onto a platform main queue:

```z
@thread(main)
function display(snapshot: Snapshot): void { /* ... */ }

const worker = thread.spawn(move () => {
  const snapshot = calculateSnapshot();

  task display(snapshot);

  continueBackgroundWork();
});

await worker;
```

The `task` does not suspend the native closure. The dedicated OS
thread may exit after its synchronous body finishes, while the owning worker
`Task` remains incomplete until its placed children finish. This preserves
structured lifetime without parking the OS thread. Cross-thread captures must
still satisfy transfer rules.

A wholly main-isolated Z ARC identity may be retained on main and carried
opaquely by the worker:

```z
@thread(main)
class Presenter {
  label: AppKit.NSTextField;

  function publish(in status: String): void {
    this.label.stringValue = status;
  }
}

@thread(main)
function publishAnswer(presenter: Presenter, answer: i32): void {
  presenter.publish(`Ready: ${answer}`);
}

const presenter = new Presenter({ label });
const worker = thread.spawn(async move (): i32 => {
  const answer = await calculate();
  await publishAnswer(presenter, answer);
  return answer;
});
```

The worker has no permission to dereference, alias, return, retain, or release
`presenter`. The hopped call uses the reference only on main. Natively, the
worker may also write `await presenter.publish(...)`, which hops the method call
the same way, read a Z field with an awaited read, and use the class's
`@thread(any)` members directly, since those reach no main-only state. Once the
worker is done, its transferred retain goes back to main for release. This is
transport of an executor-bound capability, not general thread sharing. Its ARC
counter is atomic for transport, while member access and final destruction
remain executor-checked. Raw Objective-C references remain rejected as worker
captures.

A class with member-level isolation is less restrictive:

```z
class Application {
  readonly name: String;
  readonly state: Mutex<ApplicationState>;

  @thread(main)
  window: AppKit.NSWindow;

  function revision(): i32 {
    return this.state.withLock((in value): i32 => value.revision);
  }

  @thread(main)
  function show(): void {
    this.window.makeKeyAndOrderFront(null);
  }
}
```

Construction and destruction remain on main because `window` is stored there.
The ARC identity may cross a native worker with the same explicit `move`
closure boundary. `revision()` and the readonly thread-safe fields remain
available on that worker; `window` and `show()` do not. Mutable or
non-shareable unannotated fields are conservatively treated as main-only.

When the worker itself needs a value or ordered completion from main, it may be
explicitly async:

```z
@thread(main)
async function buildMainStatus(): Status throws WorkError { /* ... */ }

const worker = thread.spawn(async move (): Status throws WorkError => {
  const status = try await buildMainStatus();
  return status;
});

const status = try await worker;
```

The worker owns a private executor. It stays alive while suspended, the hop
places the call on the main executor, awaits inside `buildMainStatus` resume on
main, and completion enqueues the worker's continuation back onto the private
executor. Ordinary continuations and `task`
children therefore remain bound to the same dedicated OS thread. Cooperative
cancellation is delivered to the executor that owns each child, so a suspended
worker can unwind structured children and owned frame state before the thread
is joined.

## Foreign and Objective-C affinity

Foreign declarations can state executor requirements that headers do not
encode while preserving the imported ABI:

```z
declare module "AppKit/AppKit.h" {
  @thread(main)
  export function display(in window: NSWindow): void;
}
```

The importer/FIIR represents the semantic fact independently of the surface
spelling. An async caller on another thread calls such an API with `await`,
which hops as it does for a `@thread(main)` Z function; a synchronous caller
there gets a targeted diagnostic (Z0711).

Callbacks that an Objective-C API guarantees to invoke on main should establish
main-executor proof inside their bodies. Cross-thread callbacks instead need a
safe runtime handoff into a Z-owned executor/task scope.

The first checked callback tier describes arbitrary native invocation with
`thread any`, but deliberately does not make main-thread work detached.
Generated C callback trampolines and ARC-owned Objective-C block adapters both
enter the runtime captured when the callback was registered, including while
native release destroys the closure environment. This covers blocks surfaced
by generated Swift Objective-C headers as well as direct Objective-C APIs. The
bounded entry permits atomic ARC, synchronized `Once<T>.get()`, mutex access,
and executor-routed final release; it does not turn the foreign thread into a Z
executor or grant main proof. Nested entry restores the previous thread context
on every return path, and the callback box keeps the owning executor alive
until native release.

The imported thread-safe `TaskScope` then owns operations submitted by foreign
callbacks, rejects new operations during close, and joins accepted work.
`async scope updates {}` exposes that same handle as `updates`
without creating a second concurrency model. The current executable tier
accepts synchronous nonthrowing `(): void` operations or explicitly async,
nonthrowing `async (): void` roots placed on `thread.main`. The async form may
suspend and own structured workers; it handles typed child errors locally
because submission has no result task. `schedule` returns a non-joining
`TaskControl` for the admission race and per-operation cancellation; the scope
still joins every accepted root. Additional executors and supervisor
error policies remain future layers. Repeated callbacks may eventually lower
into an async generator so ordinary `try for await` owns registration and
cancellation.

## Function-level isolation

Z declarations place executor isolation in the declaration header:

```z
@thread(main)
class NotesController {
  function refresh(): void { /* main proof is established here */ }
}

struct WindowModel {
  controller: NotesController;
}

@thread(main)
function displayError(in error: SaveError): void {
  /* main proof is established here */
}
```

Methods, construction, stored-field access, cleanup, and deinitialization of an
isolated aggregate require the named executor. Affinity remains transitive
through inline value and native storage. ARC class fields are the deliberate
exception: `WindowModel` stores a retained, executor-routed handle, so the
model may carry that identity without inheriting whole-value isolation.
`controller.refresh()` still requires main proof, and constructing or finally
destroying `NotesController` still belongs to main. Hover identifies the field
as a transportable ARC handle and preserves the referenced class's member
contract.

This does not make every containing aggregate automatically transferable
between OS threads; ordinary `thread.spawn` capture and ownership rules still
apply to the complete value graph. It permits construction, return, storage,
and cleanup of the ARC handle on a registered worker because atomic retain and
executor-routed final release already preserve its lifecycle.

An async caller that is not proven to run on main reaches an isolated function
with `await f()` or `task f()`, which hop to main. Synchronous code on another
thread cannot wait for main: make the caller async, or queue the work with
`tasks.schedule(thread.main, ...)`.

Synchronous function values preserve this effect explicitly:

```z
type MainOperation = @thread(main) () => i32;

struct OperationEntry {
  run: MainOperation;
}

@thread(main)
function readWindow(): i32 { /* ... */ }

@thread(main)
function main(): i32 {
  const operation: MainOperation = readWindow;
  const entry = OperationEntry({ run: operation });
  return entry.run();
}
```

Construction and invocation require main proof, and storing the callable gives
the containing aggregate main lifecycle affinity. The qualifier schedules
nothing by itself: an off-main async caller writes `await operation()` or
`task operation()`, which hops only the call to thread.main, as for a named
`@thread(main)` function. The native compiler lifts such a call when a local,
parameter, or capture names the value; one held in a field or element is
rejected (Z0700). A `@thread(any)` callable may satisfy this destination, but
a main-only value cannot be weakened to an ordinary local callable. A native
worker may carry one opaquely, as it carries a main-isolated class: it may only
call it on thread.main, and its transferred retain goes back to main, so the
closure's captures are destroyed there. Suspending and method-valued callables
remain later tiers.

A closure literal lent to a callee's proven non-escaping `in` callback
parameter needs no qualifier. It runs during the call on the caller's executor,
so it receives the caller's proof; see
[closures and function values](language-reference.md#closures-and-function-values).

## Member-level isolation

The same attribute may mark a stored field or a method:

```z
class Application {
  readonly identifier: String;
  readonly state: Mutex<ApplicationState>;

  @thread(main)
  window: AppKit.NSWindow;

  function identifierByteLength(): usize {
    return this.identifier.byteLength;
  }

  @thread(main)
  function centerWindow(): void {
    this.window.center();
  }
}
```

This is a positive capability restriction. A whole `@thread(main) class
Application` remains wholly isolated, except members marked `@thread(any)`
(native-only), which the language reference describes. For a mixed-affinity
class, the isolated field
still determines construction, destruction, and cleanup placement, while
unrelated readonly thread-safe members retain any-thread access. `Mutex<T>` is
the intended route to synchronized mutable state.

An unrestricted method receives no implicit main proof. Accessing `window`
therefore diagnoses at the method body; mark the method `@thread(main)`.
Unrestricted methods cannot pass, return, copy, or otherwise escape bare
`this`; they may use accessible members and call other unrestricted methods.
Trait conformance follows substitutability: an unrestricted implementation may
satisfy a main-only requirement, but a main-only implementation cannot satisfy
an unrestricted requirement.

## Scheduling and cancellation

- `await f()` on a `@thread(main)` callee is a direct call when the caller is
  proven to run on main; otherwise it enqueues the call and suspends the
  current task.
- `task f()` on a `@thread(main)` callee creates a hot structured child and
  lets the parent continue.
- Cancellation before a placed child starts should prevent its body from
  running when possible.
- Once running, cancellation remains cooperative and must preserve cleanup.
- Leaving a structured scope joins placed children just like inherited-executor
  children.

A native worker publishes placed frames through a mutex-protected inbound
queue and wakes the main executor. While a loop the program handed the main
thread to owns it, that work still runs there:

- **macOS:** native `z` queues one ticket on the main dispatch queue, which
  AppKit's run loop and `CFRunLoopRun` service in common modes, and arms main's
  next timer with `dispatch_after`. Stage 0 registers a `CFRunLoopSource`.
- **Windows:** the main executor owns a message-only window. A wake posts a
  message to it, and main's next timer is a `SetTimer` on it, so any loop that
  dispatches messages runs main's work, modal loops included (menus, window
  move and resize, `MessageBox`).
- **Linux:** there is no single system loop. `thread.mainWakeDescriptor()`
  returns one descriptor, readable while main has ready work or a due timer
  (an eventfd and a timerfd in an epoll set). A loop watches it
  (`g_unix_fd_add`, `QSocketNotifier`, `poll`) and calls `thread.drainMain()`
  when it is readable.

`thread.drainMain(): Option<u64>` runs main's ready work and returns the
milliseconds until main's next timer, or `none`. It works on every platform,
so a loop that polls once per frame can call it instead of watching a
descriptor. It must run on the main thread. Inside a poll of main's executor,
such as a nested loop a main-thread task opened for a modal dialog, it runs
nothing, as a main-queue block nested in another does on macOS; main's work
resumes when that poll returns. `thread.mainWakeDescriptor(): Option<i32>` is
`none` off Linux, where the platform wakes the loop itself, and in a program
whose `main` is async: that `main` drives main's executor itself, and a loop it
runs is inside one of its polls, so native `z` wakes no host loop for it. Using
either function gives the program a main executor. A library gets one when its
host initializes it on the main thread
([C exports](c-exports.md#work-on-the-main-thread)).

A function on main that isn't async waits for the workers it started before it
returns, and those may be waiting for main. When no Z task is running on main,
such a wait runs main's work as usual. Inside a task, native `z` runs only what
that worker asked main for, directly or through workers it started and the calls
they made. Main's other work stays queued until the task itself waits or ends,
since it could change what the waiting code is using. The wait still holds up
main, and a program's window with it, for as long as the worker takes: an async
function that awaits its workers doesn't. It never ends when the worker needs
something only that other work provides, such as a value it would send to a
channel.

When no host loop owns the main thread, Z waits for its own work there. On
macOS, in a program that imports foreign code (C, Objective-C, or Swift),
native `z` waits in the main run loop (`CFRunLoopRunInMode` in the default
mode) rather than on a condition variable or a sleep, so main-queue blocks,
main-run-loop timers, and delegates scheduled on main's run loop run while
main waits: a completion handler the main queue runs can send the value a
plain `async function main` awaits. Each wake of an executor made on main also
signals a run-loop source, which ends the wait, and a pending delay bounds it.
The loop runs only when no task is mid-poll on main, so nothing it runs nests
inside a Z task; a wait inside one waits as before. The program still exits
when `main` returns, whatever main-queue work is left. A program with no
foreign imports cannot queue main-queue work, and it waits as before. Windows
(a plain async `main` does not pump the thread's message queue) and Linux are
unchanged.

These are runtime adapters behind the same `thread.main` semantics, not
source-language forks.

Platform-specific imports are selected with `@if(...)` over the compile-time
facts of `std/target` (native-only). A dropped import is never resolved, so an
unavailable header is never opened; ordinary Z code does not inherit C
preprocessor behavior.

## Alternatives deliberately rejected

### `scope main { ... }`

This conflates placement with lexical child-task lifetime. The explicit
composition remains clearer:

```z
@thread(main)
async function refreshAll(): void {
  async scope {
    // ...
  }
}
```

### JavaScript label syntax

```z
main: {
  // ...
}
```

This looks like a JavaScript control-flow label while assigning unrelated
executor semantics. It would misuse rather than benefit from TypeScript
familiarity.

### Placement blocks

Z has no block that runs a few statements on another executor, with or without
a capture list. Work that runs elsewhere is a named declaration: its name says
what it does, its `@thread(main)` attribute says where it runs, and its
parameters, with their `in`, `inout`, and value modes, say what it borrows or
takes from the caller. Function bodies hold only code that runs where the
function runs.

### Placement at the call site

The callee's declaration decides where it runs, so a call needs no placement
of its own: `await f()` hops because `f` is `@thread(main)`. A call-site target
would let two calls of one function run in different places and would repeat a
fact the declaration already states.
