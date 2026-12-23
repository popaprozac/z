import console from "std/console";
import { Channel, OneshotSender, Receiver } from "std/channel";
import { thread } from "std/thread";
import { sleep } from "std/time";

// A oneshot channel carries one value: its sender's first send closes it, and
// a synchronous caller (a worker thread here) can make that send.

function dropSender(sender: OneshotSender<i32>): void {}
function dropReceiver(receiver: Receiver<i32>): void {}

// The value is already there when the receive starts; then the channel is
// closed.
async function sendThenAwait(): i32 {
  const { sender, receiver } = Channel<i32>.oneshot();
  const sent = attempt sender.send(5);
  const first = await receiver.receive();
  const second = await receiver.receive();
  match (sent) {
    success => {}
    failure(_) => return 1;
  }
  match (second) {
    some(_) => return 2;
    none => {}
  }
  return match (first) {
    some(value) => {
      console.log(`sent then awaited ${value}, then none`);
      select value == 5 ? 0 : 3;
    }
    none => 4;
  };
}

// The receive waits until a worker thread sends.
async function awaitThenThreadSend(): i32 {
  const { sender, receiver } = Channel<i32>.oneshot();
  const worker = thread.spawn(move (): i32 => {
    sleep(5);
    return match (attempt sender.send(42)) {
      success => 1;
      failure(_) => 0;
    };
  });
  const got = await receiver.receive();
  const delivered = await worker;
  return match (got) {
    some(value) => {
      console.log(`a worker sent ${value}, sent ${delivered}`);
      select value == 42 && delivered == 1 ? 0 : 10;
    }
    none => 11;
  };
}

// A second send fails and hands its owned value back.
async function secondSendFails(): i32 {
  const { sender, receiver } = Channel<String>.oneshot();
  const count = 2;
  const first = `message ${count - 1}`;
  const second = `message ${count}`;
  const kept = attempt sender.send(move first);
  const refused = attempt sender.send(move second);
  const got = await receiver.receive();
  match (kept) {
    success => {}
    failure(_) => return 20;
  }
  match (refused) {
    success => return 21;
    failure(error) => console.log(`second send returned ${error.value}`);
  }
  return match (got) {
    some(text) => {
      console.log(`received ${text}`);
      select 0;
    }
    none => 22;
  };
}

// Every copy of the sender is dropped without a send: the receive, waiting
// by then, returns none.
async function sendersDropped(): i32 {
  const { sender, receiver } = Channel<i32>.oneshot();
  const shared = sender;
  const worker = thread.spawn(move (): i32 => {
    sleep(5);
    dropSender(move shared);
    return 0;
  });
  dropSender(move shared);
  dropSender(move sender);
  const got = await receiver.receive();
  const joined = await worker;
  return match (got) {
    some(_) => 30;
    none => {
      console.log("every sender dropped: none");
      select joined;
    }
  };
}

// With the receiver gone, a send fails and returns its value.
function sendAfterReceiverDropped(): i32 {
  const { sender, receiver } = Channel<i32>.oneshot();
  dropReceiver(move receiver);
  return match (attempt sender.send(3)) {
    success => 40;
    failure(error) => {
      console.log(`receiver dropped: send returned ${error.value}`);
      select 0;
    }
  };
}

// The receiving endpoint still converts to a blocking one.
async function blockingReceive(): i32 {
  const { sender, receiver } = Channel<i32>.oneshot();
  const worker = thread.spawn(move (): i32 => {
    sleep(5);
    return match (attempt sender.send(8)) {
      success => 1;
      failure(_) => 0;
    };
  });
  dropSender(move sender);
  const blocking = receiver.sync();
  const first = blocking.receive();
  const second = blocking.receive();
  const delivered = await worker;
  match (second) {
    some(_) => return 50;
    none => {}
  }
  return match (first) {
    some(value) => {
      console.log(`blocking receive got ${value}, then none`);
      select delivered == 1 ? 0 : 51;
    }
    none => 52;
  };
}

// A worker's send, or its drop of the last sender, races the receive as it
// starts waiting: 1 for the value, 2 for none.
async function raceOnce(index: i32): i32 {
  const { sender, receiver } = Channel<i32>.oneshot();
  const worker = thread.spawn(move (): i32 => {
    if (index % 2 == 1) {
      dropSender(move sender);
      return 0;
    }
    return match (attempt sender.send(index)) {
      success => 1;
      failure(_) => 0;
    };
  });
  dropSender(move sender);
  const got = await receiver.receive();
  const sent = await worker;
  return match (got) {
    some(value) => value == index && sent == 1 ? 1 : 0;
    none => 2;
  };
}

async function races(): i32 {
  let received = 0;
  let nones = 0;
  let round = 0;
  while (round < 200) {
    const outcome = await raceOnce(round);
    if (outcome == 1) received = received + 1;
    if (outcome == 2) nones = nones + 1;
    round = round + 1;
  }
  console.log(`raced ${received} values and ${nones} nones`);
  return received == 100 && nones == 100 ? 0 : 60;
}

async function main(): i32 {
  const sentFirst = await sendThenAwait();
  const threaded = await awaitThenThreadSend();
  const refused = await secondSendFails();
  const dropped = await sendersDropped();
  const closed = sendAfterReceiverDropped();
  const blocking = await blockingReceive();
  const raced = await races();
  return sentFirst + threaded + refused + dropped + closed + blocking + raced;
}
