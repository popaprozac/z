import console from "std/console";
import { delay } from "std/time";

// An array lent as an `inout` Slice to an async callee: the caller holds the
// view until the callee is done, in its frame for an awaited call and until
// the join for a spawned one.

function calibrate(inout readings: Slice<i32>, adjustment: i32): void {
  let index: usize = 0;
  while (index < readings.length) {
    readings[index] = readings[index] + adjustment;
    index = index + 1;
  }
}

async function totalAfterDelay(readings: Slice<i32>): i32 {
  await delay(1);
  let total = 0;
  for (const reading of readings) {
    total = total + reading;
  }
  return total;
}

async function calibrateAfterDelay(inout readings: Slice<i32>, adjustment: i32): void {
  await delay(1);
  calibrate(inout readings, adjustment);
}

async function peek(readings: Slice<i32>): i32 {
  await delay(1);
  return readings[0];
}

async function slow(inout readings: Slice<i32>): void {
  readings[0] = 99;
  await delay(60000);
  readings[1] = 99;
}

// A caller that is not `main`: awaited and spawned lends of a fixed array
// and of a growable one, and a lend repeated in a loop.
async function worker(): i32 {
  let fixed = [10, 12, 18];
  let grown = Array<i32>(1, 2, 3, 4);
  await delay(1);
  await calibrateAfterDelay(inout fixed, 2);
  await calibrateAfterDelay(inout grown, 10);
  const first = await peek(fixed);
  async scope {
    const one = task calibrateAfterDelay(inout fixed, 100);
    const two = task calibrateAfterDelay(inout grown, 1000);
    console.log("both started");
    await one;
    await two;
  }
  grown.push(5);
  let round = 0;
  while (round < 2) {
    await calibrateAfterDelay(inout grown, 1);
    round = round + 1;
  }
  const fixedTotal = await totalAfterDelay(fixed);
  const grownTotal = await totalAfterDelay(grown);
  console.log(`first=${first} fixed=${fixedTotal} grown=${grownTotal} length=${grown.length}`);
  return 0;
}

async function small(): i32 {
  let readings = [1, 2, 3];
  await calibrateAfterDelay(inout readings, 5);
  const total = await totalAfterDelay(readings);
  return total;
}

// The child is cancelled while it holds the lend.
async function cancelled(): void {
  let readings = [1, 2, 3];
  async scope {
    const running = task slow(inout readings);
    await delay(5);
    await running.cancel();
  }
  console.log(`after cancel ${readings[0]} ${readings[1]} ${readings[2]}`);
}

async function main(): i32 {
  let readings = [10, 12, 18];
  await calibrateAfterDelay(inout readings, 2);
  console.log(`main ${await totalAfterDelay(readings)}`);
  const status = await worker();
  console.log(`small ${await small()}`);
  await cancelled();
  return status;
}
