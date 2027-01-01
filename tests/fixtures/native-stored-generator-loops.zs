import console from "std/console";
import { Generator } from "std/iteration";

// A stored generator is stepped like any stored iterator: a loop with `inout`
// leaves it where it stopped, and releases each value as its pass ends.

class Held {
  name: String;
  constructor(name: String) { this.name = name; }
  deinit { console.log(`released ${this.name}`); }
}

function held(count: i32): Generator<Held> {
  let at = 0;
  while (at < count) {
    yield new Held(`h${at}`);
    at = at + 1;
  }
}

// `void` says that there is no last value.
function sizes(): Generator<i32, void> {
  yield 1;
  yield 2;
}

class Page {
  parts: Generator<Held>;
  constructor() { this.parts = held(3); }
}

function continued(): void {
  let all = held(3);
  for (const one of inout all) {
    console.log(one.name);
    if (one.name == "h1") break;
  }
  console.log("between");
  for (const one of inout all) {
    console.log(one.name);
  }
}

// Each pass steps the generator its place holds then.
function replaced(): void {
  let all = held(4);
  let passes = 0;
  for (const one of inout all) {
    console.log(one.name);
    passes = passes + 1;
    if (passes == 2) all = held(1);
  }
}

function fromField(): void {
  let page = new Page();
  for (const one of inout page.parts) {
    console.log(one.name);
    if (one.name == "h1") break;
  }
}

function main(): i32 {
  continued();
  replaced();
  fromField();
  for (const size of sizes()) {
    console.log(`${size}`);
  }
  return 0;
}
