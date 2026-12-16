// A `@thread(main)` class crosses into a worker opaquely: the worker uses it
// only in calls placed on thread.main, and its reference goes back to
// thread.main, so its deinit runs there exactly once.
import console from "std/console";
import { delay } from "std/time";
import { thread } from "std/thread";

@thread(main)
class Window {
  title: String;

  constructor(title: String) {
    this.title = title;
  }

  function measure(suffix: String): usize {
    return this.title.byteLength + suffix.byteLength;
  }

  deinit {
    console.log(`released ${this.title}`);
  }
}

@thread(main)
function frame(window: Window, width: usize): usize {
  return window.title.byteLength + width;
}

// Once this returns, the worker holds the window's last reference; with
// `skip` it never uses it.
@thread(main)
function launch(title: String, skip: boolean): Task<usize> {
  const window = new Window(title);
  return thread.spawn(async move (): usize => {
    await delay(1);
    if (skip) return 0;
    return await window.measure("abc");
  });
}

@thread(main)
async function main(): i32 {
  const window = new Window("main");
  const worker = thread.spawn(async move (): usize => {
    const measured = await window.measure("hell");
    const placed = await on thread.main window.measure("o");
    const framed = await frame(window, 10);
    return measured + placed + framed;
  });
  const total = await worker;
  console.log(`total ${total}`);
  const idleWorker = launch("idle", true);
  const idle = await idleWorker;
  console.log(`idle ${idle}`);
  const usedWorker = launch("used", false);
  const used = await usedWorker;
  console.log(`used ${used}`);
  return total == 27 && idle == 0 && used == 7 ? 0 : 1;
}
