import console from "std/console";
import { Mutex } from "std/sync";
import { delay, sleep } from "std/time";
import { thread } from "std/thread";

// What an async function starts in a block, and what it awaits in an operand
// that may not run.
struct Held {
  name: String;

  deinit { console.log(`released ${this.name}`); }
}

async function ask(n: i32): boolean { console.log(`ask ${n}`); await delay(1); return n > 1; }
async function add(n: i32): i32 { await delay(1); return n + 1; }
async function name(n: i32): String { await delay(1); return `name ${n}`; }
async function risky(n: i32): i32 throws String {
  await delay(1);
  if (n == 3) throw "three";
  return n;
}

// Counts the workers that are done, so that what is printed doesn't depend on
// which thread is faster.
readonly class Tally {
  done: Mutex<i32>;

  constructor() { this.done = Mutex<i32>(0); }

  function work(n: i32): i32 {
    sleep(5);
    this.done.withLock((inout value): void => { value = value + 1; });
    return n * 2;
  }

  function count(): i32 { return this.done.withLock((in value): i32 => value); }
}

function twice(n: i32): i32 { return n * 2; }

// The right side runs only when the left leaves the answer open.
async function either(n: i32): boolean { return n == 1 || await ask(n); }
async function both(n: i32): boolean { return n > 1 && await ask(n) && !await ask(n - 1); }
async function mixed(n: i32): i32 {
  if (n == 0 || (n > 1 && await ask(n)) || await ask(n + 1)) return 1;
  return 0;
}

// A branch's type isn't its first operand's.
async function same(n: i32): boolean { return n > 1 ? await add(n) == 3 : false; }
async function text(n: i32): String { return n > 1 ? await name(n) : "none"; }
async function deep(n: i32): i32 {
  return n > 1 ? (n > 2 ? await add(n) : 20) : await add(n) + await add(n);
}
async function inCall(n: i32): i32 {
  return twice(n > 1 ? await add(n) : 5) + 1;
}
async function fails(n: i32): i32 throws String {
  const held = Held({ name: `held ${n}` });
  return n > 1 ? try await risky(n) : 7;
}

// Each pass asks again.
async function count(limit: i32): i32 {
  let n: i32 = 0;
  while (await add(n) < limit) {
    n = n + 1;
    if (n == 2) continue;
    console.log(`pass ${n}`);
  }
  return n;
}
async function countBoth(limit: i32): i32 {
  let n = limit;
  while (n > 0 && await ask(n)) { n = n - 1; }
  return n;
}

// A block waits for its worker, also when it is left early.
async function left(tally: Tally, n: i32): i32 {
  if (n > 0) {
    const held = Held({ name: `block ${n}` });
    const worker = thread.spawn(move (): i32 => tally.work(n));
    console.log("end of block");
  }
  console.log(`after block ${tally.count()}`);
  return 0;
}
async function joined(tally: Tally, n: i32): i32 {
  if (n == 1) {
    const worker = thread.spawn(move (): i32 => tally.work(n));
    return await worker;
  } else {
    const more = task add(n);
    const worker = thread.spawn(move (): i32 => tally.work(n));
    return await worker + await more;
  }
}
async function loops(tally: Tally): i32 {
  let sum: i32 = 0;
  for (const n of [1, 2, 3, 4, 5]) {
    const worker = thread.spawn(move (): i32 => tally.work(n));
    if (n == 2) continue;
    if (n == 4) break;
    sum = sum + await worker;
  }
  return sum;
}
async function armed(tally: Tally, value: Option<i32>): i32 {
  match (value) {
    some(n) => {
      const worker = thread.spawn(move (): i32 => tally.work(n));
      if (n > 1 || await ask(n)) return await worker;
      console.log("arm ends");
    }
    none => {}
  }
  return -1;
}
async function throwing(n: i32): i32 throws String {
  while (true) {
    const worker = thread.spawn(move (): i32 => twice(n));
    if (n == 3) throw "left by a throw";
    return try await risky(n) + await worker;
  }
}

// Everything a statement waits for runs in the order it is written.
async function say(n: i32): i32 { console.log(`say ${n}`); await delay(1); return n; }
async function tell(n: i32): i32 throws String {
  console.log(`tell ${n}`);
  await delay(1);
  if (n == 9) throw "nine";
  return n;
}
function three(a: i32, b: i32, c: i32): i32 { return a * 100 + b * 10 + c; }
async function scoped(n: i32): i32 throws String {
  return three(await say(n), try await tell(n * 3), async scope { const last = await say(6); select last; });
}
struct Pair { size: i32; large: boolean; }
async function ordered(n: i32): i32 throws String {
  return three(await say(n), n > 1 ? await say(4) : 0, try await tell(5));
}
async function tried(n: i32): boolean throws String {
  return (try await tell(n)) == 1 || (try await tell(n + 1)) == 9;
}
async function leftFirst(n: i32): i32 { return await ask(n) && n > 2 ? 1 : 0; }
async function pair(n: i32): Pair {
  return Pair({ size: n > 1 ? await add(n) : 0, large: n > 5 || await ask(n) });
}
async function line(n: i32): String { return `${n > 1 ? await name(n) : "none"} and ${n > 5 || await ask(n)}`; }

// A block that gives a value waits before it does.
async function given(tally: Tally, value: Option<i32>): i32 {
  const found = match (value) {
    some(n) => {
      const worker = thread.spawn(move (): i32 => tally.work(n));
      select n;
    }
    none => 0;
  };
  console.log(`given ${tally.count()}`);
  const more = if (found > 0) {
    const worker = thread.spawn(move (): i32 => tally.work(found));
    select await worker;
  } else {
    select 0;
  };
  const last = async scope {
    if (more > 0) {
      const worker = thread.spawn(move (): i32 => tally.work(more));
      select await worker;
    }
    select 0;
  };
  return three(found, more, last);
}

// What a `match` looks at may wait in a branch.
async function find(n: i32): Option<i32> { await delay(1); return n == 2 ? Option<i32>.none : Option.some(n); }
async function matched(n: i32): String {
  return match (n > 1 ? await find(n) : Option.some(n)) {
    some(value) => `found ${value}`;
    none => "nothing";
  };
}

// A worker's body has blocks and operands of its own.
async function inWorker(tally: Tally, n: i32): i32 {
  const worker = thread.spawn(async move (): i32 => {
    if (n > 1 || await ask(n)) {
      const inner = thread.spawn(move (): i32 => tally.work(n));
      return await inner + (n > 2 ? await add(n) : 0);
    }
    return 0;
  });
  return await worker;
}
async function short(n: i32): boolean {
  const worker = thread.spawn(async move () => n > 1 && await ask(n));
  return await worker;
}

// A worker may need the main thread, so what is on it waits without blocking it.
@thread(main)
function show(n: i32): void { console.log(`shown ${n}`); }
@thread(main)
async function leaves(n: i32): i32 {
  for (const i of [1, 2, 3]) {
    const worker = thread.spawn(async move (): i32 => { await show(i); return i; });
    if (i < n) continue;
    break;
  }
  const last = thread.spawn(async move (): i32 => { await show(9); return n; });
  return n;
}
// A failure cancels the worker.
@thread(main)
async function gives(n: i32): i32 throws String {
  const held = Held({ name: `gives ${n}` });
  const worker = thread.spawn(async move (): i32 => { await delay(60000); await show(n); return n; });
  if (n > 1) throw "gives up";
  return n;
}
class Desk {
  size: i32;

  constructor(size: i32) { this.size = size; }

  async function open(): i32 {
    const n = this.size;
    const worker = thread.spawn(async move (): i32 => { await show(n); return n; });
    return n;
  }
}

// Cancelled while the right side waits, with a worker in the block around it.
async function slow(): boolean {
  const held = Held({ name: "slow" });
  await delay(60000);
  return true;
}
async function parked(n: i32): i32 {
  const held = Held({ name: "parked" });
  if (n > 0) {
    const inner = Held({ name: "block" });
    const worker = thread.spawn(move (): i32 => twice(n));
    if (n > 5 || await slow()) return 1;
  }
  return 0;
}

class Page {
  size: i32;

  constructor(size: i32) { this.size = size; }

  async function fits(limit: i32): boolean { return this.size < limit || await ask(this.size); }

  async function fill(inout this, tally: Tally): i32 {
    if (this.size > 1) {
      const n = this.size;
      const worker = thread.spawn(move (): i32 => tally.work(n));
      this.size = await worker;
    }
    return this.size;
  }
}

async function pick<T>(first: boolean, a: T, b: T): T {
  return first ? a : await handed<T>(b);
}
async function handed<T>(value: T): T { await delay(1); return value; }

@thread(main)
class Note {
  text: Option<String>;

  function clear(inout this): void { this.text = Option.none; }
}
@thread(main)
async function clearSoon(note: Note): void {
  await delay(2);
  let same = note;
  same.clear();
}
// The text is read before the block waits for its worker, and cleared while it
// does.
@thread(main)
async function noteSize(note: Note): usize {
  return match (in note.text) {
    some(held) => {
      const worker = thread.spawn(move (): i32 => { sleep(10); return 1; });
      select held.byteLength;
    }
    none => usize(0);
  };
}
@thread(main)
async function noted(): usize {
  const note = new Note({ text: Option.some(`note ${4}`) });
  const clearing = task clearSoon(note);
  const size = await noteSize(note);
  await clearing;
  return size;
}

async function main(): i32 {
  await delay(1);
  const tally = new Tally();
  console.log(`either ${await either(1)} ${await either(2)} ${await either(0)}`);
  console.log(`both ${await both(1)} ${await both(2)} ${await both(3)}`);
  console.log(`mixed ${await mixed(0)} ${await mixed(1)} ${await mixed(2)} ${await mixed(-3)}`);
  console.log(`same ${await same(1)} ${await same(2)} ${await same(3)}`);
  const none = await text(1);
  const two = await text(2);
  console.log(`text ${none} ${two}`);
  console.log(`deep ${await deep(1)} ${await deep(2)} ${await deep(3)} call ${await inCall(1)} ${await inCall(2)}`);
  for (const n of [1, 2, 3]) {
    match (attempt await fails(n)) {
      success(value) => console.log(`gave ${value}`);
      failure(problem) => console.log(`failed ${problem}`);
    }
  }
  console.log(`count ${await count(4)} ${await countBoth(3)}`);
  console.log(`left ${await left(tally, 1)} ${await left(tally, 0)}`);
  console.log(`joined ${await joined(tally, 1)} ${await joined(tally, 2)}`);
  console.log(`loops ${await loops(tally)} ${tally.count()}`);
  console.log(`armed ${await armed(tally, Option.some(2))} ${await armed(tally, Option.some(1))} ${await armed(tally, Option<i32>.none)}`);
  for (const n of [2, 3]) {
    match (attempt await throwing(n)) {
      success(value) => console.log(`gave ${value}`);
      failure(problem) => console.log(problem);
    }
  }
  console.log(`done ${tally.count()}`);
  let page = new Page(4);
  console.log(`page ${await page.fits(5)} ${await page.fits(3)} ${await page.fill(tally)}`);
  const wait = async move (n: i32): i32 => {
    if (n > 1 || await ask(n)) {
      const worker = thread.spawn(move (): i32 => tally.work(n));
      return await worker;
    }
    return 0;
  };
  console.log(`closure ${await wait(2)} ${await wait(1)}`);
  const picked = await pick<i32>(false, 1, 2);
  console.log(`picked ${picked}`);
  for (const n of [1, 2]) {
    match (attempt await ordered(n)) {
      success(value) => console.log(`ordered ${value}`);
      failure(problem) => console.log(problem);
    }
  }
  for (const n of [1, 3]) {
    match (attempt await scoped(n)) {
      success(value) => console.log(`scoped ${value}`);
      failure(problem) => console.log(problem);
    }
  }
  for (const n of [1, 8, 9]) {
    match (attempt await tried(n)) {
      success(value) => console.log(`tried ${value}`);
      failure(problem) => console.log(problem);
    }
  }
  console.log(`first ${await leftFirst(1)} ${await leftFirst(2)} ${await leftFirst(3)}`);
  const made = await pair(2);
  const whole = await line(3);
  console.log(`pair ${made.size} ${made.large} ${whole}`);
  console.log(`given ${await given(tally, Option.some(1))} ${await given(tally, Option<i32>.none)}`);
  const nothing = await matched(2);
  const something = await matched(3);
  console.log(`matched ${nothing} ${something}`);
  console.log(`worker ${await inWorker(tally, 1)} ${await inWorker(tally, 2)} ${await inWorker(tally, 3)}`);
  console.log(`short ${await short(1)} ${await short(2)}`);
  console.log(`leaves ${await leaves(2)}`);
  match (attempt await gives(2)) {
    success(value) => console.log(`gave ${value}`);
    failure(problem) => console.log(problem);
  }
  const desk = new Desk(5);
  console.log(`desk ${await desk.open()}`);
  const waiting = task parked(1);
  await delay(2);
  await waiting.cancel();
  console.log("cancelled");
  console.log(`noted ${await noted()}`);
  // `main` itself waits in a frame here.
  if (picked == 1 || await ask(picked)) {
    const worker = thread.spawn(move (): i32 => tally.work(9));
    console.log("main's block ends");
  }
  console.log(`main waited ${tally.count()}`);
  return 0;
}
