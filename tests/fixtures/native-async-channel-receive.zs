import console from "std/console";
import { Channel } from "std/channel";

// `await receiver.receive()` of buffered items, in order, and draining a
// closed channel to `none`.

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

async function main(): i32 {
  const buffered = await receiveBuffered();
  const closed = await receiveAfterClose();
  return buffered + closed;
}
