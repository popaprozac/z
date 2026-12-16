// `main` waits for an async function and an async method whose workers hop
// back to thread.main. The wait keeps main's executor running, so the hops
// run instead of waiting forever.
import { thread } from "std/thread";

@thread(main)
function publish(value: usize): usize {
  return value + 1;
}

@thread(main)
async function pair(): usize {
  const worker = thread.spawn(async (): usize => {
    const one = await publish(1);
    const other = await publish(2);
    return one + other;
  });
  return await worker;
}

class Counter {
  readonly base: usize;

  constructor(base: usize) {
    this.base = base;
  }

  @thread(main)
  async function count(): usize {
    const base = this.base;
    const worker = thread.spawn(async move (): usize => {
      return await publish(base);
    });
    return await worker;
  }
}

@thread(main)
async function main(): i32 {
  const both = await pair();
  const counter = new Counter(10);
  const counted = await counter.count();
  return both == 5 && counted == 11 ? 0 : 1;
}
