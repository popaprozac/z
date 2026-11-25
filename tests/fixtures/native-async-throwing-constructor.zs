import console from "std/console";
import { delay } from "std/time";

// A constructor that throws, called with `try` from an async function whose
// frame holds owners before and after the call. Stage 0 checks this and
// stops at its own frame tier (`Z0700`), so the native output is recorded.

class Marker {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

enum Failure { negative }

class Session {
  private tag: Marker;
  private id: i32;

  constructor(name: String, id: i32) throws Failure {
    this.tag = new Marker({ label: `tag of ${name}` });
    if (id < 0) { throw Failure.negative; }
    this.id = id;
  }

  function identifier(): i32 {
    return this.id;
  }
}

async function open(in name: String, id: i32): i32 throws Failure {
  const before = new Marker({ label: `before ${name}` });
  await delay(1);
  const session = try new Session(copy name, id);
  await delay(1);
  const after = new Marker({ label: `after ${name}` });
  await delay(1);
  return session.identifier();
}

async function main(): i32 {
  const good = "good";
  const bad = "bad";
  const first = attempt await open(good, 4);
  match (first) {
    success(value) => console.log(`opened ${value}`);
    failure(_) => console.log("failed");
  }
  const second = attempt await open(bad, -4);
  match (second) {
    success(value) => console.log(`opened ${value}`);
    failure(_) => console.log("failed");
  }
  return 0;
}
