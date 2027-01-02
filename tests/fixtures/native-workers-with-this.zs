import console from "std/console";
import { Mutex } from "std/sync";
import { thread } from "std/thread";
import { delay } from "std/time";

// Workers that use `this`, from a method, from a constructor and from an async
// closure that uses it too: each reads the object it was started from.
async function slowly(value: i32): i32 {
  await delay(1);
  return value;
}

@thread(main)
async function onMain(value: i32): i32 {
  await delay(1);
  return value + 1;
}

readonly class Row {
  id: i32;
  name: String;

  constructor(id: i32) {
    this.id = id;
    this.name = `row ${id}`;
    const started = thread.spawn(async move (): i32 => {
      await delay(1);
      return this.id;
    });
  }

  function doubled(): i32 {
    return this.id * 2;
  }

  @thread(main)
  function shown(): i32 {
    return this.id + 100;
  }

  async function plain(): i32 {
    const expression = thread.spawn(move (): i32 => this.id * 2);
    const block = thread.spawn(move (): i32 => {
      const read = move (): i32 => this.doubled();
      return read() + this.id;
    });
    const awaited = thread.spawn(async move (): i32 => await slowly(this.id));
    const first = await expression;
    const second = await block;
    const third = await awaited;
    return first + second + third;
  }

  async function waiting(): i32 {
    const worker = thread.spawn(async move (): i32 => {
      await delay(1);
      const again = async move (): i32 => {
        await delay(1);
        return this.id;
      };
      const first = await again();
      const inner = thread.spawn(async move (): i32 => {
        await delay(1);
        return this.doubled();
      });
      const second = await inner;
      return first + second + this.id;
    });
    return await worker;
  }

  // A worker reaches the main thread and comes back.
  async function onBoth(): i32 {
    const worker = thread.spawn(async move (): i32 => {
      const shown = await this.shown();
      const later = task onMain(this.id);
      const next = await later;
      return shown + next + this.id;
    });
    const expression = thread.spawn(async move (): i32 => (await this.shown()) + this.id);
    const first = await worker;
    const second = await expression;
    return first + second;
  }

  async function fromClosure(): String {
    const total = Mutex<i32>(1);
    const run = async move (): i32 => {
      const worker = thread.spawn(async move (): i32 => {
        await delay(1);
        return this.id;
      });
      const simple = thread.spawn(move (): i32 => this.doubled());
      const first = await worker;
      const second = await simple;
      total.withLock((inout value: i32): void => { value = value + this.id; });
      return first + second + total.withLock((in value: i32): i32 => value);
    };
    const sum = await run();
    return `${this.name}: ${sum}`;
  }
}

struct Point {
  x: i32;
  name: String;

  async function label(move this): String {
    const worker = thread.spawn(async move (): String => {
      await delay(1);
      return `${this.name} ${this.x}`;
    });
    return await worker;
  }
}

async function main(): i32 {
  const row = new Row(3);
  const plain = await row.plain();
  console.log(plain);
  const waiting = await row.waiting();
  console.log(waiting);
  const both = await row.onBoth();
  console.log(both);
  const closure = await row.fromClosure();
  console.log(closure);
  const point = Point({ x: 4, name: `point${1}` });
  const label = await (move point).label();
  console.log(label);
  return 0;
}
