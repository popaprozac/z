import console from "std/console";
import { Channel, ChannelClosed, Receiver, Sender } from "std/channel";
import { delay } from "std/time";

// Asynchronous sends wait for room without blocking the executor: a full
// channel suspends the send until a receive frees a slot, a close fails it
// with its unsent message, and cancelling it removes it from the channel.

struct Job {
  name: String;
}

async function publish(sender: Sender<i32>): void throws ChannelClosed<i32> {
  try await sender.send(20);
  try await sender.send(22);
}

async function publishJobs(sender: Sender<Job>): void throws ChannelClosed<Job> {
  const first = Job({ name: "twenty" });
  const second = Job({ name: "twenty-two" });
  try await sender.send(move first);
  try await sender.send(move second);
  sender.close();
}

function valueOf(received: Option<i32>): i32 {
  return match (received) {
    some(value) => value;
    none => 0;
  };
}

// The producer fills the single slot and suspends on its second send.
async function backpressure(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(1);
  const publishing = task publish(sender);
  await delay(1);
  const first = await receiver.receive();
  const second = await receiver.receive();
  const sent = attempt await publishing;
  sender.close();
  const finished = await receiver.receive();
  const status = match (sent) {
    success => 0;
    failure(error) => error.value;
  };
  console.log(`received ${valueOf(first)} then ${valueOf(second)}, send status ${status}`);
  return match (finished) {
    some(_) => 1;
    none => valueOf(first) + valueOf(second) - 42 + status;
  };
}

// Owned messages move through the waiting send into the receiver.
async function ownedBackpressure(): i32 throws ChannelClosed<Job> {
  const { sender, receiver } = Channel<Job>.bounded(1);
  const publishing = task publishJobs(move sender);
  const first = await receiver.receive();
  const second = await receiver.receive();
  try await publishing;
  const finished = await receiver.receive();
  match (first) {
    some(job) => console.log(`first job: ${job.name}`);
    none => {}
  }
  match (second) {
    some(job) => console.log(`second job: ${job.name}`);
    none => {}
  }
  return match (finished) {
    some(_) => 1;
    none => 0;
  };
}

// A close wakes the suspended send, which fails with the message it held.
// The channel starts full, so the result does not depend on whether the
// producer reached its send before the close.
async function closeWakesSender(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(1);
  const filled = attempt await sender.send(18);
  const publishing = task publish(sender);
  await delay(1);
  sender.close();
  const result = attempt await publishing;
  return match (result) {
    success => 1;
    failure(error) => {
      console.log(`closed send returned ${error.value}`);
      select error.value - 20;
    }
  };
}

// Cancelling the producer removes its suspended send from the channel.
async function cancelRemovesSender(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(1);
  const filled = attempt await sender.send(20);
  const publishing = task publish(sender);
  await delay(1);
  await publishing.cancel();
  sender.close();
  const first = await receiver.receive();
  const finished = await receiver.receive();
  console.log(`after cancel received ${valueOf(first)}`);
  return match (finished) {
    some(value) => value + 1;
    none => valueOf(first) - 20;
  };
}

// `task sender.send(x)` starts the send as its own child task.
async function spawnedSend(): i32 {
  const { sender, receiver } = Channel<i32>.bounded(1);
  const filled = attempt await sender.send(1);
  const sending = task sender.send(2);
  await delay(1);
  const first = await receiver.receive();
  const sent = attempt await sending;
  const second = await receiver.receive();
  const status = match (sent) {
    success => 0;
    failure(error) => error.value;
  };
  console.log(`spawned send: ${valueOf(first)} then ${valueOf(second)}, status ${status}`);
  return valueOf(first) + valueOf(second) - 3 + status;
}

function dropReceiver(receiver: Receiver<String>): void {}

function report(in label: String, result: Result<void, ChannelClosed<String>>): void {
  match (result) {
    success => console.log(`${label} sent`);
    failure(error) => console.log(`${label} returned ${error.value}`);
  }
}

// Owned messages: a close fails every waiting send with its own message,
// and so does dropping the receiver.
async function closeReturnsMessages(): i32 {
  const { sender, receiver } = Channel<String>.bounded(1);
  const filled = attempt await sender.send("first");
  const second = `second of ${2}`;
  const third = `third of ${3}`;
  const sendingSecond = task sender.send(move second);
  const sendingThird = task sender.send(move third);
  await delay(1);
  sender.close();
  const secondResult = attempt await sendingSecond;
  const thirdResult = attempt await sendingThird;
  report("close", secondResult);
  report("close", thirdResult);
  const buffered = await receiver.receive();
  return match (buffered) {
    some(text) => text == "first" ? 0 : 1;
    none => 1;
  };
}

async function receiverDropReturnsMessage(): i32 {
  const { sender, receiver } = Channel<String>.bounded(1);
  const filled = attempt await sender.send("first");
  const message = `waiting ${1}`;
  const sending = task sender.send(move message);
  await delay(1);
  dropReceiver(move receiver);
  const result = attempt await sending;
  report("receiver drop", result);
  return 0;
}

// A cancelled waiting send destroys its message; the channel never sees it.
async function cancelDestroysMessage(): i32 {
  const { sender, receiver } = Channel<String>.bounded(1);
  const filled = attempt await sender.send("first");
  const message = `cancelled ${1}`;
  const sending = task sender.send(move message);
  await delay(1);
  await sending.cancel();
  sender.close();
  const first = await receiver.receive();
  const finished = await receiver.receive();
  match (first) {
    some(text) => console.log(`after a cancelled send received ${text}`);
    none => {}
  }
  return match (finished) {
    some(_) => 1;
    none => 0;
  };
}

async function main(): i32 throws ChannelClosed<Job> {
  const pressured = await backpressure();
  const owned = try await ownedBackpressure();
  const closed = await closeWakesSender();
  const cancelled = await cancelRemovesSender();
  const spawned = await spawnedSend();
  const closedOwned = await closeReturnsMessages();
  const dropped = await receiverDropReturnsMessage();
  const destroyed = await cancelDestroysMessage();
  return pressured + owned + closed + cancelled + spawned + closedOwned + dropped + destroyed;
}
