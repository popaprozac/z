// From a worker, `await f()` and `task f()` run a `@thread(main)` function on
// thread.main: the callee decides where it runs. Each result is
// `onMain() * 10 + value`, so a call that stays on the worker loses its 10.
// Arguments are evaluated on the worker first.
import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

@raw(c)
function onMain(): i32 {
  extern int pthread_main_np(void);
  return pthread_main_np();
}

@thread(main)
function publish(value: i32): i32 {
  return onMain() * 10 + value;
}

@thread(main)
async function create(value: i32): i32 {
  await delay(1);
  return onMain() * 10 + value;
}

async function dispatch(value: i32): i32 {
  return await create(value);
}

async function main(): i32 {
  const worker = thread.spawn(async (): i32 => {
    await delay(1);
    const published = await publish(onMain() + 1);
    const direct = await create(2);
    const dispatched = await dispatch(3);
    async scope {
      const child = task create(4);
      const tasked = await child;
      return published * 1000000 + direct * 10000 + dispatched * 100 + tasked;
    }
  });
  const result = await worker;
  console.log(`result ${result}`);
  return 0;
}
