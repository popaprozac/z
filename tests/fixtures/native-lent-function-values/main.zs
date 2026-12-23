import console from "std/console";

// A stored function value passed to a borrowed parameter is lent, not kept: each
// callee below calls it, and its owner calls it again afterward. The closures
// own a String, so a reference taken and never released is a leak, and one
// released twice is a use after free.

async function load(value: i32): i32 { return value; }

async function awaits(in operation: async () => i32): i32 {
  return await operation();
}

async function calls(in run: () => i32): i32 { return run(); }

async function replace(inout run: () => i32): void { run = counter(`${"twelve bytes"}`); }

class Runner {
  bias: i32;
  held: () => i32;

  constructor(in run: () => i32, held: () => i32) {
    this.bias = run();
    this.held = held;
  }

  function now(in run: () => i32): i32 { return run() + this.bias; }
  async function later(in run: () => i32): i32 { return run() + this.bias; }
  static async function shared(in run: () => i32): i32 { return run(); }
}

function counter(text: String): () => i32 {
  return move () => i32(text.byteLength);
}

// A frame of its own holds the function value across each await.
async function frame(): i32 {
  const run = counter(`${"a string long enough to live on the heap"}`);
  const first = await calls(run);
  const second = await calls(run);
  return first + second + run();
}

async function main(): i32 {
  const operation: async () => i32 = async () => await load(4);
  console.log(await awaits(operation), await awaits(operation), await operation());

  const run = counter(`${"another string long enough to be on the heap"}`);
  console.log(await calls(run), run());

  const held = counter(`${"a third string, also on the heap"}`);
  const runner = new Runner(run, held);
  console.log(runner.bias, runner.now(run), await runner.later(run), await Runner.shared(run));
  // A field is a stored value too.
  console.log(await calls(runner.held), runner.now(runner.held), run());

  const show: async (in run: () => i32) => i32 = async (in run: () => i32) => run();
  console.log(await show(run), run());

  // `inout` lends the same storage, to be replaced.
  let swapped = counter(`${"abc"}`);
  await replace(inout swapped);
  console.log(swapped());

  console.log(await frame());
  return 0;
}
