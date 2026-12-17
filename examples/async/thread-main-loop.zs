// A dedicated worker owns the cancellable waits and loop repetition while
// each condition check and synchronous publication segment executes on main.

import console from "std/console";
import { delay } from "std/time";
import { thread } from "std/thread";

@thread(main)
async function publishProgress(stepCount: i32): i32 {
  let completed = 0;
  while (completed < stepCount) {
    completed = completed + 1;
    await delay(10);
    console.log(`published progress ${completed}/${stepCount} on main`);
  }
  return completed;
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): i32 => {
    return await publishProgress(3);
  });
  const completed = await worker;
  return completed == 3 ? 0 : 1;
}
