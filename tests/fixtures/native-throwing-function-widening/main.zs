import console from "std/console";
import helpers from "./helpers.zs";
import { ping, triple } from "./helpers.zs";

// A synchronous function that cannot fail, given where the same function type
// plus `throws E` is expected: a named function, a local, an element, a field,
// a temporary, a capture, an `in` loan, an initializer, an assignment, a
// return, a struct field, a method argument, an imported function, and the
// elements of an `Array` of throwing functions. Each call is a success.
enum NotReady { loading }

struct Holder {
  run: () => void;
}

struct Fallible {
  run: () => void throws NotReady;
}

class Registry {
  count: i32;

  function register(inout this, body: () => void throws NotReady): void {
    match (attempt body()) {
      success => this.count = this.count + 1;
      failure(_) => this.count = this.count + 100;
    }
  }
}

function sink(): void {
  console.log("sink");
}

function twice(value: i32): i32 {
  return value * 2;
}

function make(): () => void {
  return () => console.log("made");
}

function runs(body: () => void throws NotReady): i32 {
  const result = attempt body();
  match (result) {
    success => return 0;
    failure(_) => return 1;
  }
}

function borrows(in body: () => void throws NotReady): i32 {
  const result = attempt body();
  match (result) {
    success => return 0;
    failure(_) => return 1;
  }
}

function compute(body: (value: i32) => i32 throws NotReady): i32 {
  match (attempt body(4)) {
    success(value) => return value;
    failure(_) => return -1;
  }
}

function widen(body: () => void): () => void throws NotReady {
  return body;
}

function main(): i32 {
  let failures = runs(sink);
  const plain: () => void = () => console.log("plain");
  failures = failures + runs(plain);
  const list = Array<() => void>(() => console.log("element"));
  failures = failures + runs(list[0]);
  const holder = Holder({ run: () => console.log("field") });
  failures = failures + runs(holder.run);
  failures = failures + runs(make());
  failures = failures + borrows(plain);
  const base = 5;
  const captured: () => void = move () => console.log(`captured ${base}`);
  failures = failures + runs(captured);
  const widened: () => void throws NotReady = plain;
  failures = failures + runs(widened);
  failures = failures + runs(widen(captured));
  let assigned: () => void throws NotReady = () => console.log("first");
  assigned = captured;
  failures = failures + runs(assigned);
  const stored = Fallible({ run: plain });
  failures = failures + runs(stored.run);
  let registry = new Registry({ count: 0 });
  registry.register(list[0]);
  registry.register(sink);
  console.log(`registered ${registry.count}`);
  failures = failures + runs(ping);
  console.log(`twice ${compute(twice)} imported ${compute(triple)}`);
  const doubled: (value: i32) => i32 = (value) => value * 3;
  console.log(`thrice ${compute(doubled)}`);
  let effects = Array<() => void throws NotReady>(plain, helpers.ping);
  effects.push(captured);
  effects.push(helpers.ping);
  for (const effect of effects) {
    failures = failures + runs(effect);
  }
  console.log(`failures ${failures}`);
  return 0;
}
