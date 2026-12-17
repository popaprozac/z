import console from "std/console";
import { scheduler } from "std/async";
import { thread } from "std/thread";

struct SuspendedOwner {
  marker: i32;

  deinit {
    console.log(`released ${this.marker}`);
  }
}

type AsyncInspect =
  @thread(any) async (in value: SuspendedOwner) => void;

async function main(): i32 {
  const owner = SuspendedOwner({ marker: 42 });
  const inspect: AsyncInspect =
    async (in value: SuspendedOwner) => await scheduler.yield();
  await inspect(in owner);
  return owner.marker - 42;
}
