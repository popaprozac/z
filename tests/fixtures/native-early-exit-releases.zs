import console from "std/console";
import { Generator } from "std/iteration";
import { delay } from "std/time";

// Every value is released exactly once however a function or a block is left:
// a `try` that fails before a value's move, a `return` out of a loop or a
// branch ahead of it, an operand that never runs, a `select` out of a loop over
// a generator, either arm of a conditional that holds a `try` or a `match`, and
// a `break` or a `continue` out of an initializer.

struct Failure {
  code: i32;
}

class Item {
  id: i32;

  deinit {
    console.log(`  released item ${this.id}`);
  }
}

struct Note {
  id: i32;

  deinit {
    console.log(`  released note ${this.id}`);
  }
}

class Shelf {
  item: Item;

  function pick(flag: boolean, fails: boolean): Item throws Failure {
    return flag ? this.item : try makeItem(2, fails);
  }

  function keep(note: Note, fails: boolean): i32 throws Failure {
    const n = try check(fails);
    return n + consume(move note);
  }
}

function check(fails: boolean): i32 throws Failure {
  if (fails) throw Failure({ code: 7 });
  return 1;
}

function makeItem(id: i32, fails: boolean): Item throws Failure {
  try check(fails);
  return new Item({ id });
}

function makeNote(id: i32, fails: boolean): Note throws Failure {
  try check(fails);
  return Note({ id });
}

function consume(note: Note): i32 {
  console.log(`  consumed note ${note.id}`);
  return note.id;
}

function seen(note: Note): boolean {
  return consume(move note) > 0;
}

function report(name: String, outcome: Result<i32, Failure>): void {
  match (outcome) {
    success(value) => console.log(`${name}: ${value}`);
    failure(error) => console.log(`${name}: failed ${error.code}`);
  }
}

// A value that moves after a `try`.
function moved(fails: boolean): i32 throws Failure {
  const note = Note({ id: 1 });
  const n = try check(fails);
  return n + consume(move note);
}

function returned(fails: boolean): Note throws Failure {
  const note = Note({ id: 2 });
  try check(fails);
  return note;
}

function useReturned(fails: boolean): i32 throws Failure {
  const note = try returned(fails);
  return note.id;
}

// The first note is gone when the `try` fails; the second is not.
function between(fails: boolean): i32 throws Failure {
  const first = Note({ id: 3 });
  const second = Note({ id: 4 });
  consume(move first);
  const n = try check(fails);
  return n + consume(move second);
}

function eachPass(in numbers: Array<i32>, fails: boolean): i32 throws Failure {
  let total = 0;
  for (const number of numbers) {
    const note = Note({ id: number });
    try check(fails);
    total = total + consume(move note);
  }
  return total;
}

async function withoutWaiting(fails: boolean): i32 throws Failure {
  const note = Note({ id: 5 });
  const n = try check(fails);
  return n + consume(move note);
}

function beforeMoves(fails: boolean): void {
  const numbers = Array<i32>(10, 11);
  const shelf = new Shelf({ item: new Item({ id: 1 }) });
  const run: (fails: boolean) => i32 throws Failure = (fails: boolean): i32 throws Failure => {
    const note = Note({ id: 6 });
    const n = try check(fails);
    return n + consume(move note);
  };
  report("moved", attempt moved(fails));
  report("returned", attempt useReturned(fails));
  report("between", attempt between(fails));
  report("each pass", attempt eachPass(numbers, fails));
  report("method", attempt shelf.keep(Note({ id: 7 }), fails));
  report("closure", attempt run(fails));
}

// A loop and a branch that return before the move, and operands that may not
// run.
function firstOr(in numbers: Array<i32>): i32 {
  const note = Note({ id: 20 });
  for (const number of numbers) {
    return number;
  }
  return consume(move note);
}

function branchOr(flag: boolean): i32 {
  const note = Note({ id: 23 });
  const value = if (flag) {
    return 9;
  } else {
    select 1;
  };
  return value + consume(move note);
}

function bothTrue(first: boolean): boolean {
  const note = Note({ id: 21 });
  return first && seen(move note);
}

function eitherTrue(first: boolean): boolean {
  const note = Note({ id: 22 });
  return first || seen(move note);
}

// A generator that a loop made goes with the loop.
function items(): Generator<Item> {
  const kept = new Item({ id: 30 });
  yield new Item({ id: 31 });
  yield new Item({ id: 32 });
  console.log(`  ended with item ${kept.id}`);
}

function selectInBranch(flag: boolean): i32 {
  const got = if (flag) {
    for (const item of items()) {
      select item.id;
    }
    select 0;
  } else {
    select 5;
  };
  return got;
}

function selectFromLoop(wanted: i32): i32 {
  const got = for (const item of items()) {
    if (item.id == wanted) {
      select item.id;
    }
  } else {
    select 0;
  };
  return got;
}

// Both loops are left at once, and the item of each.
function selectFromTwo(): i32 {
  const got = for (const outer of items()) {
    for (const inner of items()) {
      if (inner.id > outer.id) {
        select outer.id + inner.id;
      }
    }
  } else {
    select 0;
  };
  return got;
}

// The generator is the function's own, so it stays after the loop.
function selectFromStored(): i32 {
  const source = items();
  const got = for (const item of source) {
    select item.id;
  } else {
    select 0;
  };
  console.log("  left the loop");
  return got;
}

// The arm that is not chosen leaves its value with its owner.
function shared(flag: boolean, fails: boolean): i32 throws Failure {
  const held = new Item({ id: 1 });
  const chosen = flag ? held : try makeItem(2, fails);
  return chosen.id * 10 + held.id;
}

function sharedSecond(flag: boolean, fails: boolean): i32 throws Failure {
  const held = new Item({ id: 1 });
  let chosen = new Item({ id: 3 });
  chosen = flag ? try makeItem(2, fails) : held;
  return chosen.id * 10 + held.id;
}

function givenUp(flag: boolean, fails: boolean): i32 throws Failure {
  const held = Note({ id: 1 });
  const chosen = flag ? held : try makeNote(2, fails);
  return chosen.id;
}

function fromField(flag: boolean, fails: boolean): i32 throws Failure {
  const shelf = new Shelf({ item: new Item({ id: 1 }) });
  const chosen = try shelf.pick(flag, fails);
  return chosen.id * 10 + shelf.item.id;
}

function fromElement(flag: boolean, fails: boolean): i32 throws Failure {
  const list = Array<Item>(new Item({ id: 1 }));
  const chosen = flag ? list[0] : try makeItem(2, fails);
  return chosen.id * 10 + list[0].id;
}

function fromFieldOrMatch(flag: boolean, found: Option<i32>): i32 {
  const shelf = new Shelf({ item: new Item({ id: 1 }) });
  const chosen = flag ? shelf.item : match (found) {
    some(id) => new Item({ id });
    none => shelf.item;
  };
  return chosen.id * 10 + shelf.item.id;
}

function pair(first: Note, second: Item): Note {
  return Note({ id: first.id * 10 + second.id });
}

function found(id: i32): Option<Item> {
  if (id == 3) return Option<Item>.none;
  return Option.some(new Item({ id }));
}

// The note is made before the loop is left; `made` never is.
function leftByBreak(fails: boolean): i32 throws Failure {
  let id: i32 = 0;
  while (id < 5) {
    id = id + 1;
    const made = pair(try makeNote(id, fails), match (found(id)) { some(item) => item; none => break; });
    console.log(`  made ${made.id}`);
  }
  return id;
}

function leftByContinue(fails: boolean): i32 throws Failure {
  let id: i32 = 1;
  while (id < 4) {
    id = id + 1;
    const made = pair(try makeNote(id, fails), match (found(id)) { some(item) => item; none => continue; });
    console.log(`  made ${made.id}`);
  }
  return id;
}

// The `break` also leaves the block that gives `size` its value.
function leftFromInside(fails: boolean): i32 throws Failure {
  let id: i32 = 1;
  while (id < 5) {
    id = id + 1;
    const size = if (id > 1) {
      const outer = Note({ id: id + 50 });
      const made = pair(try makeNote(id, fails), match (found(id)) { some(item) => item; none => break; });
      select made.id + outer.id;
    } else {
      select 0;
    };
    console.log(`  size ${size}`);
  }
  return id;
}

async function acrossWaits(flag: boolean, fails: boolean): i32 throws Failure {
  const held = new Item({ id: 1 });
  await delay(1);
  const chosen = flag ? held : try makeItem(2, fails);
  await delay(1);
  return chosen.id * 10 + held.id;
}

async function conditionals(flag: boolean, fails: boolean): void {
  console.log(`flag ${flag}, fails ${fails}`);
  report("shared", attempt shared(flag, fails));
  report("shared second", attempt sharedSecond(flag, fails));
  report("given up", attempt givenUp(flag, fails));
  report("field", attempt fromField(flag, fails));
  report("element", attempt fromElement(flag, fails));
  report("across waits", attempt await acrossWaits(flag, fails));
}

async function main(): i32 {
  beforeMoves(true);
  beforeMoves(false);
  report("without waiting", attempt await withoutWaiting(true));
  report("without waiting", attempt await withoutWaiting(false));

  const some = Array<i32>(8);
  const empty = Array<i32>();
  console.log(`first: ${firstOr(some)}`);
  console.log(`first: ${firstOr(empty)}`);
  console.log(`branch or: ${branchOr(true)}`);
  console.log(`branch or: ${branchOr(false)}`);
  console.log(`both: ${bothTrue(false)}`);
  console.log(`both: ${bothTrue(true)}`);
  console.log(`either: ${eitherTrue(true)}`);
  console.log(`either: ${eitherTrue(false)}`);

  console.log(`branch: ${selectInBranch(true)}`);
  console.log(`branch: ${selectInBranch(false)}`);
  console.log(`loop: ${selectFromLoop(32)}`);
  console.log(`loop: ${selectFromLoop(1)}`);
  console.log(`two loops: ${selectFromTwo()}`);
  console.log(`stored: ${selectFromStored()}`);

  await conditionals(true, true);
  await conditionals(true, false);
  await conditionals(false, true);
  await conditionals(false, false);
  console.log(`field or match: ${fromFieldOrMatch(true, Option.none)}`);
  console.log(`field or match: ${fromFieldOrMatch(false, Option.some(4))}`);
  console.log(`field or match: ${fromFieldOrMatch(false, Option.none)}`);

  report("left by break", attempt leftByBreak(false));
  report("left by break", attempt leftByBreak(true));
  report("left by continue", attempt leftByContinue(false));
  report("left from inside", attempt leftFromInside(false));
  return 0;
}
