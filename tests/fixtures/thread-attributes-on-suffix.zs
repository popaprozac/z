// thread-attributes.zs in the `on thread.*` spelling, which only Stage 0
// still reads: Stage 0 compiles both to the same C.
import { thread } from "std/thread";

class Window on thread.main {
  title: String;
}

class Counter {
  readonly name: String;
  clicks: i32 on thread.main;

  function next(): i32 on thread.main {
    return this.clicks + 1;
  }
}

class Note {
  readonly text: String;

  deinit on thread.any {
  }
}

type Measure = (in value: i32) => i32 on thread.any;

function double(value: i32): i32 on thread.any {
  return value * 2;
}

function rename(window: Window, title: String): void on thread.main {
  window.title = title;
}

function measure(callback: Measure, value: i32): i32 on thread.main {
  return callback(value);
}

async function main(): i32 on thread.main {
  const window = new Window({ title: "draft" });
  rename(window, "final");
  const counter = new Counter({ name: "clicks", clicks: 1 });
  const note = new Note({ text: "kept" });
  const measured = measure((in value: i32): i32 => double(value), counter.next());
  return window.title == "final" && measured == 4 && note.text == "kept" ? 0 : 1;
}
