// A name declared again in a function that waits, a generator, or an async
// closure is a variable of its own.
import console from "std/console";
import { AsyncGenerator, Generator } from "std/iteration";
import { TaskControl, TaskScope } from "std/async";
import { thread } from "std/thread";
import { delay } from "std/time";

struct Lease {
  id: i32;

  deinit {
    console.log(`released ${this.id}`);
  }
}

struct Pair {
  left: i32;
  right: i32;
}

enum Reading {
  small i32,
  large i32,
}

trait Loader {
  async function load(move this, key: i32): i32;
}

struct Disk implements Loader {
  async function load(move this, key: i32): i32 {
    if (key > 0) {
      const value = await twice(key);
      return value;
    }
    const value = await twice(50);
    return value;
  }
}

async function twice(value: i32): i32 {
  await delay(1);
  return value * 2;
}

async function branches(flag: boolean): i32 {
  if (flag) {
    const note = await twice(1);
    return note;
  } else {
    const note = await twice(5);
    console.log(`else ${note}`);
  }
  const note = await twice(2);
  return note;
}

// Each owner is released once, at the end of its own block.
async function leases(both: boolean): void {
  if (both) {
    const lease = Lease({ id: 1 });
    await delay(1);
    console.log(`holding ${lease.id}`);
  }
  const lease = Lease({ id: 2 });
  await delay(1);
  console.log(`holding ${lease.id}`);
}

async function loops(): i32 {
  let total: i32 = 0;
  for (const step of [1, 2]) {
    const note = step * 10;
    await delay(1);
    total = total + note;
  }
  for (const step of [3, 4]) {
    const note = step;
    await delay(1);
    total = total + note;
  }
  const note = 100;
  return total + note;
}

async function patterns(first: Reading, second: Reading): i32 {
  let total: i32 = 0;
  match (first) {
    small(value) => {
      await delay(1);
      total = total + value;
    }
    large(value) => {
      await delay(1);
      total = total + value * 100;
    }
  }
  match (second) {
    small(value) => {
      await delay(1);
      total = total + value;
    }
    large(value) => {
      await delay(1);
      total = total + value * 100;
    }
  }
  const value = total + 1;
  return value;
}

async function fields(flag: boolean): i32 {
  if (flag) {
    const { left, right } = Pair({ left: 1, right: 2 });
    await delay(1);
    console.log(`pair ${left} ${right}`);
  }
  const { left, right } = Pair({ left: 3, right: 4 });
  await delay(1);
  const both = Pair({ left, right });
  return both.left * 10 + both.right;
}

function steps(): Generator<i32> {
  for (const item of [1, 2]) {
    const next = item * 10;
    yield next;
  }
  const next = 7;
  yield next;
}

async function stream(): AsyncGenerator<i32> {
  for (const item of [1, 2]) {
    const next = await twice(item);
    yield next;
  }
  const next = await twice(20);
  yield next;
}

async function streams(): i32 {
  let total: i32 = 0;
  for await (const value of stream()) {
    total = total + value;
  }
  for await (const value of stream()) {
    total = total + value * 100;
  }
  return total;
}

async function scopes(): i32 {
  const first = async scope {
    const pending = task twice(1);
    select await pending;
  };
  const second = async scope {
    const pending = task twice(2);
    select await pending;
  };
  return first * 10 + second;
}

async function chosen<T>(flag: boolean, first: T, second: T): T {
  if (flag) {
    const item = first;
    await delay(1);
    return item;
  }
  const item = second;
  await delay(1);
  return item;
}

// The worker uses the second `word`.
async function captured(flag: boolean): i32 {
  if (flag) {
    const word = "first";
    await delay(1);
    console.log(word);
  }
  const word = "second";
  const worker = thread.spawn(async move (): i32 => {
    await delay(1);
    console.log(word);
    return 3;
  });
  return await worker;
}

// A closure's own locals, beside those of the function around it.
async function closures(): i32 {
  const note = 5;
  const run = async (input: i32): i32 => {
    if (input > 0) {
      const inner = await twice(input);
      return inner;
    }
    const inner = 9;
    await delay(1);
    return inner;
  };
  const inner = await run(4);
  const last = await run(0);
  return inner * 100 + last * 10 + note;
}

@thread(main)
function begin(tasks: TaskScope, flag: boolean): TaskControl {
  return tasks.schedule(thread.main, async move (): void => {
    await delay(1);
    if (flag) {
      const note = 1;
      console.log(`scheduled ${note}`);
    } else {
      const note = 2;
      console.log(`scheduled ${note}`);
    }
  });
}

@thread(main)
async function main(): i32 {
  console.log(`branches ${await branches(true)} ${await branches(false)}`);
  await leases(true);
  console.log(`loops ${await loops()}`);
  console.log(`patterns ${await patterns(Reading.small(2), Reading.large(3))}`);
  console.log(`fields ${await fields(true)}`);
  let total: i32 = 0;
  for (const value of steps()) {
    total = total + value;
  }
  console.log(`steps ${total}`);
  console.log(`streams ${await streams()}`);
  console.log(`scopes ${await scopes()}`);
  console.log(`chosen ${await chosen(true, 1, 2)} ${await chosen(false, 1, 2)}`);
  console.log(`captured ${await captured(true)}`);
  console.log(`closures ${await closures()}`);
  const loader: Loader = Disk({});
  console.log(`load ${await loader.load(3)}`);
  const other: Loader = Disk({});
  console.log(`load ${await other.load(0)}`);
  const tasks = new TaskScope();
  begin(tasks, true);
  begin(tasks, false);
  await tasks.close();
  return 0;
}
