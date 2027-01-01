import console from "std/console";
import { AsyncGenerator, Generator } from "std/iteration";

// A yielded or thrown value is built as the type its function declares, as a
// returned one is: a bare `Option.none`, a closure, or an implementor where a
// trait value is expected.

class Held {
  name: String;
  constructor(name: String) { this.name = name; }
  deinit { console.log(`released ${this.name}`); }
}

trait Named {
  function called(): String;
}

struct Cat implements Named {
  name: String;
  function called(): String { return copy this.name; }
}

function evens(count: i32): Generator<Option<i32>> {
  let at = 0;
  while (at < count) {
    yield at % 2 == 0 ? Option.some(at) : Option.none;
    at = at + 1;
  }
  yield Option.none;
}

async function names(count: i32): AsyncGenerator<Option<String>> {
  let at = 0;
  while (at < count) {
    if (at == 1) yield Option.none;
    else yield Option.some(`name ${at}`);
    at = at + 1;
  }
}

function sizes(held: Held): Generator<() => usize> {
  yield (): usize => 7;
  yield move (): usize => held.name.byteLength;
}

function animals(): Generator<Named> {
  yield Cat({ name: "tom" });
}

function check(value: i32): i32 throws Option<i32> {
  if (value == 0) throw Option.none;
  if (value > 2) throw value > 9 ? Option.none : Option.some(value);
  return value;
}

function later(held: Held): i32 throws () => usize {
  throw move (): usize => held.name.byteLength;
}

function told(value: i32): void {
  match (attempt check(value)) {
    success(kept) => console.log(`kept ${kept}`);
    failure(found) => {
      match (found) {
        some(small) => console.log(`refused ${small}`);
        none => console.log("refused");
      }
    }
  }
}

function yielded(): void {
  for (const found of evens(3)) {
    match (found) {
      some(even) => console.log(`even ${even}`);
      none => console.log("odd");
    }
  }
  for (const size of sizes(new Held("first"))) {
    console.log(`size ${size()}`);
  }
  for (const animal of animals()) {
    const name = animal.called();
    console.log(name);
  }
}

async function main(): i32 {
  yielded();
  for await (const name of names(3)) {
    match (name) {
      some(text) => console.log(text);
      none => console.log("no name");
    }
  }
  told(0);
  told(1);
  told(5);
  told(12);
  match (attempt later(new Held("second"))) {
    success(_) => console.log("nothing thrown");
    failure(size) => console.log(`size ${size()}`);
  }
  return 0;
}
