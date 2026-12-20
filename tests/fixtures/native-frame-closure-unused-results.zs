import console from "std/console";
import { Channel } from "std/channel";
import { TaskScope } from "std/async";
import { Generator } from "std/iteration";
import { thread } from "std/thread";

// A closure written in an async function or a generator owns its own locals,
// not the frame around it: an unused fallible result that owns its payload
// is released when the closure returns.

struct Note {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

struct Problem {
  note: Note;
}

function run(work: () => void): void {
  work();
}

function risky(label: String): i32 throws Problem {
  throw Problem({ note: Note({ label }) });
}

async function ask(): i64 {
  const { sender, receiver } = Channel<i64>.oneshot();
  run(move (): void => {
    const sent = attempt sender.send(42);
  });
  const got = await receiver.receive();
  return match (got) { some(answer) => answer; none => -1; };
}

async function fail(): i64 {
  const { sender, receiver } = Channel<i64>.oneshot();
  const label = "async closure";
  run(move (): void => {
    const failed = attempt risky(copy label);
    const sent = attempt sender.send(7);
  });
  const got = await receiver.receive();
  return match (got) { some(answer) => answer; none => -1; };
}

function counted(label: String): Generator<i32> {
  run(move (): void => {
    const failed = attempt risky(copy label);
  });
  yield 1;
}

function main(): i32 {
  for (const value of counted("generator closure")) {
    console.log(`generated ${value}`);
  }
  const tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => {
    const answer = await ask();
    const failed = await fail();
    console.log(`answers ${answer} ${failed}`);
  });
  return 0;
}
