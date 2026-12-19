import console from "std/console";
import { Channel, Receiver, Sender, SyncSender } from "std/channel";
import { thread } from "std/thread";
import { delay, sleep } from "std/time";

// A worker's synchronous sends wake a receive suspended on the main thread,
// and its close, or its drop of the channel's last sender, wakes the last
// one; a worker awaits a receive the main thread answers. `collect` mixes a
// delay with the receives, which takes it out of the delay-only tier.

@thread(main)
async function collect(receiver: Receiver<i32>): i32 {
  await delay(1);
  let total = 0;
  let count = 0;
  while (true) {
    const next = await receiver.receive();
    match (next) {
      some(value) => {
        total = total + value;
        count = count + 1;
      }
      none => break;
    }
  }
  console.log(`collected ${count} values`);
  return total;
}

// Top-level delays around a receive: still not the delay-only tier.
@thread(main)
async function settle(receiver: Receiver<i32>): i32 {
  await delay(1);
  const got = await receiver.receive();
  await delay(1);
  return match (got) {
    some(value) => value;
    none => -1;
  };
}

async function receiveOne(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(1);
  const producer = sender.sync();
  const worker = thread.spawn(move (): i32 => {
    sleep(5);
    const sent = attempt producer.send(42);
    return match (sent) {
      success => 1;
      failure(_) => 0;
    };
  });
  const first = await receiver.receive();
  const delivered = await worker;
  const settler = thread.spawn(move (): i32 => {
    sleep(5);
    return match (attempt producer.send(9)) {
      success => 1;
      failure(_) => 0;
    };
  });
  const settled = await settle(move receiver);
  const resent = await settler;
  console.log(`settled ${settled}, sent ${resent}`);
  return match (first) {
    some(value) => {
      console.log(`received ${value} from a worker, sent ${delivered}`);
      select settled == 9 ? 0 : 5;
    }
    none => 1;
  };
}

function dropSender(sender: Sender<i32>): void {}
function dropSyncSender(sender: SyncSender<i32>): void {}

// The worker holds the channel's last sender: dropping it closes the channel.
async function receiveAfterLastSender(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(1);
  const producer = sender.sync();
  dropSender(move sender);
  const worker = thread.spawn(move (): i32 => {
    sleep(5);
    console.log("worker dropping the last sender");
    dropSyncSender(move producer);
    return 0;
  });
  dropSyncSender(move producer);
  const value = await receiver.receive();
  const joined = await worker;
  return match (value) {
    some(_) => 3;
    none => {
      console.log("last sender dropped: none");
      select joined;
    }
  };
}

// A worker whose whole body is the receive waits on its own thread.
async function receiveInWorker(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(1);
  const producer = sender.sync();
  const reader = thread.spawn(async move (): Option<i32> => {
    return await receiver.receive();
  });
  const sent = attempt producer.send(7);
  const got = await reader;
  return match (got) {
    some(value) => {
      console.log(`worker received ${value}`);
      select 0;
    }
    none => 4;
  };
}

async function main(): i32 {
  const one = await receiveOne();
  const dropped = await receiveAfterLastSender();
  const inWorker = await receiveInWorker();
  const { sender, receiver } = Channel<i32>.bounded(1);
  const worker = thread.spawn(move (): i32 => {
    const producer = sender.sync();
    sleep(5);
    let sent = 0;
    let value = 1;
    while (value <= 100) {
      match (attempt producer.send(value)) {
        success => sent = sent + 1;
        failure(_) => {}
      }
      value = value + 1;
    }
    producer.close();
    return sent;
  });
  const total = await collect(move receiver);
  const delivered = await worker;
  console.log(`sent ${delivered}, total ${total}`);
  return total == 5050 ? one + dropped + inWorker : 2;
}
