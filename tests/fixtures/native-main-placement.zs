import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

struct Counter {
  value: i32;
}

@thread(main)
function readStatus(value: i32): i32 {
  console.log(`read ${value}`);
  return value;
}

@thread(main)
async function loadStatus(value: i32): i32 {
  console.log(`load ${value}`);
  await delay(1);
  console.log(`loaded ${value}`);
  return value;
}

class Service {
  @thread(main)
  async function fetch(value: i32): i32 {
    await delay(1);
    return value + 1;
  }
}

@thread(main)
function show(in text: String, count: i32): void {
  console.log(`${text} ${count}`);
}

@thread(main)
function addFirst(inout counter: Counter, values: Array<i32>): i32 {
  counter.value = counter.value + values[0];
  return counter.value * 2;
}

// `main` runs on the main executor, so calls to @thread(main) functions run
// where they are, interleaved with main's own tasks as in Stage 0.
async function main(): i32 {
  const hopped = readStatus(20);
  const placedTask = task loadStatus(21);
  console.log("spawned");
  const awaited = await loadStatus(30);
  const placed = await placedTask;
  const service = new Service({});
  const fetched = await service.fetch(40);

  let counter = Counter({ value: 1 });
  let values = Array<i32>();
  values.push(5);
  const captured = addFirst(inout counter, move values);

  const status = "placed status";
  const count = 3;
  show(status, count);

  console.log(`total ${hopped + placed + awaited + fetched} captured ${captured} counter ${counter.value}`);
  return 0;
}
