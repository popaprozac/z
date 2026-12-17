import { delay } from "std/time";
import { thread } from "std/thread";

@thread(main)
async function publish(value: i32): i32 {
  if (value > 0) {
    if (value > 1) {
      await delay(1);
    }
  }
  return value;
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): i32 => {
    return await on thread.main publish(42);
  });
  return await worker;
}
