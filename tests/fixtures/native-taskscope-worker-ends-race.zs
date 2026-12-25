import console from "std/console";
import { TaskControl, TaskScope } from "std/async";
import { Channel, Sender } from "std/channel";
import { thread } from "std/thread";
import { delay } from "std/time";

// Main schedules onto a scope a worker made, and asks to cancel what it
// scheduled, while the worker ends and closes the scope. Each schedule either
// lands before the close and its operation is waited for, or after and is
// refused. Native only.

// Slot 0 counts sync operations that ran, slot 1 parked ones that started,
// slot 2 parked ones that unwound.
@raw(c)
function tally(slot: i32, add: i32): i32 {
  static int counts[3];
  return __atomic_add_fetch(&counts[slot], add, __ATOMIC_ACQ_REL);
}

struct Unwind {
  deinit { tally(2, 1); }
}

function make(): TaskScope {
  return new TaskScope();
}

async function hand(scopes: Sender<TaskScope>): i32 {
  const tasks = make();
  match (attempt await scopes.send(move tasks)) {
    success => {}
    failure(_) => return 0;
  }
  return 1;
}

function scheduleRun(tasks: TaskScope): boolean {
  return tasks.schedule(thread.main, (): void => { tally(0, 1); }).accepted;
}

function scheduleParked(tasks: TaskScope): TaskControl {
  return tasks.schedule(thread.main, async (): void => {
    const unwind = Unwind();
    tally(1, 1);
    await delay(60000);
    console.log("a parked operation resumed");
  });
}

struct Counts {
  runs: i32;
  parked: i32;
  cancelled: i32;
}

// Every accepted parked operation must be cancelled for the worker to end.
function race(tasks: TaskScope): Counts {
  let counts = Counts({ runs: 0, parked: 0, cancelled: 0 });
  let index = 0;
  while (index < 200) {
    if (scheduleRun(tasks)) counts.runs = counts.runs + 1;
    const control = scheduleParked(tasks);
    if (control.accepted) {
      counts.parked = counts.parked + 1;
      if (control.requestCancel()) counts.cancelled = counts.cancelled + 1;
    }
    index = index + 1;
  }
  return counts;
}

@thread(main)
async function main(): i32 {
  const { sender, receiver } = Channel<TaskScope>.bounded(1);
  const worker = thread.spawn(async move (): i32 => await hand(move sender));
  let counts = Counts({ runs: 0, parked: 0, cancelled: 0 });
  let handed = 0;
  match (await receiver.receive()) {
    some(tasks) => {
      counts = race(tasks);
      // Letting go of the scope here would cancel what has not run yet.
      handed = await worker;
    }
    none => {}
  }
  const settled = tally(0, 0) == counts.runs && counts.cancelled == counts.parked
    && tally(2, 0) == tally(1, 0) && tally(1, 0) <= counts.parked;
  console.log(`handed ${handed}, every accepted operation ran or unwound ${settled}`);
  return 0;
}
