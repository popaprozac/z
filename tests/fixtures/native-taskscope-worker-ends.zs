import console from "std/console";
import { TaskScope } from "std/async";
import { Channel, Sender } from "std/channel";
import { thread } from "std/thread";
import { delay } from "std/time";

// Scopes a worker makes without owning them, as a helper's result, inside
// another value, or in a class field, and sends to main. When the worker
// ends, it closes them: it waits for their operations, or cancels them if it
// was cancelled or failed, and later schedules are refused. Native only.

// Slot 0 counts operations that ran to their end, slot 1 parked ones that
// started, slot 2 parked ones that unwound.
@raw(c)
function tally(slot: i32, add: i32): i32 {
  static int counts[3];
  return __atomic_add_fetch(&counts[slot], add, __ATOMIC_ACQ_REL);
}

struct Unwind {
  deinit { tally(2, 1); }
}

struct Holder {
  tasks: TaskScope;
}

class App {
  tasks: TaskScope;
  constructor() {
    this.tasks = new TaskScope();
  }
}

struct WorkError {
  code: i32;
}

function make(): TaskScope {
  return new TaskScope();
}

function finish(tasks: TaskScope): void {
  tasks.schedule(thread.main, async (): void => {
    await delay(20);
    tally(0, 1);
  });
}

function park(tasks: TaskScope): void {
  tasks.schedule(thread.main, async (): void => {
    const unwind = Unwind();
    tally(1, 1);
    await delay(60000);
    console.log("a parked operation resumed");
  });
}

function accepted(tasks: TaskScope): boolean {
  return tasks.schedule(thread.main, (): void => { tally(0, 1); }).accepted;
}

// The worker returns while the operation it scheduled still runs.
async function handHelper(scopes: Sender<TaskScope>): i32 {
  const tasks = make();
  finish(tasks);
  match (attempt await scopes.send(move tasks)) {
    success => {}
    failure(_) => return 0;
  }
  return 1;
}

async function handHolder(holders: Sender<Holder>): i32 {
  const holder = Holder({ tasks: new TaskScope() });
  finish(holder.tasks);
  match (attempt await holders.send(holder)) {
    success => {}
    failure(_) => return 0;
  }
  return 1;
}

// The worker drops the object; main keeps its scope.
async function handApp(scopes: Sender<TaskScope>): i32 {
  const app = new App();
  finish(app.tasks);
  const tasks = app.tasks;
  match (attempt await scopes.send(move tasks)) {
    success => {}
    failure(_) => return 0;
  }
  return 1;
}

// Cancelled, the worker cancels the operation it would otherwise wait for.
async function handParked(scopes: Sender<TaskScope>): i32 {
  const tasks = make();
  park(tasks);
  match (attempt await scopes.send(move tasks)) {
    success => {}
    failure(_) => return 0;
  }
  await delay(60000);
  return 1;
}

@thread(main)
async function helperScope(): void {
  const { sender, receiver } = Channel<TaskScope>.bounded(1);
  const worker = thread.spawn(async move (): i32 => await handHelper(move sender));
  const handed = await worker;
  match (await receiver.receive()) {
    some(tasks) => {
      console.log(`helper: handed ${handed}, ran ${tally(0, 0)}, accepted after ${accepted(tasks)}`);
      await tasks.close();
    }
    none => console.log("helper: no scope");
  }
}

@thread(main)
async function holderScope(): void {
  const { sender, receiver } = Channel<Holder>.bounded(1);
  const worker = thread.spawn(async move (): i32 => await handHolder(move sender));
  const handed = await worker;
  match (await receiver.receive()) {
    some(holder) => console.log(`holder: handed ${handed}, ran ${tally(0, 0)}, accepted after ${accepted(holder.tasks)}`);
    none => console.log("holder: no scope");
  }
}

@thread(main)
async function appScope(): void {
  const { sender, receiver } = Channel<TaskScope>.bounded(1);
  const worker = thread.spawn(async move (): i32 => await handApp(move sender));
  const handed = await worker;
  match (await receiver.receive()) {
    some(tasks) => console.log(`class: handed ${handed}, ran ${tally(0, 0)}, accepted after ${accepted(tasks)}`);
    none => console.log("class: no scope");
  }
}

@thread(main)
async function cancelledWorker(): void {
  const { sender, receiver } = Channel<TaskScope>.bounded(1);
  const worker = thread.spawn(async move (): i32 => await handParked(move sender));
  match (await receiver.receive()) {
    some(tasks) => {
      while (tally(1, 0) < 1) {
        await delay(1);
      }
      await worker.cancel();
      console.log(`cancelled: unwound ${tally(2, 0)}, accepted after ${accepted(tasks)}`);
    }
    none => console.log("cancelled: no scope");
  }
}

@thread(main)
async function failedWorker(): void {
  const { sender, receiver } = Channel<TaskScope>.bounded(1);
  const worker = thread.spawn(async move (): i32 throws WorkError => {
    const tasks = make();
    park(tasks);
    match (attempt await sender.send(move tasks)) {
      success => {}
      failure(_) => return 0;
    }
    while (tally(1, 0) < 2) {
      await delay(1);
    }
    throw WorkError({ code: 7 });
  });
  match (await receiver.receive()) {
    some(tasks) => {
      match (attempt await worker) {
        success(_) => console.log("failed: worker succeeded");
        failure(error) => console.log(`failed: code ${error.code}, unwound ${tally(2, 0)}, accepted after ${accepted(tasks)}`);
      }
    }
    none => console.log("failed: no scope");
  }
}

function check(code: i32): i32 throws WorkError {
  if (code != 0) throw WorkError({ code });
  return code;
}

// A failure returned as a value is not a failed worker: it waits.
@thread(main)
async function returnedFailure(): void {
  const { sender, receiver } = Channel<TaskScope>.bounded(1);
  const worker = thread.spawn(async move (): Result<i32, WorkError> => {
    const tasks = make();
    finish(tasks);
    match (attempt await sender.send(move tasks)) {
      success => {}
      failure(_) => return attempt check(0);
    }
    return attempt check(7);
  });
  const returned = await worker;
  match (await receiver.receive()) {
    some(tasks) => {
      match (returned) {
        success(_) => console.log("returned: worker succeeded");
        failure(error) => console.log(`returned: code ${error.code}, ran ${tally(0, 0)}, accepted after ${accepted(tasks)}`);
      }
    }
    none => console.log("returned: no scope");
  }
}

@thread(main)
async function main(): i32 {
  await helperScope();
  await holderScope();
  await appScope();
  await cancelledWorker();
  await failedWorker();
  await returnedFailure();
  return 0;
}
