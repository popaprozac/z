import host from "./async-host-worker-wake.h";
import { TaskScope } from "std/async";
import { thread } from "std/thread";

@raw(c)
function waitForHost(): i32 { return z_test_wait_for_host(); }
@thread(main)
@raw(c)
function deliver(value: i32): void { z_test_deliver(value); }

@thread(main)
async function read(): void {
  const worker = thread.spawn((): i32 => waitForHost());
  const result = await worker;
  deliver(result);
}

@thread(main)
async function main(): i32 {
  const updates = new TaskScope();
  const control = updates.schedule(thread.main, async (): void => await read());
  await updates.close();
  return control.accepted ? 0 : 1;
}
