import console from "std/console";
import { TaskScope } from "std/async";
import { thread } from "std/thread";

// A scope that is never closed frees each operation as it finishes: memory
// follows live operations, and a control kept past the end of its operation
// names nothing left to cancel. Native only: Stage 0 makes a TaskScope only
// in an async function.

@thread(main)
function main(): i32 {
  const tasks = new TaskScope();
  const kept = tasks.schedule(thread.main, (): void => {});
  let round = 0;
  while (round < 10000) {
    tasks.schedule(thread.main, async (): void => {});
    round = round + 1;
  }
  console.log(`accepted ${kept.accepted}`);
  console.log(`cancel after the end ${kept.requestCancel()}`);
  console.log(`requested ${kept.isCancellationRequested}`);
  return 0;
}
