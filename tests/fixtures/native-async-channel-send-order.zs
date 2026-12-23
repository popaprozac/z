import console from "std/console";
import { Channel, ChannelClosed, Receiver, Sender } from "std/channel";
import { thread } from "std/thread";
import { delay, sleep } from "std/time";

// Waiting sends, asynchronous or blocked synchronous ones, take freed slots
// in the order they started waiting: a slot freed for one is held for it, so
// a later send waits behind it, and a send woken for a slot and then
// cancelled passes the slot to the next waiting send of either kind. A
// spawned send counts as a sender until it completes, so it keeps the
// channel open after the last `Sender` is dropped.

function dropSender(sender: Sender<String>): void {}

function show(received: Option<String>): void {
  match (received) {
    some(text) => console.log(`received ${text}`);
    none => console.log("received none");
  }
}

function sendStatus(result: Result<void, ChannelClosed<String>>): i32 {
  return match (result) {
    success => 0;
    failure(_) => 1;
  };
}

async function fifoOrder(): i32 {
  const { sender, receiver } = Channel<String>.bounded(1);
  const filled = attempt await sender.send("zero");
  const one = task sender.send("one");
  const two = task sender.send("two");
  const three = task sender.send("three");
  await delay(1);
  show(await receiver.receive());
  // Started after a slot was freed for `one`, so it waits behind `three`.
  const four = task sender.send("four");
  show(await receiver.receive());
  show(await receiver.receive());
  show(await receiver.receive());
  show(await receiver.receive());
  const sentOne = attempt await one;
  const sentTwo = attempt await two;
  const sentThree = attempt await three;
  const sentFour = attempt await four;
  return sendStatus(sentOne) + sendStatus(sentTwo) + sendStatus(sentThree) + sendStatus(sentFour);
}

async function cancelAfterWake(): i32 {
  const { sender, receiver } = Channel<String>.bounded(1);
  const filled = attempt await sender.send("zero");
  const first = task sender.send("one");
  const second = task sender.send("two");
  await delay(1);
  // Frees the slot for `first`, which is cancelled before it can use it.
  show(await receiver.receive());
  await first.cancel();
  show(await receiver.receive());
  const sent = attempt await second;
  sender.close();
  show(await receiver.receive());
  return sendStatus(sent);
}

async function cancelAfterWakeWithBlockedSender(): i32 {
  const { sender, receiver } = Channel<String>.bounded(1);
  const filled = attempt await sender.send("zero");
  const waiting = task sender.send("one");
  await delay(1);
  const blocking = sender.sync();
  const worker = thread.spawn(move (): i32 => {
    return match (attempt blocking.send("blocked")) {
      success => 0;
      failure(_) => 1;
    };
  });
  // Lets the worker block on the full channel.
  sleep(5);
  show(await receiver.receive());
  await waiting.cancel();
  show(await receiver.receive());
  return await worker;
}

async function syncWaitsFirst(): i32 {
  const { sender, receiver } = Channel<String>.bounded(1);
  const filled = attempt await sender.send("zero");
  const blocking = sender.sync();
  const worker = thread.spawn(move (): i32 => {
    return match (attempt blocking.send("sync")) {
      success => 0;
      failure(_) => 1;
    };
  });
  // Lets the worker start waiting first.
  sleep(5);
  const later = task sender.send("async");
  await delay(1);
  show(await receiver.receive());
  show(await receiver.receive());
  show(await receiver.receive());
  const sent = attempt await later;
  const joined = await worker;
  return joined + sendStatus(sent);
}

async function asyncWaitsFirst(): i32 {
  const { sender, receiver } = Channel<String>.bounded(1);
  const filled = attempt await sender.send("zero");
  const first = task sender.send("async");
  await delay(1);
  const blocking = sender.sync();
  const worker = thread.spawn(move (): i32 => {
    return match (attempt blocking.send("sync")) {
      success => 0;
      failure(_) => 1;
    };
  });
  // Lets the worker start waiting behind `first`.
  sleep(5);
  show(await receiver.receive());
  show(await receiver.receive());
  show(await receiver.receive());
  const sent = attempt await first;
  const joined = await worker;
  return joined + sendStatus(sent);
}

async function lastSenderDropped(): i32 {
  const { sender, receiver } = Channel<String>.bounded(1);
  const filled = attempt await sender.send("zero");
  const waiting = task sender.send("one");
  await delay(1);
  // The pending send keeps the channel open.
  dropSender(move sender);
  show(await receiver.receive());
  const result = attempt await waiting;
  show(await receiver.receive());
  show(await receiver.receive());
  return sendStatus(result);
}

async function cancelledAfterLastSenderDropped(): i32 {
  const { sender, receiver } = Channel<String>.bounded(1);
  const filled = attempt await sender.send("zero");
  const waiting = task sender.send("one");
  await delay(1);
  dropSender(move sender);
  // Cancelling the last pending send closes the channel.
  await waiting.cancel();
  show(await receiver.receive());
  show(await receiver.receive());
  return 0;
}

async function main(): i32 {
  const ordered = await fifoOrder();
  const passed = await cancelAfterWake();
  const unblocked = await cancelAfterWakeWithBlockedSender();
  const syncFirst = await syncWaitsFirst();
  const asyncFirst = await asyncWaitsFirst();
  const dropped = await lastSenderDropped();
  const cancelled = await cancelledAfterLastSenderDropped();
  return ordered + passed + unblocked + syncFirst + asyncFirst + dropped + cancelled;
}
