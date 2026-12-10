// Dropping a TaskScope while AppKit's run loop drives its executor. A worker
// thread puts the scope's wakes on the main dispatch queue: a scope dropped by
// its own job is then freed only after the wake that runs it returns.
import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { TaskScope } from "std/async";
import { thread } from "std/thread";
import { delay } from "std/time";

class Holder on thread.main {
  tasks: TaskScope;
  constructor() { this.tasks = new TaskScope(); }
}

function stopApp(): void on thread.main {
  const application = AppKit.NSApplication.sharedApplication;
  application.stop(null);
  const noModifiers = AppKit.NSEventModifierFlagCapsLock ^ AppKit.NSEventModifierFlagCapsLock;
  const wake = AppKit.NSEvent.otherEventWithType(
    AppKit.NSEventTypeApplicationDefined,
    location: AppKit.NSMakePoint(0, 0), modifierFlags: noModifiers,
    timestamp: 0, windowNumber: 0, context: null, subtype: 0, data1: 0, data2: 0
  );
  if (wake != null) application.postEvent(wake, atStart: true);
}

// Dropped while a job waits: the job is cancelled and joined at the drop.
// (Left running, it would finish inside a run-loop wake of its executor.)
function dropPending(): void on thread.main {
  const tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => {
    await delay(100);
    console.log("pending job finished");
  });
  console.log("dropping a scope with a pending job");
}

// After this returns, the short job holds the holder's last reference, so
// finishing it drops the scope from inside the scope's own work. The long
// job is cancelled then.
function dropFromOwnJob(): void on thread.main {
  const holder = new Holder();
  holder.tasks.schedule(thread.main, async move (): void => {
    await delay(120000);
    console.log("long job finished");
  });
  holder.tasks.schedule(thread.main, async move (): void => {
    const worker = thread.spawn(async move (): i32 => {
      await delay(20);
      return 7;
    });
    const value = await worker;
    const late = holder.tasks.schedule(thread.main, (): void => {
      console.log("late job ran");
    });
    if (late.accepted) console.log(`short job got ${value}`);
  });
}

function main(): i32 {
  dropPending();
  console.log("dropped");
  dropFromOwnJob();
  const stopper = new TaskScope();
  stopper.schedule(thread.main, async move (): void => {
    await delay(500);
    console.log("stopping");
    stopApp();
  });
  const application = AppKit.NSApplication.sharedApplication;
  application.setActivationPolicy(AppKit.NSApplicationActivationPolicyProhibited);
  application.run();
  console.log("run returned");
  return 0;
}
