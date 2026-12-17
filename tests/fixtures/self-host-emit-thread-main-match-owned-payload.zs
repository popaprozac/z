import { delay } from "std/time";
import { thread } from "std/thread";

enum Route {
  publish String,
  idle,
}

function duplicate(in value: String): String {
  return value.copyBytes(0, value.byteLength);
}

@thread(main)
async function publish(route: Route): String {
  match (route) {
    publish(value) => {
      const before = value.byteLength;
      await delay(1);
      if (value.byteLength != before) return duplicate("invalid");
      return value;
    }
    idle => {
      await delay(1);
      return duplicate("idle");
    }
  }
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): String => {
    const payload = duplicate("owned match payload");
    const route = Route.publish(move payload);
    return await on thread.main publish(move route);
  });
  const result = await worker;
  return result == "owned match payload" ? 0 : 1;
}
