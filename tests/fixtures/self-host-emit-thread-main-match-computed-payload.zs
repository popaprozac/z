import console from "std/console";
import { delay } from "std/time";
import { thread } from "std/thread";

struct ComputedPayload {
  id: i32;

  deinit {
    console.log(`released computed match payload ${this.id}`);
  }
}

enum Route {
  publish ComputedPayload,
  idle,
}

function identity(route: Route): Route {
  return route;
}

@thread(main)
async function publish(route: Route): i32 {
  match (identity(route)) {
    publish(payload) => {
      const before = payload.id;
      await delay(1);
      return payload.id == before ? payload.id : 0;
    }
    idle => {
      return 0;
    }
  }
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): i32 => {
    const payload = ComputedPayload({ id: 42 });
    const route = Route.publish(move payload);
    return await on thread.main publish(move route);
  });
  const result = await worker;
  return result == 42 ? 0 : 1;
}
