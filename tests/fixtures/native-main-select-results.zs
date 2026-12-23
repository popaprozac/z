import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

// A @thread(main) callee's result comes back by its type: owned arrays and
// structs, options, strings, and scalars, in `main` and outside it, awaited,
// spawned, or as an operand.

struct Batch {
  names: Array<String>;
  title: String;
}

@thread(main)
function keepNames(names: Array<String>): Array<String> {
  return names;
}

@thread(main)
function makeBatch(kept: Array<String>): Batch {
  return Batch({ names: kept, title: "batch" });
}

@thread(main)
function pick(flag: boolean): Option<i32> {
  const picked: Option<i32> = flag ? Option.some(4) : Option<i32>.none;
  return picked;
}

@thread(main)
async function nextBase(base: i32): i32 {
  await delay(1);
  return base + 1;
}

@thread(main)
function describe(base: i32): String {
  return `text ${base}`;
}

@thread(main)
async function echo(value: i32): i32 {
  return value;
}

async function owned(count: i32): usize {
  let names = Array<String>();
  names.push(`first ${count}`);
  const kept = await keepNames(move names);
  const batch = await makeBatch(move kept);
  return batch.names.length + batch.title.byteLength;
}

async function optional(flag: boolean): i32 {
  const found = await pick(flag);
  return match (found) {
    some(value) => value;
    none => -1;
  };
}

async function joined(base: i32): i32 {
  const first = task nextBase(base);
  const second = task describe(base);
  const text = await second;
  const firstValue = await first;
  console.log(text);
  return firstValue;
}

async function operand(base: i32): i32 {
  const sum = 1 + await echo(base);
  return sum;
}

async function main(): i32 {
  const owner = thread.spawn(async () => await owned(2));
  const ownedValue = await owner;
  console.log(`owned ${ownedValue}`);
  const present = thread.spawn(async () => await optional(true));
  const absent = thread.spawn(async () => await optional(false));
  const some = await present;
  const none = await absent;
  console.log(`optional ${some} ${none}`);
  const joiner = thread.spawn(async () => await joined(5));
  const joinedValue = await joiner;
  console.log(`joined ${joinedValue}`);
  const direct = await operand(6);
  const mainJoined = await joined(1);
  console.log(`main ${direct} ${mainJoined}`);
  const job = task nextBase(direct);
  const jobValue = await job;
  const total = 1 + await echo(2);
  console.log(`job ${jobValue} ${total}`);
  return 0;
}
