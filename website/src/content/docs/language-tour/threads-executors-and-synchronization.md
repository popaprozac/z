---
title: Threads, executors, and synchronization
description: Distinguish structured tasks from OS threads, preserve executor affinity, and share mutable state safely.
sidebar:
  order: 14
---

Z separates three ideas that are often conflated:

| Surface | Meaning |
| --- | --- |
| `task operation()` | Start a structured child on the current executor |
| `thread.spawn(operation)` | Create one native OS thread |
| `@thread(main)` on a declaration | Run that code on the main executor; `await` or `task` reaches it from elsewhere |

Executor placement is not thread creation, and a task does not become
CPU-parallel merely because it can suspend.

## Native threads

Import the thread namespace explicitly:

```z
import { thread } from "std/thread";

async function main(): i32 {
  let readings = Array<i32>(20, 22);

  const calculation = thread.spawn(
    move () => readings[0] + readings[1]
  );
  // readings is unavailable: its owned buffer moved to the worker.

  const answer = await calculation;
  return answer;
}
```

A synchronous closure runs once on the new thread. An explicitly `async`
closure owns a private executor bound to that worker and resumes there after
supported suspension.

A capturing thread closure spells `move` because every capture must become
independent of the parent stack. The transfer classifier:

- Copies recursively cleanup-free values
- Moves unique owners such as `Array<T>` and owned `String`
- Atomically retains deeply readonly, cross-thread-shareable ARC identity
- Rejects borrows, views, arenas, and unproven mutable/native identities

For a copyable scalar, `move` owns a snapshot rather than making the parent's
binding disappear. A unique collection buffer genuinely transfers and becomes
unavailable in the parent.

## Resource cleanup on either thread

A resource with custom cleanup needs an explicit checked contract before it
can cross threads:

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

`closeDescriptor` represents your application/native helper. Its call must be
legal off-main, and every nested field must also support cleanup there. This
allows a unique resource to move to a worker or live inside shared
`Mutex<Resource>` ownership. Final release runs cleanup exactly once on the
releasing thread; the annotation does not hop executors or add a runtime lock.

The compiler rejects main-affine cleanup and nested unproven resources. A
mutable class does not become shareable, and an owned resource does not become
copyable. Ordinary unannotated `deinit` keeps its thread-local restrictions.

## Main-executor placement

Mark a function `@thread(main)` when it must run on main. The callee's
attribute decides where it runs, so an async caller on another thread reaches it
with a plain `await` or `task`:

```z
@thread(main)
function readWindowTitle(window: Window): String {
  return copy window.title;
}

@thread(main)
async function loadWindow(model: Model): Window { /* ... */ }

const title = await readWindowTitle(window);
const loading = task loadWindow(model);
const window = await loading;
```

- `await` hops to main, waits, and returns the result.
- `task` starts a hot structured child on main.
- Neither creates a new OS thread.
- The arguments are evaluated on the calling thread before the hop, so an
  argument that itself needs main hops on its own:
  `await show(await readWindowTitle(window))`.
- On code already running on main, the call is direct.

An ordinary async service method can delegate its tail result to a
main-isolated method without making the whole service main-only:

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

The parent remains a separately cancellable task. Cancellation is forwarded to
the suspended main-executor child, and both task frames retain their own
ownership cleanup.

A free helper has the same behavior:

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

The same child can produce one local before synchronous continuation:

```z
async function invoke(service: PublishService): i32 {
  const status = await publish(service);
  return status == 42 ? 0 : 1;
}
```

Typed failure keeps the same ordering and the same `try` spelling:

```z
async function invoke(
  service: PublishService
): i32 throws PublishError {
  const status = try await publishChecked(service); // @thread(main), throws
  return status == 42 ? 0 : 1;
}
```

The child transfers either the success value or the owned `PublishError` back
to the parent frame. Failure skips the success continuation and propagates from
`invoke`; cancellation remains a separate structural task outcome.

The fixed-point tier also composes ordinary service work with explicit main
publication:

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

Both awaits share one heap-owned parent frame. Borrowed value parameters point
into stable frame storage, owned results transfer between children exactly
once, and cancellation follows whichever child is active. This lets only the
UI publication be main-isolated instead of forcing the whole service handler
onto the main executor.

Work that needs several statements on main is a named `@thread(main)`
function. Its parameters state what it borrows or takes from the caller:

```z
@thread(main)
function addFirst(inout counter: Counter, values: Array<i32>): i32 {
  counter.value = counter.value + values[0];
  return counter.value;
}

const updated = await addFirst(inout counter, move values);
```

Z's existing capability vocabulary applies across the hop:

- `in` is a read-only loan until join.
- `inout` is an exclusive mutable loan until join.
- A value parameter receives a copy, or an owner the caller moves.

A borrowed argument to `task` requires an enclosing `async scope` so the
compiler has a lexical join boundary. `await` already joins before continuing.

## Executor-isolated declarations

Affinity is part of the declaration contract:

```z
@thread(main)
class NotesController {
  function showWindow(): void {
    // main proof is available throughout the class.
  }
}

@thread(main)
function updateWindow(): void {
  // main-only work
}
```

A mixed-affinity class can isolate only the native state that needs it:

```z
class Application {
  readonly name: String;
  readonly state: Mutex<ApplicationState>;

  @thread(main)
  window: AppKit.NSWindow;

  function revision(): i32 {
    return state.withLock((in value) => value.revision);
  }

  @thread(main)
  function show(): void {
    window.makeKeyAndOrderFront(null);
  }
}
```

The `Application` identity can travel opaquely while access to `window` and
`show()` remains guarded by main proof. Hover should expose the executor
contract and its originating field or type.

## Scoped shared mutation with `Mutex<T>`

```z
import { Mutex } from "std/sync";

struct State {
  completed: i32;
}

const state = Mutex(State({ completed: 0 }));

state.withLock((inout value): void => {
  value.completed = value.completed + 1;
});

const completed = state.withLock(
  (in value): i32 => value.completed
);
```

`withLock` blocks the current OS thread until it acquires the mutex. The closure
is synchronous and non-escaping; the protected `in` or `inout` borrow cannot be
returned, stored, captured by escaping work, or held across `await`.

The mutex is non-reentrant. A typed throw releases the lock normally and does
not poison it.

Independently owned results may leave the critical section:

```z
struct DocumentState {
  title: String;
}

function snapshot(in state: Mutex<DocumentState>): String {
  return state.withLock((in value): String => copy value.title);
}
```

The caller owns the snapshot after the lock is released. Stage 0 and the native
compiler also preserve owned Array, Option, Result, and ARC results, including
typed failure cleanup. This does not permit a `view` of protected storage to
escape.

The inline callback runs exactly once, so an explicit `move` closure can transfer
owned captures into protected storage:

```z
const request = Request({ path: "/notes" });
inbox.withLock(move (inout state): void => {
  state.pending.push(move request);
});
```

The caller transfers `request` to the callback, which transfers it into the
queue. If the callback returns early or throws instead, its remaining captures
are destroyed. Shared ARC identities keep their ordinary retained-sharing
semantics. This uses a stack-local callback environment, not a heap allocation;
it does not make ordinary reusable closures consuming.

## Explicit application roots with `Once<T>`

`Once<T>` publishes one application-lifetime ARC identity without adding
module initialization order:

```z
import { Once, OnceState } from "std/sync";

const application = Once<Application>();

@thread(main)
async function main(): i32 {
  if (application.state() != OnceState.empty) return 1;
  const current = new Application({ name: "Z" });
  const lifetime = application.initialize(move current);

  const same = application.get();
  return same.name == "Z" ? 0 : 1;
} // lifetime removes the root
```

`initialize` publishes once and returns a move-only lifetime guard. `get()`
retains the same identity for the caller. It traps before initialization, after
the lifetime closes, or on duplicate initialization. Construction errors happen
before publication and are handled through ordinary `try`/`attempt`.

`Once<T>` synchronizes publication and retrieval. It does not make arbitrary
fields inside `Application` safe; mutable shared state still belongs behind a
mutex or executor contract.

The payload may be a main-lifecycle class or a compiler-proven shareable class.
Main-bound payloads keep main-thread initialization and guard cleanup. Shareable
payloads—readonly graphs, including safe `Mutex<T>` fields—can initialize and
close on any registered thread. Custom cleanup needs `@thread(any) deinit`.
Their `OnceLifetime<T>` guard stays move-only but can move to another thread.
Closing the guard prevents future retrieval; existing retained handles survive.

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

For an embedded C library, this also permits worker-first runtime initialization
and shutdown without main-thread callbacks, provided no other part of the
library requires main-thread lifecycle support. `Once` remains one-shot; there
is no reset, replacement, or implicit lazy initialization.

`state(): OnceState` returns a synchronized `empty`, `initialized`, or `closed`
snapshot. It is useful for diagnostics and for mapping a framework lifecycle to
typed errors. The snapshot is not an atomic promise that a later `get()` or
`initialize()` will succeed: another thread can change the cell after the read.
The invariant-enforcing methods therefore keep their traps, and compound
synchronization belongs in a dedicated API rather than a check-then-act pair.

## Typed asynchronous channels

Use `std/channel` when ownership should move through an explicit pipeline:

```z
import { Channel, ChannelClosed, Sender } from "std/channel";

struct Job {
  document: String;
}

async function produce(sender: Sender<Job>): void throws ChannelClosed<Job> {
  const job = Job({ document: "guide.md" });
  try await sender.send(move job);
  sender.close();
}

async function main(): i32 throws ChannelClosed<Job> {
  const { sender, receiver } = Channel<Job>.bounded(8);
  const producer = task produce(move sender);
  const next = await receiver.receive();
  try await producer;

  return match (next) {
    some(job) => i32(job.document.byteLength);
    none => 0;
  };
}
```

The returned endpoints intentionally have different authority. `Sender<T>` is
shareable between producers; `Receiver<T>` is unique. A full bounded channel
suspends `send` without blocking the executor, and waiting sends take freed
slots in the order they started waiting. An empty open channel suspends
`receive`. Closing wakes waiters, drains buffered messages normally, and then
produces `Option.none`.

If closure wins a send race, `ChannelClosed<T>` preserves the unsent owner in
`error.value`. Cancellation unregisters a suspended waiter before destroying
its task frame; a cancelled waiting send destroys its message.

Native threads can opt into blocking access explicitly:

```z
const syncSender = sender.sync();
const syncReceiver = receiver.sync(); // consumes the unique async receiver

try syncSender.send(move job);
const next = syncReceiver.receive();
```

Blocked synchronous sends take freed slots in the order they started waiting,
in the same line as waiting async sends.

A synchronous callback, such as an Objective-C completion block, should not
block on a `SyncSender<T>`. To hand one value to an awaiting task, it sends
through a oneshot channel instead:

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

`OneshotSender<T>.send` never blocks. The first successful send closes the
channel, so a second send fails with `ChannelClosed<T>` holding its value.
`receive()` returns the value and then `Option.none`, or `Option.none` once
every sender is dropped without sending.

`Channel<T>.bounded(capacity)` and `Channel<T>.oneshot()` are implemented
today, and a bounded capacity must be greater than zero. `Channel<T>.unbounded()` is reserved as a distinct future
factory so storage policy never changes because an argument was omitted.

:::note[Cost model]
`thread.spawn` creates an OS thread and is much heavier than starting a task.
Main placement schedules through the platform executor. `Mutex<T>` uses native
blocking synchronization. Async channel waits suspend task frames; explicit
`SyncSender<T>` and `SyncReceiver<T>` operations block native threads.
Cross-thread shared ARC identity requires atomic
retains; thread-local ARC can avoid that cost when the compiler proves it local.

The first release-mode channel checkpoint measured the synchronous
capacity-one cross-thread path at C parity with four fixed allocations. The
current async producer allocates one task frame per send, making frame reuse a
known optimization target rather than a cost inherent to the channel ring.
See the
[full channel report](https://github.com/popaprozac/z/blob/main/benchmarks/results/checkpoint-2-channels-macos-arm64.md).
:::

:::caution[Platform coverage]
Darwin main-executor integration has received the deepest application testing.
Windows and Linux runtime adapters remain part of the portability work. The
type-level isolation model is cross-platform; UI-loop integration is necessarily
platform-specific.
:::

Runnable examples:
[thread transfer](https://github.com/popaprozac/z/blob/main/examples/async/thread-transfer.zs),
[executor placement](https://github.com/popaprozac/z/blob/main/examples/async/executor-placement.zs),
[bounded channels](https://github.com/popaprozac/z/blob/main/examples/async/channels.zs),
and [mutex state](https://github.com/popaprozac/z/blob/main/examples/language/ownership/mutex-state.zs).
