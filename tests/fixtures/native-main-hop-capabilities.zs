import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

// Outside `main`, a call to a @thread(main) function hops to the main
// executor with its parameters' capabilities: `inout` and `in` arguments are
// the caller's own storage, which outlives the call (the caller awaits it, or
// joins the task), and a moved argument is owned by the callee.

struct Point {
  x: i32;
  y: i32;
}

struct Batch {
  names: Array<String>;
  title: String;
}

struct HopError {
  code: i32;
}

function batch(in title: String, count: i32): Batch {
  let names = Array<String>();
  let index = 0;
  while (index < count) {
    names.push(`${title}${index}`);
    index = index + 1;
  }
  return Batch({ names: move names, title: copy title });
}

@thread(main)
function shift(inout count: i32, inout point: Point): void {
  count = count + 41;
  point.x = point.x + 10;
}

@thread(main)
function sum(in point: Point): i32 {
  return point.x + point.y;
}

async function mutate(start: i32): i32 {
  let count = start;
  let point = Point({ x: 1, y: 2 });
  await delay(1);
  await shift(inout count, inout point);
  const seen = await sum(in point);
  return count + seen;
}

@thread(main)
function addName(inout borrowed: Batch): void {
  borrowed.names.push("added on main");
}

@thread(main)
function measure(in borrowed: Batch): usize {
  return borrowed.names.length + borrowed.title.byteLength;
}

@thread(main)
function take(moved: Batch): usize {
  return moved.names.length + moved.title.byteLength;
}

async function owners(): usize {
  const borrowedTitle = "borrowed";
  let borrowed = batch(borrowedTitle, 2);
  const movedTitle = "moved";
  const moved = batch(movedTitle, 3);
  await addName(inout borrowed);
  const read = await measure(in borrowed);
  const taken = await take(move moved);
  return read + taken;
}

@thread(main)
async function attemptOnce(inout attempts: i32): i32 throws HopError {
  attempts = attempts + 1;
  if (attempts > 0) throw HopError({ code: 7 });
  return 0;
}

async function failing(): i32 throws HopError {
  let attempts = 0;
  const outcome = attempt await attemptOnce(inout attempts);
  const code = match (outcome) {
    success(value) => value;
    failure(error) => error.code;
  };
  return code + attempts;
}

@thread(main)
function addNine(inout total: i32): void {
  total = total + 9;
}

async function spawned(): i32 {
  let total = 1;
  async scope {
    const job = task addNine(inout total);
    await job;
  }
  return total;
}

async function main(): i32 {
  const direct = await mutate(1);
  const owned = await owners();
  const failed = attempt await failing();
  const failure = match (failed) {
    success(value) => value;
    failure(error) => -error.code;
  };
  const joined = await spawned();
  console.log(`main ${direct} ${owned} ${failure} ${joined}`);

  const worker = thread.spawn(async (): i32 => {
    const mutated = await mutate(2);
    const kept = await owners();
    const total = await spawned();
    return mutated + i32(kept) + total;
  });
  const fromWorker = await worker;
  console.log(`worker ${fromWorker}`);
  return 0;
}
