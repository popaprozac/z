import console from "std/console";
import { Mutex } from "std/sync";
import { thread } from "std/thread";

// Giving a captured variable or an `inout` parameter another value inside a
// closure changes it and releases the value it had, also in a body that
// withLock or thread.spawn runs.
class Count {
  value: i32;
  deinit { console.log(`released ${this.value}`); }
}

function locked(): void {
  let total = 0;
  let held = new Count({ value: 1 });
  let text = `a${total}`;
  let items = Array<i32>(1, 2);
  const step = Mutex<i32>(5);
  const seen = step.withLock((inout by): i32 => {
    total = total + by;
    held = new Count({ value: held.value + by });
    text = `${text}b`;
    items = Array<i32>(by, by, by);
    items.push(by);
    by = by + 1;
    return total;
  });
  console.log(`locked ${seen} ${total} ${held.value} ${text} ${items.length}`);
  step.withLock((inout by): void => items.push(by));
  console.log(`pushed ${items.length} ${items[4]}`);
}

// A closure inside the lock changes the variable outside both.
function through(): void {
  let held = new Count({ value: 20 });
  const step = Mutex<i32>(1);
  step.withLock((inout by): void => {
    const next = (): void => { held = new Count({ value: held.value + by }); };
    next();
    next();
  });
  console.log(`through ${held.value}`);
}

// A move closure changes its own copy, and may move it out first.
function owned(): void {
  let text = `x${1}`;
  let held = new Count({ value: 30 });
  const kept = held;
  const step = Mutex<i32>(2);
  const size = step.withLock(move (inout by): usize => {
    const first = move text;
    text = `${first}${by}`;
    text = `${text}!`;
    held = new Count({ value: held.value + by });
    return text.byteLength;
  });
  console.log(`owned ${size} ${kept.value}`);
}

struct Pair {
  left: Count;
  right: i32;
}

function parameters(): void {
  const box = Mutex<Pair>(Pair({ left: new Count({ value: 40 }), right: 1 }));
  box.withLock((inout pair): void => { pair = Pair({ left: new Count({ value: 41 }), right: 2 }); });
  let held = new Count({ value: 50 });
  const change = (inout count: Count): void => { count = new Count({ value: count.value + 1 }); };
  change(inout held);
  console.log(`parameters ${held.value}`);
}

function below(value: i32): i32 throws String {
  if (value > 1) throw `bad ${value}`;
  return value;
}

// A body that can throw and has no result succeeds by reaching its end.
function checked(value: i32): void throws String {
  const step = Mutex<i32>(1);
  try step.withLock((inout by): void throws String => { by = try below(value); });
  step.withLock((inout by): void => console.log("unlocked"));
  step.withLock((inout by): void => { console.log("unused"); });
}

function attempted(value: i32): void {
  match (attempt checked(value)) {
    success => { console.log("fine"); }
    failure(error) => { console.log(error); }
  }
}

async function worker(): i32 {
  let text = `w${1}`;
  let items = Array<i32>(1);
  const running = thread.spawn(move (): i32 => {
    text = `${text}2`;
    const taken = move items;
    items = Array<i32>(taken[0], 2);
    items = Array<i32>(items[0], items[1], 3);
    const size: i32 = text.byteLength == 3 ? 100 : 0;
    return size + items[0] + items[1] + items[2];
  });
  return await running;
}

async function main(): i32 {
  locked();
  through();
  owned();
  parameters();
  attempted(1);
  attempted(2);
  const total = await worker();
  console.log(`worker ${total}`);
  return 0;
}
