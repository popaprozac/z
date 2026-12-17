// A constructor spawns workers as any synchronous function does natively;
// Stage 0 takes `thread.spawn` only in async functions. A Task the constructor
// drops joins before the object is returned; one stored in a field joins when
// the object is destroyed. A deinit spawns the same way.
import console from "std/console";
import { thread } from "std/thread";

function sleepMs(ms: i32): void = raw c {
  struct timespec t = { ms / 1000, (ms % 1000) * 1000000L };
  nanosleep(&t, 0);
}

async function doubled(value: i32): i32 {
  return value * 2;
}

@thread(main)
function measureNamed(extra: usize): usize {
  return extra + 1;
}

class Dropped {
  base: i32;

  constructor(base: i32) {
    this.base = base;
    const worker = thread.spawn(move (): void => {
      sleepMs(20);
      console.log(`dropped worker ${base}`);
    });
  }
}

// The worker's `return` is the worker's, not the constructor's.
class Returning {
  base: i32;

  constructor(base: i32) {
    this.base = base;
    const worker = thread.spawn(move (): i32 => {
      const next = base + 1;
      console.log(`returning worker ${next}`);
      return next;
    });
  }
}

// An async worker that awaits runs as a frame of its own.
class Awaiting {
  base: i32;

  constructor(base: i32) {
    this.base = base;
    const worker = thread.spawn(async move (): void => {
      const value = await doubled(base);
      console.log(`awaiting worker ${value}`);
    });
  }
}

class Holder {
  worker: Task<void>;

  constructor(label: String) {
    this.worker = thread.spawn(move (): void => {
      sleepMs(20);
      console.log(`held worker ${label}`);
    });
  }
}

// A deinit spawns as a constructor does.
class Closer {
  base: i32;

  constructor(base: i32) {
    this.base = base;
  }

  deinit {
    const base = this.base;
    const worker = thread.spawn(move (): void => {
      console.log(`closing worker ${base}`);
    });
  }
}

// On thread.main: the worker hops back to a `@thread(main)` function while
// the constructor waits for it, as a synchronous `@thread(main)` function's
// worker does.
@thread(main)
class Panel {
  base: usize;

  constructor(base: usize) {
    this.base = base;
    const worker = thread.spawn(async move (): void => {
      const named = await measureNamed(base);
      console.log(`panel worker ${named}`);
    });
    // An expression worker that places work there lifts as a block worker.
    const sized = thread.spawn(async move (): usize => (await measureNamed(base)) + 1);
  }
}

@thread(main)
async function main(): i32 {
  const dropped = new Dropped(1);
  console.log(`dropped ${dropped.base}`);
  const returning = new Returning(2);
  console.log(`returning ${returning.base}`);
  const awaiting = new Awaiting(3);
  console.log(`awaiting ${awaiting.base}`);
  {
    const holder = new Holder("h");
    console.log("holder made");
  }
  console.log("holder gone");
  {
    const closer = new Closer(5);
    console.log(`closer ${closer.base}`);
  }
  console.log("closer gone");
  const panel = new Panel(4);
  console.log(`panel ${panel.base}`);
  return 0;
}
