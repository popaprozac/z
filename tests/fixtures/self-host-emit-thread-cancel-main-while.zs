import console from "std/console";
import { Channel, SyncSender } from "std/channel";
import { delay } from "std/time";
import { thread } from "std/thread";

struct LoopResource {
  id: i32;

  deinit {
    console.log(`released loop frame ${this.id}`);
  }
}

async function publish(entered: SyncSender<boolean>): i32 on thread.main {
  let iteration = 0;
  while (iteration < 2) {
    iteration = iteration + 1;
    const resource = LoopResource({ id: iteration });
    console.log("entered loop main segment");
    // Tells main the loop holds its resource, so the cancel finds it parked
    // in the delay below rather than racing the hop that brings it here.
    const signalled = attempt entered.send(true);
    await delay(1000);
    console.log("unexpected loop continuation resume");
  }
  return iteration;
}

async function main(): i32 on thread.main {
  const { sender, receiver } = Channel<boolean>.bounded(1);
  const entered = sender.sync();
  const waiting = receiver.sync();
  const worker = thread.spawn(async move (): i32 => {
    return await on thread.main publish(entered);
  });
  // The receive blocks, so it runs on its own thread: awaiting that thread
  // keeps main's executor free to run the loop the worker hops onto it.
  const gate = thread.spawn(move (): boolean => {
    return match (waiting.receive()) {
      some(_) => true;
      none => false;
    };
  });
  const ready = await gate;
  await worker.cancel();
  return ready ? 0 : 1;
}
