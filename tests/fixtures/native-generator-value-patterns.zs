import console from "std/console";
import { Generator } from "std/iteration";

// An object pattern in a `for` over a generator's values: the pattern's
// names take the fields of each value, which own nothing. Fields named like
// C keywords are read through every kind of pattern.

struct Point {
  x: i32;
  y: i32;
}

struct Sample {
  at: Point;
  weight: f64;
  active: boolean;
  id: i32;
}

struct Odd {
  signed: i32;
  register: i32;
  template: i32;
  z_signed: i32;
}

enum Held {
  odd Odd,
  nothing,
}

function samples(count: i32): Generator<Sample> {
  let index = 0;
  while (index < count) {
    yield Sample({ at: Point({ x: index, y: index * 2 }), weight: 1.5, active: index != 1, id: index });
    index = index + 1;
  }
}

// A generator's own loop over another generator.
function ids(count: i32): Generator<i32> {
  let sum = 0;
  for (const { id, active } of samples(count)) {
    if (active) sum = sum + id;
  }
  yield sum;
  yield count;
}

function odds(): Generator<Odd> {
  yield Odd({ signed: 1, register: 2, template: 3, z_signed: 4 });
  yield Odd({ signed: 10, register: 20, template: 30, z_signed: 40 });
}

function fromMatch(held: Held): i32 {
  return match (in held) {
    odd({ signed: plain, register: kind, template: fallback }) => plain + kind + fallback;
    nothing => 0;
  };
}

// A generator's frame keeps a loop element and a match payload across a yield.
function spread(rows: Array<Odd>, held: Held): Generator<i32> {
  for (const { signed: plain, template: fallback } of rows) {
    yield plain;
    yield fallback;
  }
  match (in held) {
    odd({ register: kind, z_signed: marked }) => {
      yield kind;
      yield marked;
    }
    nothing => {}
  }
}

function main(): i32 {
  for (const { at, weight, active: enabled, id } of samples(4)) {
    if (!enabled) continue;
    if (id == 3) break;
    const doubled = at.x + at.y;
    console.log(`sample ${id} at ${at.x},${at.y} doubled ${doubled} weight ${weight}`);
  }
  const stream = samples(2);
  let total = 0;
  for (const { id, at } of stream) {
    total = total + id + at.x + at.y;
  }
  console.log(`total ${total}`);
  for (const value of ids(3)) {
    console.log(`ids ${value}`);
  }
  let keywords = 0;
  for (const { signed: plain, register: kind, template: fallback, z_signed: marked } of odds()) {
    keywords = keywords + plain + kind + fallback + marked;
  }
  console.log(`generator ${keywords}`);
  let rows = Array<Odd>();
  rows.push(Odd({ signed: 5, register: 6, template: 7, z_signed: 8 }));
  let sum = 0;
  for (const { signed: plain, register: kind, template: fallback } of rows) {
    sum = sum + plain + kind + fallback;
  }
  console.log(`collection ${sum}`);
  console.log(`match ${fromMatch(Held.odd(Odd({ signed: 1, register: 1, template: 1, z_signed: 9 })))}`);
  for (const value of spread(move rows, Held.odd(Odd({ signed: 0, register: 11, template: 0, z_signed: 12 })))) {
    console.log(`spread ${value}`);
  }
  return 0;
}
