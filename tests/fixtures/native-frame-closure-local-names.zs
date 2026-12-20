import console from "std/console";
import { Channel } from "std/channel";
import { TaskScope } from "std/async";
import { Generator } from "std/iteration";
import { thread } from "std/thread";

// A closure written in an async function or a generator is its own function,
// not part of the frame: its locals may share names with the frame's, with
// another closure's, and with a nested closure's. Each is released once,
// where it was declared.

struct Note {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

function run(work: () => void): void {
  work();
}

async function ask(): i64 {
  const { sender, receiver } = Channel<i64>.oneshot();
  const note = Note({ label: "frame" });
  run(move (): void => {
    const note = Note({ label: "outer closure" });
    run((): void => {
      const note = Note({ label: "nested closure" });
      console.log(`in ${note.label}`);
    });
    const sent = attempt sender.send(42);
    console.log(`in ${note.label}`);
  });
  run((): void => {
    const note = Note({ label: "second closure" });
    const inner = Note({ label: "inner" });
  });
  const got = await receiver.receive();
  console.log(`in ${note.label}`);
  return match (got) { some(answer) => answer; none => -1; };
}

function counted(): Generator<i32> {
  const note = Note({ label: "generator" });
  run((): void => {
    const note = Note({ label: "generator closure" });
    const spare = Note({ label: "spare" });
  });
  yield 1;
  console.log(`in ${note.label}`);
}

function main(): i32 {
  for (const value of counted()) {
    console.log(`generated ${value}`);
  }
  const tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => {
    const answer = await ask();
    console.log(`answer ${answer}`);
  });
  return 0;
}
