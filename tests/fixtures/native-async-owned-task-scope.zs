import console from "std/console";
import { TaskControl, TaskScope } from "std/async";
import { Mutex } from "std/sync";
import { thread } from "std/thread";
import { delay } from "std/time";

// An async function owns each `new TaskScope()` it creates: returning closes
// the scope and joins its operations, and a failure cancels them. Nothing the
// scope accepted outlives the function.

enum Failure { broken }

// Set once an operation has begun, so a caller can wait for that instead of
// for a fixed time that a loaded machine can outlast.
class Started {
  readonly value: Mutex<boolean>;
}

function begun(): Started {
  return new Started({ value: Mutex(false) });
}

function markStarted(in started: Started): void {
  started.value.withLock((inout flag): void => {
    flag = true;
  });
}

function hasStarted(in started: Started): boolean {
  return started.value.withLock((in flag): boolean => flag);
}

async function announce(value: i32, wait: u64): void {
  console.log(`operation ${value} started`);
  await delay(wait);
  console.log(`operation ${value} finished`);
}

function submit(jobs: TaskScope, value: i32, wait: u64, started: Started): boolean {
  const control: TaskControl = jobs.schedule(thread.main, async move (): void => {
    markStarted(in started);
    await announce(value, wait);
  });
  return control.accepted;
}

async function owner(): i32 {
  await delay(1);
  const jobs = new TaskScope();
  const accepted = submit(jobs, 1, 2, begun());
  console.log(`owner submitted ${accepted}`);
  return 4;
}

// An earlier `close` is the scope's boundary; the function's end finds it joined.
async function closes(): i32 {
  await delay(1);
  const jobs = new TaskScope();
  const accepted = submit(jobs, 2, 2, begun());
  await jobs.close();
  const late = submit(jobs, 3, 2, begun());
  console.log(`closes submitted ${accepted} then ${late}`);
  return 5;
}

async function failing(): i32 throws Failure {
  await delay(1);
  const jobs = new TaskScope();
  const started = begun();
  const accepted = submit(jobs, 4, 5000, started);
  // Once the operation has started, the throw cancels it. Bounded, so an
  // operation that never starts fails the test instead of hanging it.
  let waited = 0;
  while (!hasStarted(in started) && waited < 3000) {
    await delay(1);
    waited = waited + 1;
  }
  if (accepted) throw Failure.broken;
  return 6;
}

async function main(): i32 {
  const owned = await owner();
  console.log(`owner returned ${owned}`);
  const closed = await closes();
  console.log(`closes returned ${closed}`);
  const failed = attempt await failing();
  match (failed) {
    success(value) => console.log(`failing returned ${value}`);
    failure(_) => console.log("failing failed");
  }
  return 0;
}
