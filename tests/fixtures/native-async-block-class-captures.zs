// A scheduled block captures main-bound classes, a generic instance among
// them, and awaits main-bound async functions with them. The first type
// here is main-bound: the block's frame is a free function, which takes no
// type's executor.
import console from "std/console";
import { thread } from "std/thread";
import { TaskControl, TaskScope } from "std/async";

class Counter on thread.main {
  count: i32;
}

class Box<T> on thread.main {
  value: T;
}

async function show(box: Box<i32>): i32 on thread.main {
  return box.value;
}

async function bump(counter: Counter): i32 on thread.main {
  return counter.count + 1;
}

function begin(tasks: TaskScope, box: Box<i32>, counter: Counter): TaskControl on thread.main {
  const held = box;
  const tally = counter;
  return tasks.schedule(thread.main, async move (): void => {
    const got = await show(held);
    const next = await bump(tally);
    console.log(`got ${got}, next ${next}`);
  });
}

function setup(tasks: TaskScope): void on thread.main {
  const box = new Box<i32>({ value: 7 });
  const counter = new Counter({ count: 41 });
  const control = begin(tasks, box, counter);
  const accepted: boolean = control.accepted;
  console.log(`accepted ${accepted}`);
}

async function run(): i32 on thread.main {
  const tasks = new TaskScope();
  setup(tasks);
  await tasks.close();
  return 0;
}

async function main(): i32 {
  return await on thread.main run();
}
