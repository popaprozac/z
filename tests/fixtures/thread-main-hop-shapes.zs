// An awaited call to main-only code hops to thread.main wherever it sits: in
// an assigned value, beside another hop in one expression, or inside a larger
// expression that is a worker's whole body.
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

type Publish = @thread(main) (value: i32) => i32;

@thread(main)
function publish(value: i32): i32 {
  return value + 1;
}

@thread(main)
async function settle(value: i32): i32 {
  return value * 2;
}

// Not on thread.main: each awaited call hops there, assigned or not.
async function run(operation: Publish): i32 {
  let total: i32 = 0;
  total = await publish(1);
  total = total + await operation(total);
  return total + (await publish(10)) * (await operation(20));
}

// Already on thread.main: the placement is the call itself.
@thread(main)
async function settled(): i32 {
  let total: i32 = 0;
  total = await on thread.main settle(4);
  return total;
}

@thread(main)
async function main(): i32 {
  console.log(`run ${await run(publish)}`);
  console.log(`settled ${await settled()}`);
  const window = new Window("main");
  const label = new Window("label");
  const measure = @thread(main) move (extra: usize): usize => label.title.byteLength + extra;
  const sized = thread.spawn(async move (): usize => (await window.measure("ab")) + 1);
  console.log(`sized ${await sized}`);
  const valued = thread.spawn(async move (): usize => await measure(2));
  console.log(`valued ${await valued}`);
  const doubler = @thread(main) (value: i32): i32 => value * 2;
  const assigned = thread.spawn(async move (): i32 => {
    let value: i32 = 0;
    value = await publish(5);
    value = await doubler(value);
    return value;
  });
  console.log(`assigned ${await assigned}`);
  return 0;
}
