import console from "std/console";
import { delay } from "std/time";

// Waits for a timer and uses nothing else of the async runtime.

async function main(): i32 {
  await delay(1);
  console.log("delayed");
  return 0;
}
