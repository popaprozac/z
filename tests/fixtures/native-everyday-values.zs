import { Map } from "std/collections";
import console from "std/console";
import { Mutex } from "std/sync";
import { thread } from "std/thread";
import { delay } from "std/time";

// Values in the places programs put them: a call's result used where it is
// made, a function a call returns, a name a match reuses, and `return f();`
// where `f` gives nothing.

enum Level {
  low,
  high,
  custom i32,
}

type Grade = Level;
type Names = Array<String>;
type Maybe = Option<i32>;

struct Row {
  name: String;
}

struct Pair {
  both: i32[2];
}

struct Box<T> {
  value: T;

  static function make(value: T): Box<T> {
    return Box<T>({ value });
  }
}

class Tracked {
  id: i32;

  constructor(id: i32) {
    this.id = id;
  }

  deinit {
    console.log(`released ${this.id}`);
  }
}

function pair(): i32[2] {
  return [1, 2];
}

function wrapped(): Pair {
  return Pair({ both: [3, 4] });
}

function words(): String[2] {
  return ["one", "a word that is long enough to be owned"];
}

function counts(): Array<i32> {
  return Array<i32>(5, 6);
}

async function later(): i32[2] {
  await delay(1);
  return [7, 8];
}

function say(in text: String): void {
  console.log(`said ${text}`);
}

function maker(prefix: String): () => String {
  return move (): String => `${prefix} made`;
}

function adder(by: i32): (value: i32) => i32 {
  return move (value: i32): i32 => value + by;
}

function trackedReader(id: i32): () => i32 {
  const tracked = new Tracked(id);
  return move (): i32 => tracked.id;
}

function total(values: Slice<i32>): i32 {
  let sum: i32 = 0;
  for (const value of values) {
    sum = sum + value;
  }
  return sum;
}

function lentTotal(in values: Slice<i32>): i32 {
  return total(values);
}

function named(in rows: Map<String, i32>, in name: String): String {
  const index = match (rows.get(name)) {
    some(index) => index;
    none => {
      return "nobody";
    }
  };
  return `${name} ${index}`;
}

function firstOver(in values: Array<Maybe>, limit: i32): i32 {
  let index: usize = 0;
  let found: i32 = 0;
  while (index < values.length) {
    const value = match (values[index]) {
      some(value) => value;
      none => {
        index = index + 1;
        continue;
      }
    };
    index = index + 1;
    if (value > limit) {
      found = value;
      break;
    }
  }
  return found;
}

function untilNone(in values: Array<Maybe>): i32 {
  let sum: i32 = 0;
  let index: usize = 0;
  while (true) {
    const value = match (values[index]) {
      some(value) => value;
      none => break;
    };
    sum = sum + value;
    index = index + 1;
  }
  return sum;
}

function check(value: i32): void throws String {
  if (value == 1) return say("checked");
  throw "not one";
}

function choose(value: i32): void throws String {
  return value == 1 ? say("yes") : say("no");
}

async function checkLater(value: i32): void throws String {
  await delay(1);
  if (value == 1) return say("checked later");
  throw "not one, later";
}

function report(work: () => void throws String): void {
  match (attempt work()) {
    success => say("ok");
    failure(error) => console.log(error);
  }
}

// A lock that only an Option holds, and a throwing call after `?.`.
class Holder {
  held: Option<Mutex<i32>>;
}

class Measured {
  name: String;

  function size(): usize throws String {
    if (this.name.byteLength > 9) throw copy this.name;
    return this.name.byteLength;
  }
}

class Shown {
  first: Option<Measured>;
}

function measure(in shown: Shown): usize throws String {
  return try shown.first?.size() ?? 0;
}

function sayMeasured(in shown: Shown): void {
  match (attempt measure(in shown)) {
    success(size) => console.log(`measured ${size}`);
    failure(error) => console.log(`refused ${error}`);
  }
}

async function main(): i32 {
  const [a, b] = pair();
  const [c, d] = wrapped().both;
  const [e, f] = counts();
  const [g, h] = await later();
  console.log(`${a} ${b} ${c} ${d} ${e} ${f} ${g} ${h}`);
  const second = pair()[1] + wrapped().both[0];
  const length = words()[1].byteLength;
  console.log(`${second} ${length}`);

  const text = maker("a text long enough to be owned")();
  const sum = adder(3)(4);
  const id = trackedReader(9)();
  const now = ((value: i32): i32 => value * 2)(21);
  console.log(`${text} ${sum} ${id} ${now}`);

  let makers = Map<String, () => i32>();
  makers.set("two", (): i32 => 2);
  const start: i32 = 40;
  makers.set("more", move (): i32 => start + 1);
  const found = makers.get("more");
  const more = match (in found) {
    some(run) => run();
    none => 0;
  };
  console.log(`${makers.length} ${more}`);

  let rows = Map<String, i32>();
  rows.set("ann", 1);
  const known = named(rows, "ann");
  const unknown = named(rows, "bob");
  console.log(`${known} ${unknown}`);

  const maybes = Array<Maybe>(Option.some(1), Option.some(5), Option.none, Option.some(9));
  const over = firstOver(maybes, 5);
  const before = untilNone(maybes);
  console.log(`${over} ${before}`);

  const grade: Grade = Grade.custom(4);
  const shown = match (in grade) {
    low => "low";
    high => "high";
    custom(points) => `${points} points`;
  };
  const high = Grade.high;
  const top = match (in high) {
    high => "top";
    low => "low";
    custom(_) => "custom";
  };
  const names: Names = Array<String>("x", "y");
  for (const name of names) {
    console.log(name);
  }
  const box = Box<i32>.make(8);
  console.log(`${shown} ${top} ${box.value}`);

  const short = Row({ name: "a" });
  const long = Row({ name: "a longer name than the other" });
  const either = short.name.byteLength > 1 ? view short : view long;
  console.log(either.name);

  const values = Array<i32>(1, 2, 3);
  const lent = lentTotal(values) + lentTotal(in values);
  const kept = move (): i32 => total(values);
  const again = kept();
  console.log(`${lent} ${again}`);

  report((): void throws String => try check(1));
  report((): void throws String => {
    return try check(2);
  });
  report((): void throws String => {
    return try choose(3);
  });
  report((): void throws String => {
    return say("nothing thrown");
  });
  match (attempt await checkLater(1)) {
    success => say("ok");
    failure(error) => console.log(error);
  }
  match (attempt await checkLater(2)) {
    success => say("ok");
    failure(error) => console.log(error);
  }
  const worker = thread.spawn(move (): void throws String => {
    return say("from a worker");
  });
  match (attempt await worker) {
    success => say("joined");
    failure(error) => console.log(error);
  }
  const holder = new Holder({ held: Option.some(Mutex<i32>(3)) });
  match (in holder.held) {
    some(_) => console.log("held");
    none => console.log("empty");
  }
  const near = new Shown({ first: Option.some(new Measured({ name: "abc" })) });
  const far = new Shown({ first: Option.some(new Measured({ name: "a long name" })) });
  const bare = new Shown({ first: Option.none });
  sayMeasured(in near);
  sayMeasured(in far);
  sayMeasured(in bare);
  return 0;
}
