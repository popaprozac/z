import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

// What the arguments of an `await`, a `task` or a `delay` wait for runs
// first, in the order written, and is released when its call is done with it.

struct Point {
  name: String;
  n: i32;
  deinit { console.log(`end of ${this.name}`); }
}

function text(n: i32): String { return `text ${n}, long enough to be on the heap`; }
function yes(): boolean { return true; }
function size(in value: String): u64 {
  if (value.byteLength > 3) return 2;
  return 1;
}

async function textOf(n: i32): String {
  console.log(`text of ${n}`);
  await delay(1);
  return text(n);
}

async function may(n: i32): String throws String {
  console.log(`may ${n}`);
  await delay(1);
  if (n < 0) throw "no";
  return text(n);
}

async function both(a: String, b: String): i32 {
  console.log("both");
  await delay(1);
  console.log(`${a} and ${b}`);
  return 2;
}

async function read(in point: Point): i32 {
  await delay(1);
  console.log(point.name);
  return point.n;
}

async function one(): i32 { await delay(1); return 1; }
async function wait(): u64 { console.log("wait"); await delay(1); return 2; }
async function slow(n: i32): String { console.log(`slow ${n}`); await delay(5000); return text(n); }

async function plain(): i32 { return await both(await textOf(1), await textOf(2)); }
async function larger(): i32 { return 1 + await both(await textOf(1), `${await textOf(2)}!`); }
async function deep(): i32 { return await both(text(await one()), text(await both(await textOf(1), text(2)))); }
async function chosen(): i32 { return await both(yes() ? await textOf(1) : text(3), await textOf(2)); }
async function skipped(): i32 { return await both(yes() ? text(3) : await textOf(1), await textOf(2)); }
async function lent(): i32 { return await read(Point({ name: await textOf(5), n: await one() })); }

// What a `? :` asks for waits its turn too, in a plain call as well.
async function truth(n: i32): boolean { console.log(`truth ${n}`); await delay(1); return true; }
function longer(a: String, b: String): u64 { return size(`${a}${b}`); }
async function asked(): i32 { return await both(await textOf(1), (await truth(2)) ? text(3) : text(4)); }
async function plainly(): u64 { return longer(await textOf(1), (await truth(2)) ? text(3) : text(4)); }

async function started(): i32 {
  const work = task both(await textOf(1), yes() ? await textOf(2) : text(3));
  return await work;
}

async function later(): i32 {
  await delay(await wait());
  await delay(yes() ? await wait() : 1);
  await delay(size(`${await textOf(1)}`));
  await delay(size(`x${text(2)}`));
  return 1;
}

async function fails(): i32 throws String { return await both(await textOf(1), try await may(-1)); }
async function left(): i32 { return await both(await textOf(1), await slow(2)); }

async function main(): i32 {
  console.log(`plain ${await plain()}`);
  console.log(`larger ${await larger()}`);
  console.log(`deep ${await deep()}`);
  console.log(`chosen ${await chosen()}`);
  console.log(`skipped ${await skipped()}`);
  console.log(`lent ${await lent()}`);
  console.log(`asked ${await asked()}`);
  console.log(`plainly ${await plainly()}`);
  console.log(`started ${await started()}`);
  console.log(`later ${await later()}`);
  const told = match (attempt await fails()) {
    success(value) => `gave ${value}`;
    failure(error) => `failed: ${error}`;
  };
  console.log(told);
  const worker = thread.spawn(async move (): i32 => await both(yes() ? await textOf(1) : text(3), text(2)));
  console.log(`worker ${await worker}`);
  const cancelled = task left();
  await delay(20);
  await cancelled.cancel();
  console.log("cancelled");
  return 0;
}
