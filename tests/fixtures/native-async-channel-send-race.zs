import console from "std/console";
import { Channel, ChannelClosed, Receiver, Sender, SyncReceiver, SyncSender } from "std/channel";
import { scheduler } from "std/async";
import { thread } from "std/thread";
import { sleep } from "std/time";

// Native only. Three producers send 1..3000 through a one-slot channel that
// a worker drains with blocking receives, while main keeps starting single
// sends and cancelling them. Every producer value arrives exactly once, a
// cancelled send's value at most once, and the producers never see the
// channel closed. Then the worker's receive frees a slot for a waiting send
// that main cancels before it can use it, and the send behind it gets it.
// Last, two producers keep the channel full while a worker's blocking sends
// wait in line with them, so neither kind starves the other.

class Outbox {
  sender: Sender<i32>;
  done: i32;
  failures: i32;
}

async function produce(outbox: Outbox, first: i32, count: i32): void {
  let value = first;
  while (value < first + count) {
    match (attempt await outbox.sender.send(value)) {
      success => {}
      failure(_) => outbox.failures = outbox.failures + 1;
    }
    value = value + 1;
  }
  outbox.done = outbox.done + 1;
}

async function sendOne(outbox: Outbox, value: i32): void {
  match (attempt await outbox.sender.send(value)) {
    success => {}
    failure(_) => outbox.failures = outbox.failures + 1;
  }
}

async function pause(): void {
  await scheduler.yield();
}

async function cancelOne(outbox: Outbox, value: i32): void {
  const sending = task sendOne(outbox, value);
  await pause();
  await sending.cancel();
}

struct Tally {
  total: i32;
  count: i32;
  extra: i32;
}

function consume(consumer: SyncReceiver<i32>): Tally {
  let tally = Tally({ total: 0, count: 0, extra: 0 });
  while (true) {
    match (consumer.receive()) {
      some(value) => {
        if (value > 100000) {
          tally.extra = tally.extra + 1;
        } else {
          tally.total = tally.total + value;
          tally.count = tally.count + 1;
        }
      }
      none => break;
    }
  }
  return tally;
}

// Receives one item each time main opens the gate, until the gate closes.
function consumeOnSignal(gate: SyncReceiver<i32>, consumer: SyncReceiver<i32>): Tally {
  let tally = Tally({ total: 0, count: 0, extra: 0 });
  while (true) {
    match (gate.receive()) {
      some(_) => {}
      none => break;
    }
    match (consumer.receive()) {
      some(value) => {
        if (value > 100000) {
          tally.extra = tally.extra + 1;
        } else {
          tally.total = tally.total + value;
          tally.count = tally.count + 1;
        }
      }
      none => break;
    }
  }
  return tally;
}

function failed(result: Result<void, ChannelClosed<i32>>): i32 {
  return match (result) {
    success => 0;
    failure(_) => 1;
  };
}

async function passOnce(sender: Sender<i32>, gate: SyncSender<i32>, round: i32): i32 {
  const filled = attempt await sender.send(round);
  const cancelled = task sender.send(100000 + round);
  const next = task sender.send(1000 + round);
  await pause();
  // The worker takes the filler and frees the slot for `cancelled`.
  const opened = attempt gate.send(1);
  sleep(1);
  await cancelled.cancel();
  const sent = attempt await next;
  const reopened = attempt gate.send(1);
  return failed(filled) + failed(sent) + failed(opened) + failed(reopened);
}

async function cancelWokenSends(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(1);
  const { sender: gateSender, receiver: gateReceiving } = Channel<i32>.bounded(4);
  const gate = gateSender.sync();
  const gateReceiver = gateReceiving.sync();
  const consumer = receiver.sync();
  const worker = thread.spawn(move (): Tally => consumeOnSignal(move gateReceiver, move consumer));
  let failures = 0;
  let round = 1;
  while (round <= 200) {
    failures = failures + await passOnce(sender, gate, round);
    round = round + 1;
  }
  gate.close();
  const tally = await worker;
  console.log(`after cancelled wakes received ${tally.count}, cancelled values ${tally.extra}, failures ${failures}`);
  return tally.count == 400 && tally.total == 240200 && tally.extra == 0 && failures == 0 ? 0 : 1;
}

async function produceWhileCancelling(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(1);
  const consumer = receiver.sync();
  const worker = thread.spawn(move (): Tally => consume(move consumer));
  const outbox = new Outbox({ sender: move sender, done: 0, failures: 0 });
  const first = task produce(outbox, 1, 1000);
  const second = task produce(outbox, 1001, 1000);
  const third = task produce(outbox, 2001, 1000);
  let attempts = 0;
  while (outbox.done < 3) {
    attempts = attempts + 1;
    await cancelOne(outbox, 100000 + attempts);
  }
  await first;
  await second;
  await third;
  outbox.sender.close();
  const tally = await worker;
  console.log(`received ${tally.count}, total ${tally.total}, failures ${outbox.failures}`);
  return tally.count == 3000 && tally.total == 4501500 && tally.extra <= attempts && outbox.failures == 0 ? 0 : 1;
}

async function produceUntilClosed(sender: Sender<i32>, first: i32): void {
  let value = first;
  while (true) {
    match (attempt await sender.send(value)) {
      success => value = value + 1;
      failure(_) => break;
    }
  }
}

// Sends each round number the gate carries, blocking while the channel is full.
function sendOnSignal(gate: SyncReceiver<i32>, blocking: SyncSender<i32>): i32 {
  while (true) {
    match (gate.receive()) {
      some(round) => {
        match (attempt blocking.send(round)) {
          success => {}
          failure(_) => return 1;
        }
      }
      none => break;
    }
  }
  return 0;
}

// How many producer values arrive before this round's blocking send does.
async function receiveBlockingSend(in gate: SyncSender<i32>, in receiver: Receiver<i32>, round: i32): i32 {
  const opened = attempt gate.send(round);
  // Lets the worker start waiting behind the producers' sends.
  sleep(5);
  let ahead = 0;
  while (ahead < 50) {
    match (await receiver.receive()) {
      some(value) => {
        if (value == round) return ahead;
        ahead = ahead + 1;
      }
      none => return 100;
    }
  }
  return ahead;
}

async function blockingSendsWaitInLine(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(1);
  const { sender: gateSender, receiver: gateReceiving } = Channel<i32>.bounded(4);
  const gate = gateSender.sync();
  const gateReceiver = gateReceiving.sync();
  const blocking = sender.sync();
  const worker = thread.spawn(move (): i32 => sendOnSignal(move gateReceiver, move blocking));
  const first = task produceUntilClosed(sender, 100000);
  const second = task produceUntilClosed(sender, 200000);
  await pause();
  let most = 0;
  let round = 1;
  while (round <= 20) {
    const ahead = await receiveBlockingSend(gate, receiver, round);
    if (ahead > most) most = ahead;
    round = round + 1;
  }
  sender.close();
  await first;
  await second;
  gate.close();
  const joined = await worker;
  if (most <= 3) {
    console.log("each blocking send waited behind at most the buffered value and one send per producer");
  } else {
    console.log(`a blocking send waited behind ${most} producer values`);
  }
  return most <= 3 ? joined : 1;
}

async function main(): i32 {
  const raced = await produceWhileCancelling();
  const passed = await cancelWokenSends();
  const inLine = await blockingSendsWaitInLine();
  return raced + passed + inLine;
}
