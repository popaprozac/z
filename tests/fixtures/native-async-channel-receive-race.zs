import console from "std/console";
import { Channel, Receiver } from "std/channel";
import { scheduler } from "std/async";
import { thread } from "std/thread";

// Native only. Three receives drain one channel through a shared class while
// a worker sends 1..3000 and main keeps starting receives and cancelling
// them; then receives alone are cancelled as the worker's sends reach them.
// Every item is received exactly once, and no receive gets `none` before
// main closes the channel.

class Inbox {
  receiver: Receiver<i32>;
  total: i32;
  count: i32;
  closed: boolean;
  earlyNones: i32;
}

async function drain(inbox: Inbox): void {
  while (true) {
    const next = await inbox.receiver.receive();
    match (next) {
      some(value) => {
        inbox.total = inbox.total + value;
        inbox.count = inbox.count + 1;
      }
      none => {
        if (!inbox.closed) inbox.earlyNones = inbox.earlyNones + 1;
        break;
      }
    }
  }
}

// Counts what it takes itself: a reader cancelled after it returned still
// took its item.
async function readOne(inbox: Inbox): void {
  match (await inbox.receiver.receive()) {
    some(value) => {
      inbox.total = inbox.total + value;
      inbox.count = inbox.count + 1;
    }
    none => {
      if (!inbox.closed) inbox.earlyNones = inbox.earlyNones + 1;
    }
  }
}

async function pause(): void {
  await scheduler.yield();
}

async function cancelOne(inbox: Inbox): void {
  const reader = task readOne(inbox);
  await pause();
  await reader.cancel();
}

async function drainWhileCancelling(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(1);
  const inbox = new Inbox({ receiver: move receiver, total: 0, count: 0, closed: false, earlyNones: 0 });
  const producer = sender.sync();
  const worker = thread.spawn(move (): i32 => {
    let value = 1;
    while (value <= 3000) {
      match (attempt producer.send(value)) {
        success => {}
        failure(_) => return 1;
      }
      value = value + 1;
    }
    return 0;
  });
  const first = task drain(inbox);
  const second = task drain(inbox);
  const third = task drain(inbox);
  while (inbox.count < 3000) {
    await cancelOne(inbox);
  }
  const joined = await worker;
  inbox.closed = true;
  sender.close();
  await first;
  await second;
  await third;
  console.log(`received ${inbox.count}, total ${inbox.total}, early nones ${inbox.earlyNones}`);
  return inbox.total == 4501500 && inbox.earlyNones == 0 ? joined : 1;
}

// A receive handed an item and cancelled before it resumes puts the item back
// for the next one.
async function cancelAsItemsArrive(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(1);
  const inbox = new Inbox({ receiver: move receiver, total: 0, count: 0, closed: false, earlyNones: 0 });
  const producer = sender.sync();
  const worker = thread.spawn(move (): i32 => {
    let value = 1;
    while (value <= 2000) {
      match (attempt producer.send(value)) {
        success => {}
        failure(_) => return 1;
      }
      value = value + 1;
    }
    return 0;
  });
  while (inbox.count < 2000) {
    await cancelOne(inbox);
  }
  const joined = await worker;
  inbox.closed = true;
  sender.close();
  await readOne(inbox);
  console.log(`received ${inbox.count}, total ${inbox.total}, early nones ${inbox.earlyNones}`);
  return inbox.total == 2001000 && inbox.earlyNones == 0 ? joined : 2;
}

async function main(): i32 {
  const drained = await drainWhileCancelling();
  const cancelled = await cancelAsItemsArrive();
  return drained + cancelled;
}
