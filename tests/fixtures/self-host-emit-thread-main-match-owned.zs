import console from "std/console";
import { delay } from "std/time";
import { thread } from "std/thread";

struct BranchResource {
  id: i32;

  deinit {
    console.log(`released match branch ${this.id}`);
  }
}

enum Route {
  release BranchResource,
  idle,
}

@thread(main)
async function publish(route: Route): i32 {
  match (route) {
    release(resource) => {
      const before = resource.id;
      await delay(1);
      return resource.id == before ? resource.id : 0;
    }
    idle => {
      await delay(1);
      return 0;
    }
  }
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): i32 => {
    const resource = BranchResource({ id: 42 });
    const route = Route.release(move resource);
    return await on thread.main publish(move route);
  });
  const result = await worker;
  return result == 42 ? 0 : 1;
}
