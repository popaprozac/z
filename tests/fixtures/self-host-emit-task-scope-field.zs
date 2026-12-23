import { TaskScope } from "std/async";
import { thread } from "std/thread";

@thread(main)
class Runtime {
  readonly updates: TaskScope;
}

@thread(main)
function inspect(in runtime: Runtime): i32 {
  const updates = runtime.updates;
  return 1;
}

async function complete(): void {
  return;
}

@thread(main)
async function main(): i32 {
  const runtime = new Runtime({ updates: new TaskScope() });
  const result = inspect(in runtime) + inspect(in runtime) - 2;
  const updates = runtime.updates;
  const control = updates.schedule(
    thread.main,
    async move (): void => await complete()
  );
  const accepted: boolean = control.accepted;
  await updates.close();
  return result + (accepted ? 0 : 1);
}
