import { TaskScope, scheduler } from "std/async";
import console from "std/console";
import { thread } from "std/thread";

// An expression-bodied async closure in generic code awaits a generic async
// function at the instance's types: each instance starts it through its own
// callable type.
class Label on thread.main { text: String; }

async function finish<T>(value: T, in name: String): void on thread.main {
  await scheduler.yield();
  const kept = value;
  await scheduler.yield();
  console.log(name);
}

function later<T>(tasks: TaskScope, value: T, name: String): void on thread.main {
  const started = tasks.schedule(thread.main, async move (): void => await finish<T>(value, in name));
}

class Queue on thread.main {
  tasks: TaskScope;

  function add<T>(value: T, name: String): void {
    const started = this.tasks.schedule(thread.main, async move (): void => await finish<T>(value, in name));
  }
}

function main(): i32 on thread.main {
  const tasks = new TaskScope();
  later<i32>(tasks, 2, "number");
  later<String>(tasks, "text", "string");
  later<Label>(tasks, new Label({ text: "label" }), "class");
  const queue = new Queue({ tasks: tasks });
  queue.add<i32>(3, "method number");
  queue.add<Label>(new Label({ text: "other" }), "method class");
  const left = thread.drainMain();
  return 0;
}
