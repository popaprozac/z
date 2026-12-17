import console from "std/console";
import { Channel, SyncSender } from "std/channel";
import { delay } from "std/time";
import { thread } from "std/thread";

struct PublishError {
  message: String;
}

struct FrameResource {
  message: String;

  deinit {
    console.log(`released ${this.message}`);
  }
}

function duplicate(in value: String): String {
  return value.copyBytes(0, value.byteLength);
}

async function publish(
  value: String,
  shouldFail: boolean,
  entered: SyncSender<boolean>
): String throws PublishError on thread.main {
  if (shouldFail) {
    const staged = FrameResource({ message: move value });
    console.log("entered main segment");
    // Tells main the segment holds its resource, so the cancel finds it
    // parked in the delay below rather than racing the hop that brings it here.
    const signalled = attempt entered.send(true);
    await delay(1000);
    console.log("unexpected suspended continuation resume");
    throw PublishError({ message: duplicate("cancelled publish") });
  }
  return value;
}

async function main(): i32 on thread.main {
  const { sender, receiver } = Channel<boolean>.bounded(1);
  const entered = sender.sync();
  const waiting = receiver.sync();
  const worker = thread.spawn(
    async move (): String throws PublishError => {
      const payload = duplicate("pending main request");
      return try await on thread.main publish(move payload, true, entered);
    }
  );
  // The receive blocks, so it runs on its own thread: awaiting that thread
  // keeps main's executor free to run the segment the worker hops onto it.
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
