import console from "std/console";
import { Map as Dict, Set, Set as Bag } from "std/collections";
import { Generator as Steps } from "std/iteration";
import { Mutex as Lock } from "std/sync";
import { TextBuffer as Builder } from "std/text";
import { thread } from "std/thread";
import { delay } from "std/time";
import { load, Loaded as Got } from "./parts.zs";

enum Tone { light, dark, dim }

class Page {
  id: i32;

  constructor(id: i32) { this.id = id; }

  deinit { console.log(`page ${this.id} released`); }
}

readonly class Signal { id: i32; }

// A set holds enums, and objects by their identity.
function sets(): void {
  let tones = Set<Tone>();
  console.log(`${tones.add(Tone.dark)} ${tones.add(Tone.dark)} ${tones.add(Tone.dim)}`);
  console.log(`${tones.has(Tone.light)} ${tones.delete(Tone.dark)} ${tones.length}`);

  let pages = Set<Page>();
  const first = new Page(1);
  const second = new Page(2);
  console.log(`${pages.add(first)} ${pages.add(first)} ${pages.add(second)} ${pages.has(second)}`);
  console.log(`${pages.delete(second)} ${pages.length}`);
  pages.clear();
  console.log(`cleared ${pages.length}`);
}

// A buffer in a list is changed in place, and may go by another name.
function buffers(): void {
  let list = Array<Builder>();
  list.push(Builder());
  list[0].append("a");
  list[0].appendAscii(98);
  list[0].appendCodePoint(233);
  let last = list.pop();
  match (last) {
    some(buffer) => {
      let whole = buffer;
      const text = whole.finish();
      console.log(text);
    }
    none => {}
  }
}

// A standard type under another name is that type wherever it is written.
struct Shelf {
  books: Dict<String, i32>;
  labels: Builder;
}

function shelf(): Shelf {
  let labels: Builder = Builder();
  mark(inout labels);
  let books: Dict<String, i32> = Dict<String, i32>();
  books.set("z", 1);
  return Shelf({ books: move books, labels: move labels });
}

function mark(inout labels: Builder): void { labels.append("shelf"); }

function size(in ids: Bag<i32>): usize { return ids.length; }

function next(in counter: Lock<i32>): i32 {
  return counter.withLock((inout count: i32): i32 => { count = count + 1; return count; });
}

function upTo(end: i32): Steps<i32> {
  let at: i32 = 0;
  while (at < end) {
    at = at + 1;
    yield at;
  }
}

// A local may still have the other name.
function twice(Bag: i32): i32 { return Bag * 2; }

function renamed(): void {
  const made = shelf();
  let ids = Bag<i32>();
  ids.add(4);
  const counter = Lock<i32>(6);
  let total: i32 = 0;
  for (const step of upTo(3)) { total = total + step; }
  console.log(`renamed ${made.books.length} ${size(ids)} ${next(counter)} ${total} ${twice(4)}`);
}

function read(signal: Signal): i32 { return signal.id; }

function made(id: i32): Page throws String {
  if (id == 9) throw "nine";
  return new Page(id);
}

function choose(id: i32): Option<i32> {
  if (id == 0) return Option<i32>.none;
  return Option.some(id);
}

function pair(left: Page, right: Page): i32 { return left.id * 10 + right.id; }

// A later argument's match runs its own `try`, after the arguments before it.
function pairs(id: i32): i32 throws String {
  const both = pair(try made(3), match (choose(id)) { some(next) => try made(next); none => new Page(4); });
  return both;
}

// So does a `try` inside the call that an arm makes.
function nested(id: i32): i32 throws String {
  return match (choose(id)) { some(found) => pair(try made(found), try made(found + 1)); none => 0; };
}

function report(id: i32): void {
  match (attempt pairs(id)) {
    success(both) => console.log(`pair ${both}`);
    failure(reason) => console.log(`failed ${reason}`);
  }
  match (attempt nested(id)) {
    success(both) => console.log(`nested ${both}`);
    failure(reason) => console.log(`nested failed ${reason}`);
  }
}

// A worker started while a value is released runs as any other does.
struct Job {
  id: i32;

  deinit {
    const id = this.id;
    const worker = thread.spawn(async move (): void => {
      await delay(1);
      console.log(`job ${id} finished`);
    });
    console.log(`job ${id} released`);
  }
}

// What a worker gives may be an enum from another file, and its one
// expression may be a `try`.
async function half(id: i32): i32 throws String {
  if (id % 2 == 1) throw `odd ${id}`;
  return id / 2;
}

async function workers(id: i32): void {
  const loaded = thread.spawn(move (): Got => load(id));
  match (await loaded) {
    none => console.log("nothing");
    rows(rows) => console.log(`rows ${rows.length} ${rows[0].words[1]}`);
  }
  const waited = thread.spawn(async move (): i32 throws String => try await half(id));
  match (attempt await waited) {
    success(found) => console.log(`half ${found}`);
    failure(reason) => console.log(`half failed ${reason}`);
  }
}

async function main(): i32 {
  sets();
  buffers();
  renamed();
  report(5);
  report(0);
  report(9);
  const signal = new Signal({ id: 7 });
  const worker = thread.spawn(move (): i32 => read(move signal));
  console.log(`worker ${await worker}`);
  await workers(4);
  await workers(5);
  if (true) { const job = Job({ id: 1 }); }
  return 0;
}
