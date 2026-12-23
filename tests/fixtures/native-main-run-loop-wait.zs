// A plain `async function main`, no AppKit loop, in a program that imports
// Objective-C: while main waits for Z work, Apple's main run loop runs, so a
// main-queue block and a main-run-loop timer deliver values main awaits.
// Delays and wakes from other threads still reach main. Native only.
import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { Channel } from "std/channel";
import { thread } from "std/thread";
import { delay, sleep } from "std/time";

// A block on the main queue sends the value this awaits.
@thread(main)
async function fromMainQueue(): i64 {
  const { sender, receiver } = Channel<i64>.oneshot();
  AppKit.NSOperationQueue.mainQueue.addOperationWithBlock(move (): void => {
    match (attempt sender.send(42)) {
      success => {}
      failure(_) => console.log("the main-queue send failed");
    }
  });
  const got = await receiver.receive();
  return match (got) {
    some(value) => value;
    none => -1;
  };
}

// A timer on the main run loop sends it.
@thread(main)
async function fromRunLoopTimer(): i64 {
  const { sender, receiver } = Channel<i64>.oneshot();
  const timer = AppKit.NSTimer.scheduledTimerWithTimeInterval(0.01, repeats: false,
    block: move (fired): void => {
      match (attempt sender.send(7)) {
        success => {}
        failure(_) => console.log("the timer send failed");
      }
    });
  const got = await receiver.receive();
  timer.invalidate();
  return match (got) {
    some(value) => value;
    none => -1;
  };
}

@thread(main)
async function onMain(value: i64): i64 {
  await delay(1);
  return value + 1;
}

// A worker hops to main's executor and sends from its own thread while main
// waits on a delay, then on the receive.
async function fromWorker(): i64 {
  const { sender, receiver } = Channel<i64>.oneshot();
  const worker = thread.spawn(async move (): i64 => {
    const hopped = await onMain(8);
    sleep(5);
    return match (attempt sender.send(hopped)) {
      success => hopped;
      failure(_) => -1;
    };
  });
  await delay(5);
  const got = await receiver.receive();
  const sent = await worker;
  return match (got) {
    some(value) => value == sent ? value : -2;
    none => -1;
  };
}

async function main(): i32 {
  console.log(`main queue sent ${await fromMainQueue()}`);
  console.log(`run-loop timer sent ${await fromRunLoopTimer()}`);
  console.log(`worker sent ${await fromWorker()}`);
  return 0;
}
