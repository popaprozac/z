// A `thread.spawn` body runs on its new thread wherever it is written, even
// inside a closure scheduled on thread.main, so its `await` of a
// `@thread(main)` function hops back to main.
import console from "std/console";
import { TaskScope } from "std/async";
import { thread } from "std/thread";

@raw(c)
function onMain(): i64 {
  extern int pthread_main_np(void);
  return pthread_main_np();
}

@thread(main)
class Presenter {
  count: i64;

  function persisted(inout this, id: i64): void {
    this.count = id;
  }
}

@thread(main)
function markPersisted(inout presenter: Presenter, id: i64): i64 {
  presenter.persisted(id);
  return onMain() * 10 + presenter.count;
}

@thread(main)
async function run(updates: TaskScope): i32 {
  let presenter = new Presenter({ count: 0 });
  const control = updates.schedule(thread.main, async move (): void => {
    const worker = thread.spawn(async move (): i64 => {
      return await markPersisted(inout presenter, 7);
    });
    const persisted = await worker;
    console.log(`persisted ${persisted}`);
  });
  return 0;
}

async function main(): i32 {
  const updates = new TaskScope();
  const status = await run(updates);
  await updates.close();
  return status;
}
