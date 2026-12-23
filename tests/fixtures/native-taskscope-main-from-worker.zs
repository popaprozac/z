// Work a TaskScope schedules on thread.main runs on main wherever the scope
// was made. A scope that an unannotated async function makes while a worker
// awaits it belongs to the worker's executor; its jobs still run on main, and
// closing or cancelling the scope joins them from the worker.
// Each job prints onMain(), so a job left on the worker prints 0.
import console from "std/console";
import { TaskScope } from "std/async";
import { thread } from "std/thread";
import { delay } from "std/time";

@raw(c)
function onMain(): i32 {
  extern int pthread_main_np(void);
  return pthread_main_np();
}

// Counts jobs that reached main, so the worker cancels a job only once it runs.
@raw(c)
function started(add: i32): i32 {
  static int count = 0;
  return __atomic_add_fetch(&count, add, __ATOMIC_ACQ_REL);
}

struct Pending {
  deinit { console.log(`pending job released on main ${onMain()}`); }
}

// Close waits for a job that suspends on main.
async function relay(): i32 {
  const updates = new TaskScope();
  updates.schedule(thread.main, async move (): void => {
    await delay(5);
    console.log(`async job on main ${onMain()}`);
  });
  await updates.close();
  console.log("closed after the async job");
  return 1;
}

async function syncRelay(): i32 {
  const updates = new TaskScope();
  updates.schedule(thread.main, move (): void => {
    console.log(`sync job on main ${onMain()}`);
  });
  await updates.close();
  return 2;
}

async function nested(): i32 {
  return await relay();
}

async function cancelled(): i32 {
  const updates = new TaskScope();
  updates.schedule(thread.main, async move (): void => {
    const pending = Pending();
    const count = started(1);
    console.log(`pending job ${count} started on main ${onMain()}`);
    await delay(60000);
    console.log("cancelled job resumed");
  });
  while (started(0) < 1) {
    await delay(1);
  }
  await updates.cancel();
  console.log("cancelled while pending");
  return 3;
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): i32 => {
    console.log(`relay ${await relay()}`);
    console.log(`sync ${await syncRelay()}`);
    console.log(`nested ${await nested()}`);
    console.log(`cancelled ${await cancelled()}`);
    return 0;
  });
  return await worker;
}
