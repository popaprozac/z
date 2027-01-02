import console from "std/console";
import { thread } from "std/thread";
import { delay, sleep } from "std/time";

// A worker may be awaited where it starts, or where a call returns it, without
// a local for its handle. The wait then releases it.
async function off(): i32 {
  await delay(1);
  return 4;
}

@thread(main)
async function onMain(): i32 {
  await delay(1);
  return 6;
}

function half(value: i32): i32 throws String {
  if (value > 100) throw "too big";
  return value / 2;
}

function started(value: i32): Task<String> {
  return thread.spawn(move (): String => `started ${value}`);
}

function risky(value: i32): Task<i32, String> {
  return thread.spawn(move (): i32 throws String => try half(value));
}

async function values(): void {
  await delay(1);
  const plain = await thread.spawn((): i32 => 4);
  const waited = await thread.spawn(async (): i32 => await off());
  const placed = await thread.spawn(async (): i32 => await onMain());
  const word = `w${plain}`;
  const text = await thread.spawn(move (): String => `${word}!`);
  const list = await thread.spawn((): Array<i32> => Array<i32>(1, 2, 3));
  console.log(`values ${plain} ${waited} ${placed} ${text} ${list.length}`);
}

async function operands(): void {
  const sum = (await thread.spawn((): i32 => 4)) + (await thread.spawn((): i32 => 5));
  const chosen = sum > 1 ? await thread.spawn((): i32 => 7) : 0;
  let total: i32 = 0;
  for (const each of [1, 2, 3]) {
    total = total + await thread.spawn(move (): i32 => each * 2);
  }
  await thread.spawn((): void => console.log("nothing"));
  await thread.spawn((): void => console.log(0));
  console.log(`operands ${sum} ${chosen} ${total}`);
}

async function returned(): void {
  const text = await started(3);
  const good = attempt await risky(8);
  const goodText = match (move good) {
    success(value) => `${value}`;
    failure(error) => error;
  };
  const bad = attempt await risky(800);
  const badText = match (move bad) {
    success(value) => `${value}`;
    failure(error) => error;
  };
  const above = (value: i32): Task<boolean> => thread.spawn(move (): boolean => value > 2);
  const big = await above(3);
  console.log(`returned ${text} ${goodText} ${badText} ${big}`);
}

async function cancelled(): void {
  const text = await thread.spawn((): String => {
    sleep(20);
    return `late ${1}`;
  });
  await delay(60000);
  console.log(text);
}

async function main(): i32 {
  const first = await thread.spawn((): i32 => 1);
  console.log(`main ${first}`);
  await values();
  await operands();
  await returned();
  const job = task cancelled();
  await delay(2);
  await job.cancel();
  console.log("cancelled");
  return 0;
}
