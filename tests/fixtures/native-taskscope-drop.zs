import console from "std/console";
import { TaskControl, TaskScope } from "std/async";
import { thread } from "std/thread";
import { delay } from "std/time";

// Dropping the last reference to a TaskScope cancels and joins it. The slow
// jobs below would take two minutes; each drop cancels them, so they never
// print. Native only: Stage 0 makes a TaskScope only in an async function.

class Holder {
  tasks: TaskScope;
  constructor() { this.tasks = new TaskScope(); }
}

function slowJob(tasks: TaskScope, label: String): void {
  tasks.schedule(thread.main, async move (): void => {
    await delay(120000);
    console.log(`${label} finished`);
  });
}

function dropLocal(): void on thread.main {
  const tasks = new TaskScope();
  slowJob(tasks, "local slow job");
  tasks.schedule(thread.main, (): void => {
    console.log("quick job ran");
  });
  console.log("dropping a local scope");
}

function dropHolder(): void on thread.main {
  const holder = new Holder();
  slowJob(holder.tasks, "held slow job");
  console.log("dropping a holder");
}

// A scope whose jobs are done drops without waiting for anything.
function dropIdle(): void on thread.main {
  const tasks = new TaskScope();
  tasks.schedule(thread.main, (): void => {
    console.log("idle job ran");
  });
  console.log("dropping an idle scope");
}

// A control outlives its scope: the operation it names is over.
function keepControl(): TaskControl on thread.main {
  const tasks = new TaskScope();
  const control = tasks.schedule(thread.main, async move (): void => {
    await delay(120000);
    console.log("controlled slow job finished");
  });
  if (control.accepted) console.log("control accepted");
  slowJob(tasks, "second slow job");
  console.log("dropping a scope with a control kept");
  return control;
}

function main(): i32 {
  dropLocal();
  console.log("local dropped");
  dropHolder();
  console.log("holder dropped");
  dropIdle();
  console.log("idle dropped");
  const control = keepControl();
  if (control.requestCancel()) console.log("cancel requested after the drop");
  else console.log("nothing left to cancel");
  return 0;
}
