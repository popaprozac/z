import { thread } from "std/thread";

@thread(main)
function publishedValue(): i32 {
  return 42;
}

@thread(main)
async function main(): i32 {
  const job = thread.spawn(
    move (): i32 => publishedValue()
  );
  return await job;
}
