import console from "std/console";
import { TaskControl, TaskScope } from "std/async";
import { thread } from "std/thread";
import { delay } from "std/time";

// Worker threads cancel operations that a TaskScope runs on main while main
// finishes and frees others: through a TaskControl, and by dropping the
// scope's last reference. Built with sanitizers, this checks that no thread
// touches an operation another thread may be freeing. Native only.

// Slot 0 counts parked operations that started, slot 1 those that unwound.
@raw(c)
function tally(slot: i32, add: i32): i32 {
  static int counts[2];
  return __atomic_add_fetch(&counts[slot], add, __ATOMIC_ACQ_REL);
}

@raw(c)
function pause(): void {
  struct timespec wait = { 0, 100000L };
  nanosleep(&wait, NULL);
}

struct Unwind {
  deinit { tally(1, 1); }
}

// Runs until something cancels it.
function park(tasks: TaskScope): TaskControl {
  return tasks.schedule(thread.main, async (): void => {
    const unwind = Unwind();
    tally(0, 1);
    await delay(60000);
    console.log("a parked operation resumed");
  });
}

// Main runs the quick operations to their end while a worker asks to cancel
// them. The parked operations are still live, so only those requests are
// sure to count.
@thread(main)
async function cancelFromWorker(tasks: TaskScope): i32 {
  let quick = Array<TaskControl>();
  let parked = Array<TaskControl>();
  let index = 0;
  while (index < 50) {
    quick.push(tasks.schedule(thread.main, (): void => {}));
    parked.push(park(tasks));
    index = index + 1;
  }
  const worker = thread.spawn(move (): i32 => {
    let requested = 0;
    let index: usize = 0;
    while (index < parked.length) {
      quick[index].requestCancel();
      if (parked[index].requestCancel()) requested = requested + 1;
      index = index + 1;
    }
    return requested;
  });
  return await worker;
}

// Once the parked operations run on main, the worker queues quick ones and
// drops the scope's last reference while main runs them to their end. The
// parked operations are cancelled without waiting and unwind on main.
@thread(main)
function handOff(parkedBefore: i32): Task<i32> {
  const tasks = new TaskScope();
  let index = 0;
  while (index < 4) {
    park(tasks);
    index = index + 1;
  }
  return thread.spawn(move (): i32 => {
    while (tally(0, 0) < parkedBefore + 4) {
      pause();
    }
    let quick = 0;
    while (quick < 100) {
      tasks.schedule(thread.main, (): void => {});
      quick = quick + 1;
    }
    return quick;
  });
}

// Every parked operation that started has unwound.
@thread(main)
async function settle(): void {
  while (tally(1, 0) < tally(0, 0)) {
    await delay(1);
  }
}

@thread(main)
async function main(): i32 {
  const tasks = new TaskScope();
  const requested = await cancelFromWorker(tasks);
  await tasks.close();
  console.log(`requested ${requested}`);
  const before = tally(1, 0);
  const worker = handOff(tally(0, 0));
  const queued = await worker;
  await settle();
  console.log(`queued ${queued}, unwound ${tally(1, 0) - before}`);
  return 0;
}
