// Under AppKit's run loop: a `@thread(main)` function awaits a oneshot
// channel's value while an Objective-C completion block, run later by the
// main queue, sends it. The block runs on main too, so the await must leave
// main's run loop free.
import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { Channel } from "std/channel";
import { TaskScope } from "std/async";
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
  const { sender, receiver } = Channel<i64>.oneshot();
  AppKit.NSOperationQueue.mainQueue.addOperationWithBlock(move (): void => {
    const sent = attempt sender.send(42);
    match (sent) {
      success => console.log("the completion block sent 42");
      failure(_) => console.log("the oneshot send failed");
    }
  });
  const got = await receiver.receive();
  const after = await receiver.receive();
  match (after) {
    some(_) => return -2;
    none => {}
  }
  return match (got) {
    some(answer) => answer;
    none => -1;
  };
}

function main(): i32 {
  const tasks = new TaskScope();
  // Scheduling on main runs the task here until it waits, outside any pool
  // AppKit drains. This pool releases what it autoreleases, such as the
  // operation that holds the sender, so only the main queue keeps it.
  objc.pool((): void => {
    tasks.schedule(thread.main, async move (): void => {
      const answer = await ask();
      console.log(`answer ${answer}`);
      stopApp();
    });
  });
  const application = AppKit.NSApplication.sharedApplication;
  application.setActivationPolicy(AppKit.NSApplicationActivationPolicyProhibited);
  application.run();
  console.log("run returned");
  return 0;
}
