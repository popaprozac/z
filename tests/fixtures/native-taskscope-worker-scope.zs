import console from "std/console";
import { TaskControl, TaskScope } from "std/async";
import { Channel, Sender } from "std/channel";
import { thread } from "std/thread";
import { delay } from "std/time";

// A worker makes a TaskScope on its own executor and hands main the scope and
// a control for each operation. Main schedules more and asks to cancel them
// while the worker runs them, closes the scope, and returns. Built with
// sanitizers, this checks that only the worker runs its executor, up to the
// moment it returns. Native only.

// Slot 0 counts parked operations that started, slot 1 those that unwound.
@raw(c)
function tally(slot: i32, add: i32): i32 {
  static int counts[2];
  return __atomic_add_fetch(&counts[slot], add, __ATOMIC_ACQ_REL);
}

struct Unwind {
  deinit { tally(1, 1); }
}

async function own(controls: Sender<TaskControl>, scopes: Sender<TaskScope>): i32 {
  const tasks = new TaskScope();
  const shared = tasks;
  match (attempt await scopes.send(move shared)) {
    success => {}
    failure(_) => return 0;
  }
  let index = 0;
  while (index < 10) {
    const quick = tasks.schedule(thread.main, (): void => {});
    match (attempt await controls.send(move quick)) {
      success => {}
      failure(_) => return 0;
    }
    // Runs until main cancels it.
    const parked = tasks.schedule(thread.main, async (): void => {
      const unwind = Unwind();
      tally(0, 1);
      await delay(60000);
      console.log("a parked operation resumed");
    });
    match (attempt await controls.send(move parked)) {
      success => {}
      failure(_) => return 0;
    }
    index = index + 1;
  }
  controls.close();
  await tasks.close();
  return index;
}

// Main's operations on the worker's scope run to their end.
function scheduleOnto(tasks: TaskScope): i32 {
  let accepted = 0;
  let index = 0;
  while (index < 5) {
    if (tasks.schedule(thread.main, (): void => {}).accepted) accepted = accepted + 1;
    index = index + 1;
  }
  return accepted;
}

// Of the worker's operations, only the parked ones are sure to be live when
// main asks.
@thread(main)
async function round(): i32 {
  const { sender, receiver } = Channel<TaskControl>.bounded(4);
  const scopeChannel = Channel<TaskScope>.bounded(1);
  const scopes = scopeChannel.sender;
  const worker = thread.spawn(async move (): i32 => await own(move sender, move scopes));
  let accepted = 0;
  match (await scopeChannel.receiver.receive()) {
    some(tasks) => accepted = scheduleOnto(tasks);
    none => {}
  }
  let requested = 0;
  let parked = false;
  let open = true;
  while (open) {
    match (await receiver.receive()) {
      some(control) => {
        if (control.requestCancel() && parked) requested = requested + 1;
        parked = !parked;
      }
      none => open = false;
    }
  }
  const owned = await worker;
  return owned == 10 && accepted == 5 ? requested : -1000;
}

@thread(main)
async function main(): i32 {
  let requested = 0;
  let rounds = 0;
  while (rounds < 20) {
    requested = requested + await round();
    rounds = rounds + 1;
  }
  // A parked operation cancelled before it reached main never started.
  console.log(`requested ${requested}, every started one unwound ${tally(1, 0) == tally(0, 0)}`);
  return 0;
}
