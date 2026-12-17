import { thread } from "std/thread";

@thread(main)
function publish(value: i32): i32 {
  return value + 2;
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): i32 => {
    return await on thread.main publish(40);
  });
  const result = await worker;
  return result == 42 ? 0 : 1;
}
