import console from "std/console";
import { delay } from "std/time";
import { thread } from "std/thread";

@thread(main)
async function announce(value: i32): void {
  console.log(`announce ${value}`);
}

@thread(main)
async function printNote(value: i32): void {
  console.log(`note ${value}`);
}

@thread(main)
async function printBlock(label: String, answer: i32): void {
  console.log(`${label} block ${answer}`);
}

@thread(main)
async function finishChild(): void {
  await delay(2);
  console.log("async child done");
}

@thread(main)
async function nextSeed(seed: i32): i32 {
  await delay(1);
  return seed + 1;
}

@thread(main)
async function printStatementChild(): void {
  console.log("statement child");
}

async function note(value: i32): i32 {
  task printNote(value);
  await delay(1);
  return value + 1;
}

async function main(): i32 {
  // A synchronous worker: its main children are joined before it completes.
  const label = "sync";
  const first = thread.spawn(move (): i32 => {
    const answer = 42;
    task printBlock(copy label, answer);
    task announce(answer);
    return answer;
  });
  const firstValue = await first;
  console.log(`first ${firstValue}`);

  // An async worker spawns a main child that is still waiting when the worker
  // returns, and joins it on exit. The child is spawned after the worker's last
  // print, so the two threads' lines cannot change order between runs.
  const second = thread.spawn(async (): i32 => {
    const noted = await note(7);
    console.log(`worker noted ${noted}`);
    task finishChild();
    return noted;
  });
  const secondValue = await second;
  console.log(`second ${secondValue}`);

  // `main` spawns children of @thread(main) functions on its own executor.
  const seed = 5;
  const child = task nextSeed(seed);
  task printStatementChild();
  const result = await child;
  console.log(`result ${result}`);
  return firstValue + secondValue + result - 56;
}
