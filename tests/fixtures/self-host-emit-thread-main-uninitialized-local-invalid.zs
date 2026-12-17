import { delay } from "std/time";
import { thread } from "std/thread";

@thread(main)
async function publish(): i32 {
  let staged: i32;
  await delay(1);
  staged = 42;
  return staged;
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): i32 => {
    return await on thread.main publish();
  });
  return await worker;
}
