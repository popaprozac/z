// awaited-hop.zs written as placed calls, which only Stage 0 still reads:
// `await on thread.main f()` names the thread the callee already declares.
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
  return await on thread.main confirm(value);
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): i32 => {
    const seed = await on thread.main Counter.seed();
    const published = await on thread.main publish(seed);
    const confirmed = await relay(published);
    async scope {
      const child = task on thread.main confirm(confirmed);
      return await child;
    }
  });
  const result = await worker;
  return result == 42 ? 0 : 1;
}
