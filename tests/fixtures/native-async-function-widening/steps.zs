import { scheduler } from "std/async";

export async function fetch(): i32 {
  await scheduler.yield();
  return 41;
}

export async function count(): i32 {
  return 12;
}
