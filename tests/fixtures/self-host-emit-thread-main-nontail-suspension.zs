import { delay } from "std/time";
import { thread } from "std/thread";

@thread(main)
async function publish(value: i32): i32 {
  await delay(1);
  return value;
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): i32 => {
    const published = await on thread.main publish(40);
    return published + 2;
  });
  return (await worker) - 42;
}
