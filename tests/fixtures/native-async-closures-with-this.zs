import console from "std/console";
import { delay } from "std/time";

// Async closures that use `this`: each keeps the class it is made in alive,
// and a struct's closure keeps the struct it captured.
async function slowly(value: i32): i32 {
  await delay(1);
  return value;
}

async function twice(run: async () => i32): i32 {
  const first = await run();
  const second = await run();
  return first + second;
}

function now(read: () => i32): i32 {
  return read();
}

class Counter {
  label: String;
  count: i32;

  constructor(label: String) {
    this.label = label;
    this.count = 0;
  }

  deinit {
    console.log(`gone ${this.label}`);
  }

  function add(inout this, amount: i32): void {
    this.count = this.count + amount;
  }

  function total(): i32 {
    return this.count;
  }

  async function read(): i32 {
    const run = async move (): i32 => {
      await delay(1);
      const before = await slowly(this.count);
      return before + this.total();
    };
    return await run();
  }

  async function write(inout this): i32 {
    const bump = async move (amount: i32): void => {
      await delay(1);
      this.add(amount);
      await delay(1);
      this.count = this.count + 1;
    };
    await bump(2);
    await bump(3);
    return this.count;
  }

  // The closures inside the block read the same object.
  async function nested(inout this): i32 {
    const run = async move (): i32 => {
      const change = move (): void => { this.add(10); };
      await delay(1);
      change();
      const again = async move (): i32 => {
        await delay(1);
        this.add(100);
        return this.count;
      };
      const made = await again();
      const read = move (): i32 => now(move (): i32 => {
        const held = this.count;
        return held;
      });
      return made + read();
    };
    return await run();
  }

  async function fails(): i32 {
    const run = async move (): i32 throws String => {
      await delay(1);
      if (this.count > 0) throw `${this.label} has ${this.count}`;
      return this.count;
    };
    return match (attempt await run()) {
      success(value) => value;
      failure(error) => {
        console.log(error);
        select -1;
      }
    };
  }

  // The closure outlives the caller's reference.
  function reader(): async () => i32 {
    return async move (): i32 => {
      await delay(1);
      return this.count;
    };
  }

  function lender(): async () => i32 {
    return async move (): i32 => await held(this);
  }
}

async function held(in counter: Counter): i32 {
  await delay(1);
  return counter.count;
}

struct Point {
  x: i32;
  y: i32;

  function sum(): i32 {
    return this.x + this.y;
  }

  function later(): async () => i32 {
    return async move (): i32 => {
      await delay(1);
      const read = move (): i32 => this.x;
      return this.sum() * 10 + read();
    };
  }

  function lent(): async () => i32 {
    return async move (): i32 => await measured(this);
  }
}

async function measured(in point: Point): i32 {
  await delay(1);
  return point.x * point.y;
}

struct Named {
  name: String;

  function greeting(move this): async () => String {
    return async move (): String => {
      await delay(1);
      const greeted = `hello ${this.name}`;
      await delay(1);
      return `${greeted}, ${this.name}`;
    };
  }
}

function readerOf(label: String): async () => i32 {
  let counter = new Counter(label);
  counter.add(7);
  return counter.reader();
}

async function main(): i32 {
  let counter = new Counter("first");
  const written = await counter.write();
  console.log(written);
  const nested = await counter.nested();
  console.log(nested);
  const read = await counter.read();
  console.log(read);
  const failed = await counter.fails();
  console.log(failed);
  const lent = await twice(counter.lender());
  console.log(lent);

  const outlives = readerOf("second");
  const kept = await twice(outlives);
  console.log(kept);

  const point = Point({ x: 3, y: 4 });
  const later = await twice(point.later());
  console.log(later);
  const area = await twice(point.lent());
  console.log(area);

  const named = Named({ name: `n${1}` });
  const greeting = (move named).greeting();
  const once = await greeting();
  const again = await greeting();
  console.log(once);
  console.log(again);
  return 0;
}
