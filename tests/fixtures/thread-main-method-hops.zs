// A method reaches thread.main as a function does. A worker a method spawns
// hops its awaited main-only calls there, whatever thread the method is on.
// A method off thread.main hops its own; one on thread.main, by its own
// `@thread(main)` or its type's, runs them, and its placements, in place.
import console from "std/console";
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
}

@thread(main)
function measureNamed(extra: usize): usize {
  return extra + 1;
}

@thread(main)
async function publish(value: i32): i32 {
  return value + 1;
}

@thread(main)
function bump(value: i32): i32 {
  return value + 10;
}

// Not on thread.main.
class Launcher {
  base: i32;

  constructor(base: i32) {
    this.base = base;
  }

  async function launch(window: Window): usize {
    const worker = thread.spawn(async move (): usize => {
      const named = await measureNamed(2);
      const measured = await window.measure("x");
      return named + measured;
    });
    return await worker;
  }

  async function sized(window: Window): usize {
    const worker = thread.spawn(async move (): usize => (await window.measure("ab")) + 1);
    return await worker;
  }

  async function settle(): i32 {
    let total: i32 = 0;
    total = await publish(this.base);
    return total + await bump(total);
  }

  async function placed(value: i32): i32 {
    let total: i32 = 0;
    total = await on thread.main publish(value);
    return total;
  }

  @thread(main)
  async function onMain(): i32 {
    let total: i32 = 0;
    total = await on thread.main publish(this.base);
    total = await publish(total);
    return total;
  }

  @thread(main)
  async function published(): i32 {
    return this.base + 100;
  }

  async function invoke(): i32 {
    return await this.published();
  }
}

// On thread.main by its type.
@thread(main)
class Panel {
  base: i32;

  constructor(base: i32) {
    this.base = base;
  }

  async function launch(window: Window): usize {
    const worker = thread.spawn(async move (): usize => {
      const named = await measureNamed(3);
      const measured = await window.measure("yz");
      return named + measured;
    });
    return await worker;
  }

  async function settle(): i32 {
    let sum: i32 = 0;
    sum = await publish(this.base);
    const more = await publish(sum);
    return more;
  }

  async function placed(): i32 {
    let sum: i32 = 0;
    sum = await on thread.main publish(this.base);
    const more = await on thread.main publish(sum);
    return more + await on thread.main bump(sum);
  }

  function direct(): i32 {
    return bump(this.base);
  }
}

@thread(main)
async function main(): i32 {
  const window = new Window("a");
  const launcher = new Launcher(1);
  console.log(`launcher launch ${await launcher.launch(window)}`);
  console.log(`launcher sized ${await launcher.sized(window)}`);
  console.log(`launcher settle ${await launcher.settle()}`);
  console.log(`launcher placed ${await launcher.placed(4)}`);
  console.log(`launcher onMain ${await launcher.onMain()}`);
  console.log(`launcher invoke ${await launcher.invoke()}`);
  const panel = new Panel(1);
  console.log(`panel launch ${await panel.launch(window)}`);
  console.log(`panel settle ${await panel.settle()}`);
  console.log(`panel placed ${await panel.placed()}`);
  console.log(`panel direct ${panel.direct()}`);
  return 0;
}
