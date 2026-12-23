import console from "std/console";
import { TaskScope } from "std/async";
import { thread } from "std/thread";
import { delay } from "std/time";

// A TaskControl a call returns, read or cancelled where it stands, lives to
// the end of its statement and is released then, as a class temporary is
// (each leaked the control, and the scope's memory with it, before). Native
// only: Stage 0 makes a TaskScope only in an async function.

function submit(tasks: TaskScope, label: String): boolean {
  return tasks.schedule(thread.main, move (): void => console.log(`${label} ran`)).accepted;
}

function main(): i32 {
  const tasks = new TaskScope();
  if (tasks.schedule(thread.main, (): void => console.log("read job ran")).accepted) console.log("accepted");
  const helper = submit(tasks, "helper job");
  if (helper) console.log("helper accepted");
  else console.log("not helper accepted");
  const asked: boolean = tasks.schedule(thread.main, async move (): void => {
    await delay(120000);
    console.log("slow job finished");
  }).requestCancel();
  if (asked) console.log("cancel asked");
  else console.log("not cancel asked");
  const flagged: boolean = tasks.schedule(thread.main, (): void => console.log("flag job ran")).isCancellationRequested;
  if (flagged) console.log("flagged");
  else console.log("not flagged");
  tasks.schedule(thread.main, async move (): void => {
    if (tasks.schedule(thread.main, (): void => console.log("nested job ran")).accepted) console.log("nested accepted");
  });
  return 0;
}
