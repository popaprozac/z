import { delay } from "std/time";
import { thread } from "std/thread";

@thread(main)
async function publish(value: i32): i32 {
  if (value > 0) {
    await delay(1);
  }
  return value;
}

async function invoke(): i32 {
  return await on thread.main publish(42);
}

@thread(main)
async function main(): i32 {
  return await invoke();
}
