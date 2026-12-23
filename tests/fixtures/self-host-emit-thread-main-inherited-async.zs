import { thread } from "std/thread";

@thread(main)
async function load(): i32 {
  return 42;
}

@thread(main)
async function main(): i32 {
  return await load() - 42;
}
