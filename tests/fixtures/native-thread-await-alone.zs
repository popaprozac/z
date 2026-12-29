import console from "std/console";
import { thread } from "std/thread";

// Awaits a thread and uses nothing else of the async runtime.

async function main(): i32 {
  const worker = thread.spawn((): i32 => 7);
  const value = await worker;
  console.log(`worker got ${value}`);
  return 0;
}
