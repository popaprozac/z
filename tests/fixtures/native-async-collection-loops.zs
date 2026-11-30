import console from "std/console";
import { Map } from "std/collections";
import { AsyncGenerator } from "std/iteration";
import { delay } from "std/time";

// A `for` over a collection inside an async function. An async generator's
// loop may await and yield: its position and its binding stay in the frame
// between steps. A loop that does not suspend runs after an `await` like any
// other statement.

struct Note {
  label: String;
  weight: i32;

  deinit {
    console.log(`released ${this.label}`);
  }
}

struct Pair {
  left: i32;
  right: i32;
}

struct Failure {
  code: i32;
}

enum Incoming {
  note Note,
  beat i32,
  stop,
}

async function read(records: Array<Incoming>): AsyncGenerator<i32, void, Failure> throws Failure {
  let beats = 0;
  let seen = 0;
  for (const record of records) {
    await delay(1);
    seen = seen + 1;
    match (in record) {
      note(found) => {
        if (found.label == "skip") continue;
        if (found.label == "bad") throw Failure({ code: seen });
        yield found.weight;
        console.log(`after ${found.label}`);
      }
      beat(count) => {
        beats = beats + count;
      }
      stop => break;
    }
  }
  console.log(`read ${seen}, beats ${beats}`);
}

async function entries(table: Map<String, i32>): AsyncGenerator<i32> {
  for (const entry of table) {
    await delay(1);
    console.log(`entry ${entry.key}`);
    yield entry.value;
  }
}

async function doubled(): AsyncGenerator<i32> {
  const fixed: i32[3] = [7, 8, 9];
  for (const value of fixed) {
    yield value * 2;
    await delay(1);
  }
}

async function sums(pairs: Array<Pair>): AsyncGenerator<i32> {
  for (const { left: a, right: b } of pairs) {
    await delay(1);
    yield a + b;
    const product = a * b;
    yield product;
  }
}

async function cells(rows: Array<Array<i32>>): AsyncGenerator<i32> {
  for (const row of rows) {
    for (const cell of row) {
      await delay(1);
      yield cell;
    }
    yield 0 - 1;
  }
  for (const row of rows) {
    let width = 0;
    for (const cell of row) {
      width = width + 1;
    }
    yield width;
  }
}

async function labels(notes: Array<Note>): AsyncGenerator<String> {
  for (const note of notes) {
    await delay(1);
    yield copy note.label;
  }
}

// These loops do not suspend; the function does, before them.
async function find(notes: Array<Note>, wanted: String): i32 throws Failure {
  await delay(1);
  let position = 0;
  for (const note of notes) {
    position = position + 1;
    if (note.label == "skip") continue;
    if (note.label == "bad") throw Failure({ code: position });
    if (note.label == wanted) return position;
    if (note.label == "stop") break;
    console.log(`passed ${note.label}`);
  }
  for (const { label: text } of notes) {
    const size = text.byteLength;
    if (size > 3) position = position + 10;
  }
  return 0 - position;
}

class Shelf {
  titles: Array<String>;
}

// A collection reached through a class reference: the loop may not suspend
// (another holder could change the collection meanwhile), so it does not.
async function widths(shelf: Shelf): usize {
  await delay(1);
  let total: usize = 0;
  for (const title of shelf.titles) {
    total = total + title.byteLength;
  }
  return total;
}

function incoming(fails: boolean): Array<Incoming> {
  let records = Array<Incoming>();
  records.push(Incoming.beat(2));
  records.push(Incoming.note(Note({ label: "a", weight: 1 })));
  records.push(Incoming.note(Note({ label: "skip", weight: 2 })));
  if (fails) records.push(Incoming.note(Note({ label: "bad", weight: 3 })));
  records.push(Incoming.beat(3));
  records.push(Incoming.note(Note({ label: "b", weight: 4 })));
  records.push(Incoming.stop);
  records.push(Incoming.note(Note({ label: "never", weight: 5 })));
  return records;
}

function notes(): Array<Note> {
  let made = Array<Note>();
  made.push(Note({ label: "a", weight: 1 }));
  made.push(Note({ label: "skip", weight: 2 }));
  made.push(Note({ label: "b", weight: 3 }));
  made.push(Note({ label: "stop", weight: 4 }));
  made.push(Note({ label: "bad", weight: 5 }));
  return made;
}

function table(): Map<String, i32> {
  let made = Map<String, i32>();
  made.set("a", 1);
  made.set("b", 2);
  return made;
}

function pairs(): Array<Pair> {
  let made = Array<Pair>();
  made.push(Pair({ left: 1, right: 2 }));
  made.push(Pair({ left: 3, right: 4 }));
  return made;
}

function rows(): Array<Array<i32>> {
  let made = Array<Array<i32>>();
  made.push(Array<i32>(1, 2));
  made.push(Array<i32>(3));
  return made;
}

async function drain(fails: boolean): void throws Failure {
  try for await (const weight of read(incoming(fails))) {
    console.log(`got ${weight}`);
  }
}

async function drained(fails: boolean): void {
  const outcome = attempt await drain(fails);
  match (outcome) {
    success => console.log("drained");
    failure(error) => console.log(`failed ${error.code}`);
  }
}

async function search(wanted: String): void {
  const found = attempt await find(notes(), copy wanted);
  match (found) {
    success(position) => console.log(`${wanted}: ${position}`);
    failure(error) => console.log(`${wanted}: failed ${error.code}`);
  }
}

async function firstLabel(): void {
  const stream = labels(notes());
  const first = await stream.next();
  match (first) {
    some(label) => console.log(`first ${label}`);
    none => console.log("empty");
  }
  console.log("dropping early");
}

async function main(): i32 {
  await drained(false);
  await drained(true);
  for await (const value of entries(table())) {
    console.log(`value ${value}`);
  }
  for await (const value of doubled()) {
    console.log(`doubled ${value}`);
  }
  for await (const value of sums(pairs())) {
    console.log(`sum ${value}`);
  }
  for await (const value of cells(rows())) {
    console.log(`cell ${value}`);
  }
  await search("b");
  await search("zzz");
  await firstLabel();
  const shelf = new Shelf({ titles: Array<String>("ab", "cde") });
  const width = await widths(shelf);
  console.log(`widths ${width}`);
  console.log("done");
  return 0;
}
