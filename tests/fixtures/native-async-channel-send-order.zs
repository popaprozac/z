import console from "std/console";
import { Channel, ChannelClosed, Receiver, Sender } from "std/channel";
import { thread } from "std/thread";
import { delay, sleep } from "std/time";

// Waiting sends take freed slots in the order they started waiting: a slot
// freed for one is held for it, so a later send waits behind it; a send
// woken for a slot and then cancelled passes the slot to the next waiting
// send, or to a blocked synchronous send; and a spawned send holds no sender
// of its own, so dropping the last sender fails it with its message.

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

async function lastSenderDropped(): i32 {
  const { sender, receiver } = Channel<String>.bounded(1);
  const filled = attempt await sender.send("zero");
  const waiting = task sender.send("one");
  await delay(1);
  dropSender(move sender);
  const result = attempt await waiting;
  show(await receiver.receive());
  show(await receiver.receive());
  return match (result) {
    success => 1;
    failure(error) => {
      console.log(`last sender dropped: send returned ${error.value}`);
      select 0;
    }
  };
}

async function main(): i32 {
  const ordered = await fifoOrder();
  const passed = await cancelAfterWake();
  const unblocked = await cancelAfterWakeWithBlockedSender();
  const dropped = await lastSenderDropped();
  return ordered + passed + unblocked + dropped;
}
