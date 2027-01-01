// A function on main that isn't async ends by waiting for the workers it
// started. Each of them waits for main in turn, so that wait runs what they
// ask for. Main's other work stays queued: it could change what the waiting
// code is using.
import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

@thread(main)
function show(n: i32): void {
  console.log(`shown ${n}`);
}

@thread(main)
function start(n: i32): void {
  const worker = thread.spawn(async move (): i32 => {
    await show(n);
    return n;
  });
}

// What the worker asked for starts a worker, and waits for it, in turn.
@thread(main)
function startWithin(n: i32): void {
  const worker = thread.spawn(async move (): i32 => {
    await start(n);
    await show(n + 1);
    return n;
  });
}

@thread(main)
function startNested(n: i32): void {
  const worker = thread.spawn(async move (): i32 => {
    await show(n);
    const inner = thread.spawn(async move (): i32 => {
      await delay(2);
      await show(n + 1);
      return 1;
    });
    return await inner;
  });
}

@thread(main)
async function slowly(n: i32): i32 {
  await delay(2);
  show(n);
  await delay(2);
  return n + 1;
}

@thread(main)
function startSlow(n: i32): void {
  const worker = thread.spawn(async move (): i32 => {
    const next = await slowly(n);
    await show(next);
    return next;
  });
}

@thread(main)
class Job {
  name: String;

  deinit {
    start(50);
    console.log(`${this.name} gone`);
  }
}

@thread(main)
function finish(): void {
  const job = new Job({ name: "job" });
  console.log(`${job.name} made`);
}

@thread(main)
function startMany(): void {
  let workers = Array<Task<i32>>();
  for (const n of [60, 60, 60]) {
    const worker = thread.spawn(async move (): i32 => {
      await show(n);
      return n;
    });
    workers.push(move worker);
  }
  console.log("started");
}

@thread(main)
function startLate(n: i32): void {
  const worker = thread.spawn(async move (): i32 => {
    await delay(20);
    await show(n);
    return n;
  });
}

class Page {
  items: Array<i32>;

  function clear(inout this): void {
    this.items = Array<i32>();
  }
}

@thread(main)
async function clears(page: Page): void {
  await delay(2);
  let cleared = page;
  cleared.clear();
  console.log("cleared");
}

@thread(main)
async function reads(page: Page): void {
  await delay(1);
  if (page.items.length == 0) return;
  startLate(70);
  console.log(`first ${page.items[0]}`);
}

@thread(main)
async function run(): void {
  await delay(1);
  start(10);
  startWithin(20);
  startNested(30);
  startSlow(40);
  finish();
  startMany();
}

@thread(main)
async function main(): i32 {
  await run();
  const page = new Page({ items: Array<i32>(9) });
  const other = task clears(page);
  await reads(page);
  await other;
  console.log(`left ${page.items.length}`);
  return 0;
}
