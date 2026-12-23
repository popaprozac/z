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

@thread(main)
class Slot {
  text: String;
  constructor() { this.text = ""; }
}

async function fetchName(id: i32): String throws String {
  await delay(10);
  if (id < 0) throw "no such user";
  return "Ada";
}

@thread(main)
async function loadName(slot: Slot, id: i32): void {
  const loaded = attempt await fetchName(id);
  match (loaded) {
    success(name) => slot.text = name;
    failure(reason) => slot.text = `failed: ${reason}`;
  }
}

// A callable that runs on main may be captured into work scheduled from main.
@thread(main)
function spawnIn(tasks: TaskScope, work: @thread(main) async () => void): void {
  tasks.schedule(thread.main, async move (): void => await work());
}

@thread(main)
function press(tasks: TaskScope, slot: Slot, id: i32): void {
  spawnIn(tasks, async move (): void => await loadName(slot, id));
}

@thread(main)
function pressBoth(in tasks: TaskScope, in good: Slot, in bad: Slot): void {
  press(tasks, good, 1);
  press(tasks, bad, -1);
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

  // A @thread(main) function borrows the scope and main-isolated classes and
  // lends them on.
  const tasks = new TaskScope();
  const good = new Slot();
  const bad = new Slot();
  pressBoth(in tasks, in good, in bad);
  await tasks.close();
  console.log(good.text);
  console.log(bad.text);
  return 0;
}
