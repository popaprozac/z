import console from "std/console";
import { TaskScope } from "std/async";
import { delay } from "std/time";
import { thread } from "std/thread";

// Async closures and workers in generic code: each instance runs its own.
trait Shown {
  function shown(): String;
}

readonly class Num implements Shown {
  n: i32;
  constructor(n: i32) { this.n = n; }
  function shown(): String { return `num ${this.n}`; }
}

readonly class Txt implements Shown {
  text: String;
  constructor(text: String) { this.text = text; }
  @thread(any)
  deinit { console.log(`gone ${this.text}`); }
  function shown(): String { return `txt ${this.text}`; }
}

@thread(main)
function onMain(text: String): String {
  return `${text} on main`;
}

@thread(main)
async function laterOnMain(text: String): String {
  await delay(1);
  return `${text} later on main`;
}

async function slowly<V>(value: V): V {
  await delay(1);
  return value;
}

async function checked<V>(value: V, fail: boolean): V throws String {
  await delay(1);
  if (fail) throw "refused";
  return value;
}

struct Point { x: i32; }

async function read(in point: Point): i32 {
  await delay(1);
  return point.x;
}

async function ran(work: async () => i32): i32 {
  return await work();
}

// Closures that are one expression: one lends what it makes, one waits inside it.
async function sums<T: Shown>(value: T): i32 {
  const lent = async (): i32 => await read(Point({ x: 2 }));
  const first = await lent();
  const second = await ran(async move () => (await slowly<i32>(1)) + 1);
  return first + second;
}

async function closures<T: Shown>(value: T): String {
  const read = async move (): String => {
    await delay(1);
    return value.shown();
  };
  const same = async move (other: T): T => {
    const again = await slowly<T>(other);
    const inner = async move (): T => {
      await delay(1);
      return again;
    };
    return await inner();
  };
  const first = await read();
  const second = await read();
  const kept = await same(value);
  return `${first}, ${second}, ${kept.shown()}`;
}

async function fails<T: Shown>(value: T, fail: boolean): String {
  const check = async move (): T throws String => {
    const got = try await checked<T>(value, fail);
    return got;
  };
  const outcome = attempt await check();
  return match (move outcome) {
    success(got) => got.shown();
    failure(message) => message;
  };
}

async function workers<T: Shown>(value: T): String {
  const waiting = thread.spawn(async move (): String => {
    await delay(1);
    const word = value.shown();
    const there = await onMain(word);
    return there;
  });
  const calling = thread.spawn(async move (): String => await onMain(value.shown()));
  const starting = thread.spawn(async move (): String => {
    const word = value.shown();
    const job = task laterOnMain(word);
    return await job;
  });
  const first = await waiting;
  const second = await calling;
  const third = await starting;
  return `${first}, ${second}, ${third}`;
}

async function scheduled<T: Shown>(value: T): void {
  const tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => {
    await delay(1);
    const word = value.shown();
    console.log(`scheduled ${word}`);
  });
  await tasks.close();
}

class Box<T: Shown> {
  value: T;
  read: async () => String;

  constructor(value: T) {
    this.value = value;
    this.read = async move (): String => {
      await delay(1);
      return `made for ${value.shown()}`;
    };
  }

  async function twice(): String {
    const run = async move (): String => {
      await delay(1);
      const got = await slowly<T>(this.value);
      return got.shown();
    };
    const first = await run();
    const second = await run();
    return `${first} and ${second}`;
  }

  static async function of(value: T): String {
    const run = async move (): String => {
      await delay(1);
      return `of ${value.shown()}`;
    };
    return await run();
  }
}

struct Pair<T: Shown> {
  value: T;
  n: i32;

  async function told(move this): String {
    const run = async move (): String => {
      await delay(1);
      return `${this.value.shown()} ${this.n}`;
    };
    return await run();
  }
}

async function show<T: Shown>(value: T): void {
  const kept = await closures<T>(value);
  console.log(kept);
  const passed = await fails<T>(value, false);
  const refused = await fails<T>(value, true);
  console.log(`${passed}, ${refused}`);
  const worked = await workers<T>(value);
  console.log(worked);
  await scheduled<T>(value);
  const box = new Box<T>(value);
  const made = await box.read();
  const twice = await box.twice();
  const held = await Box<T>.of(value);
  console.log(`${made}, ${twice}, ${held}`);
  const sum = await sums<T>(value);
  console.log(`sum ${sum}`);
  const pair = Pair<T>({ value, n: 4 });
  const told = await pair.told();
  console.log(told);
}

async function main(): i32 {
  await show<Num>(new Num(1));
  await show<Txt>(new Txt("two"));
  console.log("done");
  return 0;
}
