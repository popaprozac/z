import { delay } from "std/time";
import { thread } from "std/thread";

function duplicate(in value: String): String {
  return value.copyBytes(0, value.byteLength);
}

@thread(main)
async function publish(value: String): String {
  await delay(1);
  return value;
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): String => {
    const payload = duplicate("owned main result");
    return await on thread.main publish(move payload);
  });
  const value = await worker;
  return i32(value.byteLength) - 17;
}
