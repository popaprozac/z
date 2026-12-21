import console from "std/console";
import { TaskScope } from "std/async";
import { thread } from "std/thread";
import { delay } from "std/time";

// A program that awaits work on thread.main runs one executor on the main
// thread: a scope made there outside an async function shares it, so
// waiting for that scope also runs work other threads post to main. Native
// only: Stage 0 makes a TaskScope only in an async function.

// Test pacing: a plain blocking sleep, so a hop is queued while main is busy.
@raw(c)
function sleepMs(ms: i32): void {
#if defined(_WIN32)
  Sleep((DWORD)ms);
#else
  struct timespec pause = { ms / 1000, (long)(ms % 1000) * 1000000L };
  nanosleep(&pause, NULL);
#endif
}

// Test pacing: each worker marks its slot once its thread runs; a hopping
// worker marks it just before its hop. Cancelling a worker before its thread
// starts skips it, so a drop that must wait for a worker, or find its hop
// queued, first waits for the mark instead of guessing with a sleep.
@raw(c)
function workerStarted(slot: i32, mark: i32): i32 {
  static int started[3];
  if (mark) __atomic_store_n(&started[slot], 1, __ATOMIC_SEQ_CST);
  return __atomic_load_n(&started[slot], __ATOMIC_SEQ_CST);
}

function waitForWorker(slot: i32): void {
  let waited = 0;
  while (workerStarted(slot, 0) == 0 && waited < 10000) {
    sleepMs(1);
    waited = waited + 1;
  }
}

@thread(main)
function hello(): void {
  console.log("worker hopped to main");
}

async function hopToMain(slot: i32): i32 {
  sleepMs(30);
  workerStarted(slot, 1);
  await hello();
  return 7;
}

// The worker's hop to main is queued when main drops the scope. The drop
// cancels the job, which waits for the worker, whose hop must run on main.
@thread(main)
function dropWithQueuedHop(): void {
  const tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => {
    const worker = thread.spawn(async move (): i32 => await hopToMain(0));
    const value = await worker;
    console.log(`worker job got ${value}`);
  });
  waitForWorker(0);
  sleepMs(150);
  console.log("dropping with a hop queued");
}

@thread(main)
class Holder {
  tasks: TaskScope;
  constructor() { this.tasks = new TaskScope(); }
}

// The short job holds the holder's last reference, so finishing it drops
// the scope from inside main-thread work: the long job is cancelled without
// waiting, and unwinds on main.
@thread(main)
function dropFromOwnJob(): void {
  const holder = new Holder();
  holder.tasks.schedule(thread.main, async move (): void => {
    await delay(120000);
    console.log("long job finished");
  });
  holder.tasks.schedule(thread.main, async move (): void => {
    const worker = thread.spawn(async move (): i32 => await hopToMain(1));
    const value = await worker;
    const late = holder.tasks.schedule(thread.main, (): void => console.log("late job ran"));
    if (late.accepted) console.log(`short job got ${value}`);
  });
}

function main(): i32 {
  dropWithQueuedHop();
  console.log("dropped");
  dropFromOwnJob();
  // Dropping this scope waits for a worker that ignores cancellation once it
  // runs, which keeps main's executor running while the short job finishes.
  const waiter = new TaskScope();
  waiter.schedule(thread.main, async move (): void => {
    const worker = thread.spawn((): i32 => {
      workerStarted(2, 1);
      sleepMs(400);
      return 1;
    });
    const value = await worker;
    console.log(`waiter got ${value}`);
  });
  // Cancelling a worker before its thread starts skips it: let it start.
  waitForWorker(2);
  console.log("dropping the waiter");
  return 0;
}
