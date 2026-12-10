import console from "std/console";
import { TaskScope } from "std/async";
import { thread } from "std/thread";
import { delay } from "std/time";

// An app object owns a TaskScope, and handlers hand their work to a helper
// that schedules it on main. Native only: Stage 0 makes a TaskScope only in an
// async function and asks for a binding for a discarded TaskControl.

class Holder {
  tasks: TaskScope;
  constructor(tasks: TaskScope) { this.tasks = tasks; }
}

class Owner {
  tasks: TaskScope;
  constructor() { this.tasks = new TaskScope(); }
}

class Slot on thread.main {
  text: String;
  constructor() { this.text = ""; }
}

async function fetchName(id: i32): String throws String {
  await delay(10);
  if (id < 0) throw "no such user";
  return "Ada";
}

async function loadName(slot: Slot, id: i32): void on thread.main {
  const loaded = attempt await fetchName(id);
  match (loaded) {
    success(name) => slot.text = name;
    failure(reason) => slot.text = `failed: ${reason}`;
  }
}

// A callable that runs on main may be captured into work scheduled from main.
function spawnIn(tasks: TaskScope, work: async () => void on thread.main): void on thread.main {
  tasks.schedule(thread.main, async move (): void => await work());
}

function press(tasks: TaskScope, slot: Slot, id: i32): void on thread.main {
  spawnIn(tasks, async move (): void => await loadName(slot, id));
}

async function main(): i32 {
  // A class field holds a scope, passed in or made by the constructor.
  const holder = new Holder(new TaskScope());
  holder.tasks.schedule(thread.main, (): void => {
    console.log("held job ran");
  });
  await holder.tasks.close();
  const owner = new Owner();
  const owned = owner.tasks.schedule(thread.main, (): void => {
    console.log("owned job ran");
  });
  if (owned.accepted) console.log("owned accepted");
  await owner.tasks.close();

  // A placed block lends the scope and a main-isolated class on.
  const tasks = new TaskScope();
  const good = new Slot();
  const bad = new Slot();
  await on thread.main using (in tasks, in good, in bad) {
    press(tasks, good, 1);
    press(tasks, bad, -1);
  }
  await tasks.close();
  await on thread.main using (in good, in bad) {
    console.log(good.text);
    console.log(bad.text);
  }
  return 0;
}
