import console from "std/console";
import { Channel, SyncSender } from "std/channel";
import { delay } from "std/time";
import { thread } from "std/thread";

// Main cancels the worker just as it hops to main, so the placed call is
// cancelled before it is posted, withdrawn while queued, or cancelled at its
// delay. Every order releases the payload once and prints the same line,
// which lets sanitizer runs hit the race without the output depending on it.
struct RacePayload {
  message: String;

  deinit {
    console.log(`released ${this.message}`);
  }
}

function duplicate(in value: String): String {
  return value.copyBytes(0, value.byteLength);
}

async function publish(payload: RacePayload): i32 on thread.main {
  await delay(1000);
  console.log("unexpected race continuation resume");
  return payload.message.byteLength == 0 ? 1 : 42;
}

async function main(): i32 on thread.main {
  const { sender, receiver } = Channel<boolean>.bounded(1);
  const created = sender.sync();
  const waiting = receiver.sync();
  const worker = thread.spawn(async move (): i32 => {
    const payload = RacePayload({ message: duplicate("race payload") });
    const signalled = attempt created.send(true);
    return await on thread.main publish(move payload);
  });
  // Blocking main here is the point: the hop cannot start on main until main
  // awaits the cancel, so the cancel races the hop instead of following it.
  const ready = waiting.receive();
  await worker.cancel();
  return match (ready) {
    some(_) => 0;
    none => 1;
  };
}
