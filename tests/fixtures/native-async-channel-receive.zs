import console from "std/console";
import { Channel, Receiver } from "std/channel";
import { delay } from "std/time";

// `await receiver.receive()` of buffered items, in order, and draining a
// closed channel to `none`. Receives parked through a shared class are served
// in the order they parked, and a cancelled one leaves the queue.

struct Note {
  text: String;
}

async function receiveBuffered(): i32 {
  const { sender, receiver } = Channel<Note>.bounded(2);
  const producer = sender.sync();
  const queued = attempt producer.send(Note({ text: "first" }));
  const queuedAgain = attempt producer.send(Note({ text: "second" }));
  match (queued) {
    success => {}
    failure(_) => return 1;
  }
  match (queuedAgain) {
    success => {}
    failure(_) => return 2;
  }
  const first = await receiver.receive();
  match (first) {
    some(note) => console.log(`buffered ${note.text}`);
    none => return 3;
  }
  const second = await receiver.receive();
  return match (second) {
    some(note) => {
      console.log(`buffered ${note.text}`);
      select 0;
    }
    none => 4;
  };
}

async function receiveAfterClose(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(2);
  const producer = sender.sync();
  const sent = attempt producer.send(20);
  const sentAgain = attempt producer.send(22);
  match (sent) {
    success => {}
    failure(_) => return 5;
  }
  match (sentAgain) {
    success => {}
    failure(_) => return 6;
  }
  sender.close();
  let total = 0;
  let received = 0;
  while (true) {
    const next = await receiver.receive();
    match (next) {
      some(value) => {
        total = total + value;
        received = received + 1;
      }
      none => break;
    }
  }
  console.log(`drained ${received} after close, total ${total}`);
  return total == 42 ? 0 : 7;
}

class Inbox {
  receiver: Receiver<i32>;
}

async function readOne(inbox: Inbox): i32 {
  return match (await inbox.receiver.receive()) {
    some(value) => value;
    none => -1;
  };
}

async function sharedReceivers(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(2);
  const inbox = new Inbox({ receiver: move receiver });
  const first = task readOne(inbox);
  const second = task readOne(inbox);
  const third = task readOne(inbox);
  await delay(5);
  const producer = sender.sync();
  const one = attempt producer.send(1);
  const two = attempt producer.send(2);
  producer.close();
  const a = await first;
  const b = await second;
  const c = await third;
  console.log(`first ${a}, second ${b}, third ${c}`);
  return a == 1 && b == 2 && c == -1 ? 0 : 8;
}

async function cancelMiddleReceiver(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(2);
  const inbox = new Inbox({ receiver: move receiver });
  const first = task readOne(inbox);
  const second = task readOne(inbox);
  const third = task readOne(inbox);
  await delay(5);
  await second.cancel();
  const producer = sender.sync();
  const one = attempt producer.send(1);
  const two = attempt producer.send(2);
  const a = await first;
  const c = await third;
  console.log(`first ${a}, third ${c} after the second was cancelled`);
  return a == 1 && c == 2 ? 0 : 9;
}

async function main(): i32 {
  const buffered = await receiveBuffered();
  const closed = await receiveAfterClose();
  const shared = await sharedReceivers();
  const cancelled = await cancelMiddleReceiver();
  return buffered + closed + shared + cancelled;
}
