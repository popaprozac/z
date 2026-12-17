import { delay } from "std/time";
import { thread } from "std/thread";

@thread(main)
async function publish(value: i32): i32 {
  await delay(1);
  return value + 2;
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): i32 => {
    return await on thread.main publish(40);
  });
  const value = await worker;
  return value - 42;
}
