import console from "std/console";
import { Channel, Sender, SyncReceiver } from "std/channel";
import { thread } from "std/thread";
import { delay, sleep } from "std/time";

// A worker's blocking receives wake sends suspended on a full channel: from
// main's executor, and from a `@thread(main)` function that mixes a delay
// with its sends, which takes it out of the delay-only tier.

@thread(main)
async function publishOnMain(sender: Sender<i32>): i32 {
  await delay(1);
  let sent = 0;
  let value = 1;
  while (value <= 50) {
    match (attempt await sender.send(value)) {
      success => sent = sent + 1;
      failure(_) => {}
    }
    value = value + 1;
  }
  await delay(1);
  return sent;
}

function consume(consumer: SyncReceiver<i32>): i32 {
  sleep(5);
  let total = 0;
  while (true) {
    match (consumer.receive()) {
      some(value) => total = total + value;
      none => break;
    }
  }
  return total;
}

async function sendFromMainExecutor(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(2);
  const consumer = receiver.sync();
  const worker = thread.spawn(move (): i32 => consume(move consumer));
  let sent = 0;
  let value = 1;
  while (value <= 100) {
    match (attempt await sender.send(value)) {
      success => sent = sent + 1;
      failure(_) => {}
    }
    value = value + 1;
  }
  sender.close();
  const total = await worker;
  console.log(`sent ${sent}, worker received ${total}`);
  return total == 5050 ? 0 : 1;
}

async function sendFromMainThread(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(1);
  const consumer = receiver.sync();
  const worker = thread.spawn(move (): i32 => consume(move consumer));
  const sent = await publishOnMain(sender);
  sender.close();
  const total = await worker;
  console.log(`sent ${sent} on main, worker received ${total}`);
  return total == 1275 ? 0 : 1;
}

async function main(): i32 {
  const fromExecutor = await sendFromMainExecutor();
  const fromMain = await sendFromMainThread();
  return fromExecutor + fromMain;
}
