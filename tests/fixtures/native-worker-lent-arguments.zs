import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

// What a call awaited in a closure or a worker is lent or takes as a Slice: a
// list, a text, an element, and arguments read through an object. Native only.

function text(n: i32): String { return `text ${n}, long enough to be on the heap`; }

struct Shelf { rows: Array<String>; n: i32; }

struct Card { name: String; n: i32; deinit { console.log(`end ${this.n}`); } }

readonly class Desk {
  name: String;
  constructor(name: String) { this.name = move name; }
  function label(): String { return `desk ${this.name}`; }
  async function last(in rows: Slice<String>, n: i32): i32 { await delay(1); console.log(rows[rows.length - 1]); return n; }
  async function first(rows: Slice<String>, n: i32): i32 { await delay(1); console.log(rows[0]); return n; }
}

readonly class Room {
  desk: Desk;
  constructor(desk: Desk) { this.desk = desk; }
}

async function last(in rows: Slice<String>, n: i32): i32 { await delay(1); console.log(rows[rows.length - 1]); return n; }
async function first(rows: Slice<String>, n: i32): i32 { await delay(1); console.log(rows[0]); return n; }
async function show(in value: String, n: i32): i32 { await delay(1); console.log(value); return n; }
async function keep(value: String, n: i32): i32 { await delay(1); console.log(value); return n; }
async function fail(in rows: Slice<String>, n: i32): i32 throws String { await delay(1); throw `${n} ${rows[0]}`; }
async function read(in card: Card): i32 { await delay(1); console.log(card.name); return card.n; }
async function late(in rows: Slice<String>, n: i32): i32 { await delay(60000); console.log(rows[0]); return n; }

function pair(n: i32): Array<String> { return Array<String>(text(n), text(n + 1)); }

// A method takes a list as a Slice, as a function does.
async function methods(): i32 {
  const desk = new Desk(text(0));
  const rows = pair(1);
  const a = await desk.last(rows, 1);
  const b = await desk.last(in rows, 2);
  const c = await desk.first(rows, 3);
  const held = async move (): i32 => await desk.last(rows, 4);
  return a + b + c + await held();
}

async function lists(): i32 {
  const rows = pair(11);
  const a = thread.spawn(async move (): i32 => await last(rows, 1));
  const one = await a;
  const again = pair(13);
  const b = thread.spawn(async move (): i32 => await last(in again, 2));
  const two = await b;
  const shelf = Shelf({ rows: pair(15), n: 0 });
  const c = thread.spawn(async move (): i32 => { return await last(in shelf.rows, 3); });
  const three = await c;
  const desk = new Desk(text(0));
  const more = pair(17);
  const d = thread.spawn(async move (): i32 => await desk.last(in more, 4));
  const four = await d;
  const end = pair(19);
  const e = thread.spawn(async move (): i32 => await first(end, 5));
  return one + two + three + four + await e;
}

async function texts(): i32 {
  const name = text(21);
  const a = thread.spawn(async move (): i32 => await show(name, 1));
  const one = await a;
  const rows = pair(22);
  const b = thread.spawn(async move (): i32 => { return await show(in rows[1], 2); });
  const two = await b;
  const room = new Room(new Desk(text(24)));
  const c = thread.spawn(async move (): i32 => await keep(room.desk.label(), 3));
  return one + two + await c;
}

// A call that fails or is cancelled gives back what it was lent, too.
async function ends(): i32 {
  const rows = pair(31);
  const a = thread.spawn(async move (): i32 throws String => try await fail(in rows, 1));
  const failed = attempt await a;
  const one = match (failed) {
    success(value) => value;
    failure(error) => { console.log(error); select 2; }
  };
  const more = pair(33);
  const b = thread.spawn(async move (): i32 => await late(more, 1));
  await delay(5);
  await b.cancel();
  return one;
}

// Generic code keeps the same rules.
async function typed<T>(value: T): T {
  const rows = pair(41);
  const a = thread.spawn(async move (): i32 => await last(in rows, 1));
  const n = await a;
  const b = thread.spawn(async move (): i32 => await read(Card({ name: text(43), n: 43 })));
  const m = await b;
  const c = thread.spawn(async move (): i32 => { const got = await read(Card({ name: text(44), n: 44 })); return got + 1; });
  console.log(`typed ${n} ${m} ${await c}`);
  return value;
}

async function main(): i32 {
  console.log(`methods ${await methods()}`);
  console.log(`lists ${await lists()}`);
  console.log(`texts ${await texts()}`);
  console.log(`ends ${await ends()}`);
  console.log(`generic ${await typed<i32>(7)}`);
  return 0;
}
