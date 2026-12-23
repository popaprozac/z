// An awaited hop evaluates its arguments where it is written, in order,
// before it hops: only the call runs on thread.main. The worker computes
// arguments from values that never cross, passes its own storage by `in`,
// `inout`, `out`, and `move`, hops inside an argument, and hands a
// main-isolated class it carries straight to a `@thread(main)` function.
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

// Mutable, so it never crosses to thread.main: only what it computes does.
class Ticket {
  next: i32;

  constructor(next: i32) {
    this.next = next;
  }

  function take(inout this): i32 {
    const taken = this.next;
    this.next = this.next + 1;
    return taken;
  }
}

@thread(main)
function order(first: i32, second: i32, third: i32): i32 {
  return first * 100 + second * 10 + third;
}

@thread(main)
function seed(): i32 {
  return 4;
}

@thread(main)
function double(value: i32): i32 {
  return value * 2;
}

@thread(main)
function inspect(in text: String): usize {
  return text.byteLength;
}

@thread(main)
function bump(inout count: i32): void {
  count = count + 1;
}

@thread(main)
async function settle(inout count: i32): void {
  count = count * 10;
}

@thread(main)
function fill(out value: i32): void {
  value = 3;
}

@thread(main)
function take(text: String): usize {
  return text.byteLength;
}

@thread(main)
function frame(window: Window, width: usize): usize {
  return window.title.byteLength + width;
}

@thread(main)
async function main(): i32 {
  const window = new Window("main");
  const worker = thread.spawn(async move (): usize => {
    const ticket = new Ticket(1);
    const ordered = await order(ticket.take(), ticket.take(), ticket.take());
    console.log(`ordered ${ordered}`);
    const doubled = await double(await seed());
    console.log(`doubled ${doubled}`);
    const text = "hello";
    const inspected = await inspect(text);
    const copied = await take(copy text);
    let count: i32 = 1;
    await bump(inout count);
    await settle(inout count);
    console.log(`count ${count}`);
    let filled: i32;
    await fill(out filled);
    console.log(`filled ${filled}`);
    const owned = "owned";
    const taken = await take(move owned);
    const framed = await frame(window, usize(count));
    const measured = await window.measure("ab");
    return inspected + copied + taken + framed + measured;
  });
  console.log(`total ${await worker}`);
  return 0;
}
