import console from "std/console";
import { Iterator } from "std/iteration";

// A `for` loop over a struct that implements `Iterator<T>`: each pass calls
// `next`, and the loop ends on `none`. A stored iterator is stepped in place
// through `inout`; a temporary one belongs to the loop.

struct Countdown implements Iterator<i32> {
  current: i32;

  function next(inout this): Option<i32> {
    if (this.current == 0) {
      return Option.none;
    }
    const value = this.current;
    this.current = this.current - 1;
    return Option.some(value);
  }
}

struct Point { x: i32; y: i32; }

enum Step { up, down }

// Yields a struct, and keeps more state than a counter.
struct Diagonal implements Iterator<Point> {
  at: i32;
  limit: i32;
  stride: i32;

  function next(inout this): Option<Point> {
    if (this.at >= this.limit) return Option.none;
    const point = Point({ x: this.at, y: this.at * this.stride });
    this.at = this.at + 1;
    return Option.some(point);
  }
}

struct Zigzag implements Iterator<Step> {
  remaining: u8;

  function next(inout this): Option<Step> {
    if (this.remaining == 0) return Option.none;
    this.remaining = this.remaining - 1;
    return Option.some(this.remaining % 2 == 0 ? Step.up : Step.down);
  }
}

struct Holder {
  label: String;
  counter: Countdown;
}

function make(start: i32): Countdown {
  return Countdown({ current: start });
}

// Through a parameter: the caller's iterator is the one stepped.
function drain(inout counter: Countdown, limit: i32): i32 {
  let taken = 0;
  for (const value of inout counter) {
    taken = taken + value;
    if (taken >= limit) break;
  }
  return taken;
}

function firstAbove(floor: i32): i32 {
  for (const value of make(9)) {
    if (value % 2 == 0) continue;
    if (value < floor) return value;
  }
  return -1;
}

function main(): i32 {
  let countdown = Countdown({ current: 3 });
  let total = 0;
  for (const value of inout countdown) {
    console.log(`countdown ${value}`);
    total = total + value;
  }
  // Spent: a second loop over the same storage runs no passes.
  for (const value of inout countdown) {
    total = total + 100 * value;
  }
  console.log(`total ${total} left ${countdown.current}`);

  for (const point of Diagonal({ at: 1, limit: 4, stride: 3 })) {
    console.log(`point ${point.x},${point.y}`);
  }

  let ups = 0;
  for (const step of Zigzag({ remaining: 5 })) {
    match (step) {
      up => ups = ups + 1;
      down => {}
    }
  }
  console.log(`ups ${ups}`);

  // The body may change the iterator between steps.
  let skipping = make(6);
  for (const value of inout skipping) {
    console.log(`skipping ${value}`);
    if (value == 5) skipping.current = 2;
  }

  let holder = Holder({ label: "held", counter: make(4) });
  let held = 0;
  for (const value of inout holder.counter) {
    held = held + value;
  }
  console.log(`${holder.label} ${held}`);

  let shared = make(5);
  const first = drain(inout shared, 9);
  const rest = drain(inout shared, 100);
  console.log(`drain ${first} ${rest}`);

  // Nested: the inner iterator is made again each outer pass.
  let pairs = 0;
  for (const outer of make(2)) {
    for (const inner of make(outer)) {
      pairs = pairs + outer * inner;
    }
  }
  console.log(`pairs ${pairs} first ${firstAbove(6)} ${firstAbove(0)}`);
  return 0;
}
