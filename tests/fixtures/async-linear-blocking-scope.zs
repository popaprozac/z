import { TaskScope } from "std/async";
import { thread } from "std/thread";
import { delay } from "std/time";

// A helper makes a scope while a synchronous caller waits for `hand`. The
// harness in native-async-linear-tail.test.ts calls that waiting entry from
// another thread, where the wait runs on an executor of its own.
@raw(c)
function tally(add: i32): i32 {
  static int count;
  return __atomic_add_fetch(&count, add, __ATOMIC_ACQ_REL);
}

function make(): TaskScope {
  return new TaskScope();
}

async function hand(): TaskScope {
  const tasks = make();
  tasks.schedule(thread.main, async (): void => {
    await delay(5);
    tally(1);
  });
  // Suspending makes the wait run on an executor rather than inline.
  await delay(1);
  return tasks;
}

async function main(): i32 {
  const tasks = await hand();
  await tasks.close();
  return tally(0) - 1;
}
