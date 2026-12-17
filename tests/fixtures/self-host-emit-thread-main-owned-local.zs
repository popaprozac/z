import { delay } from "std/time";
import { thread } from "std/thread";

function duplicate(in value: String): String {
  return value.copyBytes(0, value.byteLength);
}

@thread(main)
async function publish(value: String): String {
  const staged = duplicate(value);
  await delay(1);
  const completed = move staged;
  await delay(1);
  return move completed;
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): String => {
    const input = duplicate("owned frame");
    return await on thread.main publish(move input);
  });
  const result = await worker;
  return result == "owned frame" ? 0 : 1;
}
