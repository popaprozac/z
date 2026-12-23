// Under AppKit's run loop: a `@thread(main)` function awaits a channel
// receive, and an Objective-C block the main queue runs later answers it
// through a SyncSender. Another receive waits on a channel nobody sends to
// and is cancelled while it waits.
import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { Channel } from "std/channel";
import { TaskControl, TaskScope } from "std/async";
import { thread } from "std/thread";
import { delay } from "std/time";
import objc from "std/objc";

@thread(main)
function stopApp(): void {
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

// The delay usually resumes it from AppKit's run loop. If the delay has
// already elapsed, it goes on inside the schedule call in `main`.
@thread(main)
async function ask(): i64 {
  await delay(1);
  const { sender, receiver } = Channel<i64>.bounded(1);
  const answered = sender.sync();
  AppKit.NSOperationQueue.mainQueue.addOperationWithBlock(move (): void => {
    const sent = attempt answered.send(42);
    match (sent) {
      success => {}
      failure(_) => {}
    }
  });
  const got = await receiver.receive();
  return match (got) {
    some(answer) => answer;
    none => -1;
  };
}

// Its sender stays alive in the frame: only cancellation ends the receive.
@thread(main)
async function waitUnanswered(): void {
  const { sender, receiver } = Channel<i64>.bounded(1);
  const got = await receiver.receive();
  match (got) {
    some(_) => console.log("unanswered receive got a value");
    none => console.log("unanswered receive closed");
  }
}

// A helper, since the native compiler does not yet lower a closure inside an
// `objc.pool` closure that captures what the pool's closure captured.
function scheduleAsk(tasks: TaskScope, unanswered: TaskControl): void {
  tasks.schedule(thread.main, async move (): void => {
    const answer = await ask();
    console.log(`answer ${answer}`);
    unanswered.requestCancel();
    stopApp();
  });
}

function main(): i32 {
  const tasks = new TaskScope();
  const unanswered = tasks.schedule(thread.main, async move (): void => await waitUnanswered());
  // Scheduling on main runs the task here until it waits, outside any pool
  // AppKit drains. This pool releases what it autoreleases, such as the
  // operation that holds the sender, so only the main queue keeps it.
  objc.pool((): void => {
    scheduleAsk(tasks, unanswered);
  });
  const application = AppKit.NSApplication.sharedApplication;
  application.setActivationPolicy(AppKit.NSApplicationActivationPolicyProhibited);
  application.run();
  console.log("run returned");
  return 0;
}
