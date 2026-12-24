// Arguments run left to right, a value made for the call included. Each `step`
// prints its number, so every line counts up. Such a value used to be made
// ahead of its whole statement.
import console from "std/console";

struct Named {
  name: String;
  n: i32;
}

struct Point {
  x: i32;
  y: i32;
}

class Total {
  value: i32;
  constructor(a: i32, in items: Array<i32>, b: i32) {
    this.value = a + items[0] + b;
  }
  function plus(a: i32, in items: Array<i32>, b: i32): i32 {
    return this.value + a + items[0] + b;
  }
}

function step(n: i32): i32 {
  console.log(`${n}`);
  return n;
}

function first(in items: Array<i32>): i32 { return items[0]; }
function named(in value: Named): i32 { return value.n; }
function point(in value: Point): i32 { return value.x; }
function size(in text: String): i32 { return i32(text.byteLength); }
function sum(a: i32, b: i32, c: i32): i32 { return a + b + c; }

function checked(in items: Array<i32>): i32 throws String {
  if (items[0] < 0) throw "negative";
  return items[0];
}

function calls(): void {
  console.log("arguments");
  sum(step(1), first(Array<i32>(step(2))), step(3));
  sum(step(4), named(Named({ name: "x", n: step(5) })), step(6));
  sum(step(7), point(Point({ x: step(8), y: 0 })), size(`${step(9)}`));
  console.log("nested");
  sum(step(1), first(Array<i32>(first(Array<i32>(step(2))), step(3))), step(4));
  console.log("members");
  const total = new Total(step(1), Array<i32>(step(2)), step(3));
  total.plus(step(4), Array<i32>(step(5)), step(6));
}

function operators(): i32 {
  console.log("operators");
  const value = step(1) * 100 + first(Array<i32>(step(2))) * 10 + step(3);
  if (step(4) < first(Array<i32>(step(5))) && first(Array<i32>(step(6))) == 6) step(7);
  // The skipped side makes nothing.
  if (step(8) == 0 && first(Array<i32>(step(0))) == 0) step(0);
  return sum(value, step(9), first(Array<i32>(step(10))));
}

function throwing(): i32 throws String {
  console.log("throwing");
  return sum(step(1), try checked(Array<i32>(step(2))), first(Array<i32>(step(3))));
}

async function later(n: i32): i32 {
  return step(n);
}

async function main(): i32 {
  calls();
  console.log(`operators ${operators()}`);
  const thrown = attempt throwing();
  console.log("async");
  sum(step(1), first(Array<i32>(await later(2))), step(3));
  return 0;
}
