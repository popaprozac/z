import console from "std/console";
import { AsyncGenerator, Generator } from "std/iteration";
import { thread } from "std/thread";
import { delay, sleep } from "std/time";

// A view in a function that waits, or in a generator: it looks at the value
// where that is, before and after.
struct Row {
  name: String;
  tags: Array<String>;

  deinit { console.log(`released ${this.name}`); }
}

function row(n: i32): Row {
  return Row({ name: `row ${n}`, tags: Array<String>(`tag ${n}`, `tag ${n + 1}`) });
}

function last(in rows: Array<Row>): view Row { return rows[rows.length - 1]; }

async function across(rows: Array<Row>): usize {
  const first = view rows[0];
  await delay(1);
  const tag = view first.tags[1];
  await delay(1);
  console.log(`${first.name} ${tag}`);
  return first.name.byteLength;
}

async function lent(in rows: Array<Row>): void {
  const found = last(rows);
  await delay(1);
  console.log(found.name);
}

// Each pass looks at another row.
async function each(rows: Array<Row>): void {
  for (const at of [0, 1]) {
    const found = view rows[usize(at)];
    await delay(1);
    console.log(found.tags[0]);
  }
}

function title(in rows: Array<Row>): view String { return rows[0].name; }

// A part of a text has no storage of its own. The frame keeps where it is.
async function parts(rows: Array<Row>): void {
  const whole = title(rows);
  const word = whole.viewBytes(0, 3);
  for (const tag of rows[0].tags) {
    const kind = tag.viewBytes(0, 3);
    await delay(1);
    console.log(`${kind} of ${word}`);
  }
  console.log(whole);
}

async function after(n: i32): i32 { await delay(1); return n; }

async function second<T>(items: Array<T>, tell: (item: T) => void): i32 {
  const found = view items[1];
  const n = await after(2);
  tell(copy found);
  return n;
}

// The block waits for its worker at its end, after the last use.
async function beside(rows: Array<Row>): i32 {
  let size: usize = 0;
  if (rows.length > 0) {
    const worker = thread.spawn(move (): i32 => { sleep(5); return 1; });
    const found = view rows[0];
    size = found.name.byteLength;
  }
  return i32(size);
}

async function fails(rows: Array<Row>, n: i32): usize throws String {
  const found = view rows[0];
  await delay(1);
  if (n > 1) throw `failed beside ${found.name}`;
  return found.tags.length;
}

@thread(main)
async function onMain(rows: Array<Row>): void {
  const found = title(rows);
  await delay(1);
  console.log(found);
}

// What a view looks at is released once, by the frame that owns it.
async function parked(rows: Array<Row>): void {
  const found = view rows[0];
  await delay(1000);
  console.log(found.name);
}

function sizes(rows: Array<Row>): Generator<usize> {
  const found = view rows[0];
  const number = found.name.viewBytes(4, found.name.byteLength);
  yield found.name.byteLength;
  yield found.tags.length;
  console.log(number);
}

function countAll(): void {
  for (const size of sizes(Array<Row>(row(10)))) { console.log(`${size}`); }
}

async function names(rows: Array<Row>): AsyncGenerator<String> {
  const found = last(rows);
  await delay(1);
  yield copy found.name;
  yield copy found.tags[0];
}

// An object others hold can change during a wait, so a view into it is done
// with before.
class Page {
  rows: Array<Row>;

  function clear(inout this): void { this.rows.clear(); }
}

async function clearSoon(page: Page): void {
  await delay(1);
  let same = page;
  same.clear();
}

async function beforeWaiting(page: Page): void {
  const found = view page.rows[0];
  console.log(found.name);
  await delay(5);
  console.log(`${page.rows.length} left`);
}

// The value is ready before the block waits for its worker.
async function sizeBeside(page: Page): usize {
  const found = view page.rows[0];
  const size = if (page.rows.length > 0) {
    const worker = thread.spawn(move (): i32 => { sleep(5); return 1; });
    select found.name.byteLength;
  } else {
    select usize(0);
  };
  return size;
}

async function main(): i32 {
  console.log(`${await across(Array<Row>(row(1), row(2)))}`);
  const rows = Array<Row>(row(3), row(4));
  await lent(rows);
  await each(Array<Row>(row(5), row(6)));
  await parts(Array<Row>(row(13)));
  console.log(`${await second<String>(Array<String>("a", "b"), (item: String): void => console.log(item))}`);
  await onMain(Array<Row>(row(14)));
  console.log(`${await beside(Array<Row>(row(7)))}`);
  for (const n of [1, 2]) {
    match (attempt await fails(Array<Row>(row(8)), n)) {
      success(count) => console.log(`${count}`);
      failure(problem) => console.log(problem);
    }
  }
  const waiting = task parked(Array<Row>(row(9)));
  await delay(1);
  await waiting.cancel();
  countAll();
  for await (const name of names(Array<Row>(row(11)))) { console.log(name); }
  const page = new Page({ rows: Array<Row>(row(12)) });
  console.log(`${await sizeBeside(page)}`);
  const clearing = task clearSoon(page);
  await beforeWaiting(page);
  await clearing;
  return 0;
}
