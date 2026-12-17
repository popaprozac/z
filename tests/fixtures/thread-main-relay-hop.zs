// A `@thread(main)` callee runs on thread.main however its caller got where
// it is: an unannotated async function, method, or `async scope` that a
// worker awaits runs on the worker, so its `await f()` and `task f()` hop, as
// a worker's own do.
// Each result is `onMain() * 10 + value`, so a call left on the worker prints
// its value alone.
import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

@raw(c)
function onMain(): i32 {
  extern int pthread_main_np(void);
  return pthread_main_np();
}

@thread(main)
async function create(value: i32): i32 {
  await delay(1);
  return onMain() * 10 + value;
}

@thread(main)
function stamp(value: i32): i32 {
  return onMain() * 10 + value;
}

async function dispatch(value: i32): i32 {
  return await create(value);
}

async function stamped(value: i32): i32 {
  return await stamp(value);
}

async function forward(value: i32): i32 {
  return await dispatch(value);
}

async function scoped(value: i32): i32 {
  async scope {
    const child = task create(value);
    return await child;
  }
}

class Relay {
  base: i32;

  constructor(base: i32) {
    this.base = base;
  }

  async function run(): i32 {
    return await create(this.base);
  }
}

async function main(): i32 {
  const worker = thread.spawn(async (): i32 => {
    console.log(`async ${await dispatch(1)}`);
    console.log(`sync ${await stamped(2)}`);
    console.log(`nested ${await forward(3)}`);
    const relay = new Relay(4);
    console.log(`method ${await relay.run()}`);
    console.log(`scope ${await scoped(5)}`);
    // A worker that a worker spawns hops to thread.main, not to its spawner.
    const inner = thread.spawn(async (): i32 => await create(6));
    console.log(`inner ${await inner}`);
    return 0;
  });
  const status = await worker;
  // From thread.main the same relays call their callee where they are.
  console.log(`main ${await forward(7)}`);
  return status;
}
