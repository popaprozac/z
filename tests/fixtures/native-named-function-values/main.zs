import console from "std/console";
import { Map } from "std/collections";
import { Step, triple, three, apply } from "./lib.zs";

// A function named by an identifier becomes a function value wherever one
// is stored: pushed, given to an Array constructor, set in a Map, or made
// the payload of a variant.

function one(): i32 { return 1; }
function two(): i32 { return 2; }
function negate(value: i32): i32 { return 0 - value; }
function double(value: i32): i32 { return value * 2; }

type Unary = (value: i32) => i32;

enum Local {
  run Unary,
  skip,
}

struct Menu {
  items: Array<() => i32>;
}

class Board {
  items: Array<() => i32>;

  function add(inout this, item: () => i32): void {
    this.items.push(item);
  }
}

function pushed(): i32 {
  let makers = Array<() => i32>();
  makers.push(one);
  makers.push(two);
  makers.push(three);
  const held: () => i32 = two;
  makers.push(held);
  let sum = 0;
  for (const maker of makers) {
    sum = sum * 10 + maker();
  }
  return sum;
}

function constructed(): i32 {
  let slots = Array<() => i32>(one, two);
  slots[0] = two;
  let sum = 0;
  for (const slot of slots) {
    sum = sum * 10 + slot();
  }
  return sum;
}

function mapped(): i32 {
  let table = Map<String, () => i32>();
  table.set("one", one);
  table.set("two", two);
  let sum = i32(table.length);
  match (table.get("two")) {
    some(run) => sum = sum * 10 + run();
    none => {}
  }
  return sum;
}

function fields(): i32 {
  let menu = Menu({ items: Array<() => i32>() });
  menu.items.push(one);
  menu.items.push(two);
  let board = new Board({ items: Array<() => i32>() });
  board.add(two);
  board.items.push(one);
  let sum = 0;
  for (const item of menu.items) {
    sum = sum * 10 + item();
  }
  for (const item of board.items) {
    sum = sum * 10 + item();
  }
  return sum;
}

function payloads(): i32 {
  const first = Option<Unary>.some(negate);
  const second: Option<Unary> = Option.some(double);
  let sum = 0;
  match (in first) {
    some(run) => sum = run(5);
    none => {}
  }
  match (in second) {
    some(run) => sum = sum + run(2);
    none => {}
  }
  const local = Local.run(double);
  match (in local) {
    run(work) => sum = sum * 10 + work(4);
    skip => {}
  }
  return sum;
}

function main(): i32 {
  console.log(`${pushed()} ${constructed()} ${mapped()} ${fields()} ${payloads()}`);
  const flipped = Step.run(negate);
  const tripled = Step.run(triple);
  const skipped = Step.skip;
  console.log(`${apply(flipped, 3)} ${apply(tripled, 3)} ${apply(skipped, 3)}`);
  return 0;
}
