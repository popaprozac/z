// Closures that capture `this`, as a parameter named `this` with the method's
// receiver mode: borrowed inline callbacks that read or mutate it, `move`
// closures that copy a struct, move a `move this` struct, or retain a class
// (also past the object's other owners), nested closures, `try` in an
// expression body, `this` as an argument, a generic and a constructor
// receiver, `weak this`, `Mutex.withLock`, and `thread.spawn`.
import console from "std/console";
import { Mutex } from "std/sync";
import { thread } from "std/thread";

function each(in run: (value: i32) => void): void {
  run(1);
  run(2);
}

function sum(in run: (value: i32) => i32): i32 {
  return run(1) + run(2);
}

function describe(in label: Label): String {
  return `label ${label.text}`;
}

function grow(inout label: Label): void {
  label.text = `${label.text}+`;
}

struct Failure {
  code: i32;
}

function check(value: i32): i32 throws Failure {
  if (value < 0) throw Failure({ code: value });
  return value * 2;
}

struct Point {
  x: i32;
  y: i32;

  function scaled(): i32 {
    return sum((value: i32): i32 => value * this.x + this.y);
  }

  function shift(inout this): void {
    each((value: i32): void => {
      this.x = this.x + value;
    });
  }

  function snapshot(): () => i32 {
    return move (): i32 => this.x * 100 + this.y;
  }
}

struct Label {
  text: String;

  function shout(): String {
    let result = "";
    each((value: i32): void => {
      result = `${result}${this.text}${value} `;
    });
    return result;
  }

  function extend(inout this): void {
    each((value: i32): void => {
      this.text = `${this.text}${value}`;
    });
  }

  function viaHelpers(inout this): void {
    each((value: i32): void => {
      grow(inout this);
    });
    const shown = sum((value: i32): i32 => i32(describe(this).byteLength));
    console.log(`shown ${shown}`);
  }

  function consume(move this): () => String {
    return move (): String => `owned ${this.text}`;
  }

  function nested(): i32 {
    return sum((value: i32): i32 => sum((inner: i32): i32 => i32(this.text.byteLength) + inner + value));
  }

  function checked(): i32 throws Failure {
    const length = i32(this.text.byteLength);
    const run = (value: i32): i32 throws Failure => try check(value - length + i32(this.text.byteLength));
    return try run(3);
  }
}

class Tally {
  count: i32;
  name: String;

  function read(): i32 {
    return sum((value: i32): i32 => this.count + value);
  }

  function add(inout this, amount: i32): void {
    this.count = this.count + amount;
  }

  function addEach(inout this): void {
    each((value: i32): void => {
      this.add(value);
    });
  }

  function reporter(): () => String {
    return move (): String => `${this.name}=${this.count}`;
  }

  function adder(inout this): (amount: i32) => void {
    return move (amount: i32): void => {
      this.add(amount);
    };
  }
}

struct Holder<T> {
  value: T;

  function twice(in run: (value: T) => i32): i32 {
    return sum((n: i32): i32 => run(this.value) * n);
  }
}

function makeReporter(): () => String {
  const tally = new Tally({ count: 7, name: "temp" });
  return tally.reporter();
}

function closures(): void {
  let point = Point({ x: 3, y: 4 });
  console.log(`scaled ${point.scaled()}`);
  point.shift();
  console.log(`shifted ${point.x}`);
  const frozen = point.snapshot();
  point.x = 0;
  console.log(`frozen ${frozen()} now ${point.x}`);

  let label = Label({ text: "ab" });
  const shouted = label.shout();
  console.log(shouted);
  label.extend();
  console.log(`extended ${label.text}`);
  label.viaHelpers();
  console.log(`helped ${label.text}`);
  console.log(`nested ${label.nested()}`);
  match (attempt label.checked()) {
    success(value) => console.log(`checked ${value}`);
    failure(error) => console.log(`failed ${error.code}`);
  }
  const owned = label.consume();
  const ownedText = owned();
  console.log(ownedText);

  let tally = new Tally({ count: 1, name: "t" });
  console.log(`read ${tally.read()}`);
  tally.addEach();
  console.log(`count ${tally.count}`);
  const report = tally.reporter();
  tally.add(10);
  const reported = report();
  console.log(reported);
  const adder = tally.adder();
  adder(5);
  console.log(`added ${tally.count}`);
  const orphan = makeReporter();
  const orphanText = orphan();
  console.log(orphanText);

  const holder = Holder<i32>({ value: 6 });
  console.log(`generic ${holder.twice((value: i32): i32 => value + 1)}`);
}

class Seed {
  base: i32;
  total: i32;

  constructor(base: i32) {
    this.base = base;
    this.total = sum((value: i32): i32 => this.base + value);
  }
}

class Button {
  label: String;

  function handler(): () => void {
    const owner = weak this;
    return move (): void => {
      match (attempt owner.upgrade()) {
        success(button) => console.log(`weak ${button.label}`);
        failure(error) => console.log("gone");
      }
    };
  }
}

struct Step {
  size: i32;

  function apply(in total: Mutex<i32>): i32 {
    return total.withLock((inout state): i32 => {
      state = state + this.size;
      return state;
    });
  }
}

class Meter {
  count: i32;

  function bump(inout this, in total: Mutex<i32>): i32 {
    return total.withLock((in state): i32 => {
      this.count = this.count + state;
      return this.count;
    });
  }

  function peek(in total: Mutex<i32>): i32 {
    return total.withLock((in state): i32 => state + this.count);
  }
}

struct Point2 {
  x: i32;

  async function doubled(move this): i32 {
    const worker = thread.spawn(move (): i32 => this.x * 2);
    return await worker;
  }
}

struct Named {
  name: String;

  async function shout(move this): String {
    const worker = thread.spawn(move (): String => `${this.name}!`);
    return await worker;
  }
}

class Config {
  readonly factor: i32;
  readonly name: String;

  async function scaled(value: i32): String {
    const worker = thread.spawn(move (): String => `${this.name}:${value * this.factor}`);
    return await worker;
  }
}

function others(): void {
  const seed = new Seed(3);
  const button = new Button({ label: "ok" });
  const handle = button.handler();
  handle();
  const total = Mutex<i32>(10);
  const step = Step({ size: 3 });
  const applied = step.apply(total);
  let meter = new Meter({ count: 1 });
  const bumped = meter.bump(total);
  const peeked = meter.peek(total);
  console.log(`seed ${seed.total} lock ${applied} ${bumped} ${peeked}`);
}

async function main(): i32 {
  closures();
  others();
  const point = Point2({ x: 21 });
  const doubled = await point.doubled();
  const named = Named({ name: "zed" });
  const shouted = await named.shout();
  const config = new Config({ factor: 3, name: "cfg" });
  const scaled = await config.scaled(5);
  console.log(`spawn ${doubled} ${shouted} ${scaled}`);
  return 0;
}
