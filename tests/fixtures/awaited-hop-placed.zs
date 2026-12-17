// awaited-hop.zs written as placed calls: `await on thread.main f()` names
// the thread the callee already declares.
import { delay } from "std/time";
import { thread } from "std/thread";

@thread(main)
class Counter {
  value: i32;

  constructor(value: i32) {
    this.value = value;
  }

  static function seed(): i32 {
    return 40;
  }
}

@thread(main)
function publish(value: i32): i32 {
  const counter = new Counter(value);
  return counter.value + 2;
}

@thread(main)
async function confirm(value: i32): i32 {
  await delay(1);
  return value;
}

async function relay(value: i32): i32 {
  return await confirm(value);
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): i32 => {
    const seed = await Counter.seed();
    const published = await publish(seed);
    const confirmed = await relay(published);
    async scope {
      const child = task confirm(confirmed);
      return await child;
    }
  });
  const result = await worker;
  return result == 42 ? 0 : 1;
}
