import console from "std/console";
import { scheduler } from "std/async";
import { AsyncGenerator } from "std/iteration";
import { delay } from "std/time";

// An async function may await inside a `for` over a collection it owns or
// borrows: the collection lives in the frame (or stays lent to it) for the
// whole loop. Stage 0 allows this in an async generator only (`Z0704`
// elsewhere), and has no place for an owned local declared in such a loop.

struct Note {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

struct Pair {
  left: i32;
  right: i32;
}

struct Holder {
  names: Array<String>;
  counts: i32[2];
}

struct Failure {
  code: i32;
}

async function show(in note: Note, times: i32): i32 {
  await delay(1);
  console.log(`show ${note.label} ${times}`);
  return times + 1;
}

// Awaits a child that borrows the element, loops over a borrowed parameter
// inside the loop, and leaves by `continue` and `break` with a local live.
async function each(rows: Array<Note>, in extra: Array<i32>): i32 {
  let total = 0;
  for (const row of rows) {
    await delay(1);
    const made = Note({ label: `made ${row.label}` });
    total = await show(row, total);
    if (row.label == "skip") continue;
    for (const value of extra) {
      total = total + value;
      await delay(1);
    }
    if (row.label == "stop") break;
    console.log(`end ${made.label}`);
  }
  return total;
}

// `return` and `throw` from inside the loop complete the frame.
async function find(rows: Array<Note>, wanted: String): i32 throws Failure {
  let position = 0;
  for (const row of rows) {
    const probe = Note({ label: `probe ${row.label}` });
    await delay(1);
    position = position + 1;
    if (row.label == "bad") throw Failure({ code: position });
    if (row.label == wanted) return position;
  }
  return 0 - position;
}

async function fields(holder: Holder): i32 {
  let total = 0;
  for (const name of holder.names) {
    await delay(1);
    console.log(`name ${name}`);
  }
  for (const count of holder.counts) {
    await delay(1);
    total = total + count;
  }
  return total;
}

// A pattern's names, one loop after another, then a local of the same name.
async function products(pairs: Array<Pair>): i32 {
  let total = 0;
  for (const { left: a, right: b } of pairs) {
    await scheduler.yield();
    total = total + a * b;
  }
  for (const { left: a, right: b } of pairs) {
    total = total + a + b;
  }
  const a = 1000;
  return total + a;
}

// An owned local in an arm of a loop an async generator suspends in.
async function tagged(rows: Array<Note>): AsyncGenerator<usize> {
  for (const row of rows) {
    await delay(1);
    const tag = Note({ label: `tag ${row.label}` });
    if (row.label == "skip") continue;
    yield tag.label.byteLength;
    console.log(`after ${row.label}`);
  }
}

async function slow(rows: Array<Note>): i32 {
  let seen = 0;
  for (const row of rows) {
    const held = Note({ label: `held ${row.label}` });
    await delay(50);
    seen = seen + 1;
    console.log(`saw ${held.label}`);
  }
  return seen;
}

function notes(first: String, second: String, third: String): Array<Note> {
  let made = Array<Note>();
  made.push(Note({ label: copy first }));
  made.push(Note({ label: copy second }));
  made.push(Note({ label: copy third }));
  return made;
}

async function search(wanted: String): void {
  const found = attempt await find(notes("a", "b", "bad"), copy wanted);
  match (found) {
    success(position) => console.log(`${wanted}: ${position}`);
    failure(error) => console.log(`${wanted}: failed ${error.code}`);
  }
}

async function main(): i32 {
  let extra = Array<i32>();
  extra.push(10);
  extra.push(20);
  const total = await each(notes("a", "skip", "stop"), extra);
  console.log(`total ${total}`);
  await search("b");
  await search("zzz");
  const holder = Holder({ names: Array<String>("x", "y"), counts: [3, 4] });
  const counted = await fields(move holder);
  console.log(`counted ${counted}`);
  let pairs = Array<Pair>();
  pairs.push(Pair({ left: 2, right: 3 }));
  pairs.push(Pair({ left: 4, right: 5 }));
  let seen = 0;
  for (const pair of pairs) {
    await delay(1);
    seen = seen + pair.left;
  }
  console.log(`seen ${seen}`);
  const product = await products(move pairs);
  console.log(`products ${product}`);
  for await (const size of tagged(notes("a", "skip", "b"))) {
    console.log(`got ${size}`);
  }
  const running = task slow(notes("a", "b", "c"));
  await delay(10);
  console.log("cancelling");
  await running.cancel();
  console.log("cancelled");
  return 0;
}
