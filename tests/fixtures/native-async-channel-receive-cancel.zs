import console from "std/console";
import { Channel, Receiver } from "std/channel";
import { scheduler } from "std/async";
import { delay } from "std/time";

// Native only. A receive cancelled while it waits, or after its item arrived
// but before its function resumed, leaves the channel's items for the next
// receive (Stage 0 drops an item it already took).

class Inbox {
  receiver: Receiver<i32>;
}

async function readOne(inbox: Inbox): i32 {
  const next = await inbox.receiver.receive();
  return match (next) {
    some(value) => {
      console.log(`reader took ${value}`);
      select value;
    }
    none => -1;
  };
}

async function receiveNext(inbox: Inbox): i32 {
  return match (await inbox.receiver.receive()) {
    some(value) => value;
    none => -1;
  };
}

async function cancelWhileWaiting(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(1);
  const inbox = new Inbox({ receiver: move receiver });
  const producer = sender.sync();
  const reader = task readOne(inbox);
  await delay(5);
  await reader.cancel();
  const sent = attempt producer.send(7);
  match (sent) {
    success => {}
    failure(_) => return 1;
  }
  const next = await receiveNext(inbox);
  console.log(`after a waiting receive was cancelled: ${next}`);
  return next == 7 ? 0 : 2;
}

async function cancelAfterArrival(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(2);
  const inbox = new Inbox({ receiver: move receiver });
  const producer = sender.sync();
  const reader = task readOne(inbox);
  await delay(5);
  const sent = attempt producer.send(8);
  match (sent) {
    success => {}
    failure(_) => return 3;
  }
  // The send reports the reader's receive; it completes on a later turn and
  // queues the reader, which this cancels before it runs.
  await scheduler.yield();
  await scheduler.yield();
  await reader.cancel();
  const later = attempt producer.send(9);
  match (later) {
    success => {}
    failure(_) => return 4;
  }
  const next = await receiveNext(inbox);
  console.log(`after an arrived receive was cancelled: ${next}`);
  return next == 8 ? 0 : 5;
}

async function main(): i32 {
  const waiting = await cancelWhileWaiting();
  const arrived = await cancelAfterArrival();
  return waiting + arrived;
}
