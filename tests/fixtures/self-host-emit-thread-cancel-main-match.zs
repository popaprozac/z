import console from "std/console";
import { delay, sleep } from "std/time";
import { thread } from "std/thread";

struct MatchFrameResource {
  message: String;

  @thread(any)
  deinit {
    console.log(`released ${this.message}`);
  }
}

enum Route {
  publish MatchFrameResource,
  idle,
}

function duplicate(in value: String): String {
  return value.copyBytes(0, value.byteLength);
}

function identity(route: Route): Route {
  return route;
}

@thread(main)
async function publish(route: Route): i32 {
  match (identity(route)) {
    publish(staged) => {
      console.log("entered match main segment");
      await delay(1000);
      console.log("unexpected match continuation resume");
      return staged.message.byteLength == 0 ? 1 : 42;
    }
    idle => {
      return 0;
    }
  }
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): i32 => {
    const resource = MatchFrameResource({
      message: duplicate("match payload frame"),
    });
    const route = Route.publish(move resource);
    return await publish(move route);
  });
  sleep(10);
  await worker.cancel();
  return 0;
}
