// The method shapes of thread-main-method-hops.zs that only the native
// compiler runs: a method that returns its worker's Task, and a worker a
// method spawns that hops through a `@thread(main)` function value.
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

type Measure = @thread(main) (extra: usize) => usize;

@thread(main)
function measureNamed(extra: usize): usize {
  return extra + 1;
}

// Not on thread.main.
class Launcher {
  base: usize;

  constructor(base: usize) {
    this.base = base;
  }

  function launch(window: Window): Task<usize> {
    return thread.spawn(async move (): usize => {
      const named = await measureNamed(2);
      const measured = await window.measure("x");
      return named + measured;
    });
  }

  async function measured(measure: Measure): usize {
    const worker = thread.spawn(async move (): usize => {
      const first = await measure(2);
      return first + await measure(first);
    });
    return await worker;
  }
}

// On thread.main by its type.
@thread(main)
class Panel {
  base: usize;

  constructor(base: usize) {
    this.base = base;
  }

  function launch(window: Window): Task<usize> {
    return thread.spawn(async move (): usize => {
      const named = await measureNamed(3);
      return named + await window.measure("yz");
    });
  }

  async function measured(measure: Measure): usize {
    const worker = thread.spawn(async move (): usize => (await measure(5)) + 1);
    return await worker;
  }
}

@thread(main)
async function main(): i32 {
  const window = new Window("a");
  const launcher = new Launcher(1);
  const launched = launcher.launch(window);
  console.log(`launcher launch ${await launched}`);
  console.log(`launcher measured ${await launcher.measured(measureNamed)}`);
  const panel = new Panel(2);
  const panelled = panel.launch(window);
  console.log(`panel launch ${await panelled}`);
  console.log(`panel measured ${await panel.measured(measureNamed)}`);
  return 0;
}
