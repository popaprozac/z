import console from "std/console";
import { scheduler } from "std/async";

// An async function that yields to the scheduler and carries owned values:
// an owned result, owned parameters, and a typed error. Also `let` object
// destructuring, whose bindings may be reassigned.

class Note {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

struct Coordinates {
  x: i32;
  y: i32;
}

struct Snapshot {
  title: String;
  tags: Array<String>;
  count: i32;
}

struct Pair {
  left: Note;
  right: Note;
}

struct Failure {
  code: i32;
}

async function owned(): Note {
  await scheduler.yield();
  return new Note({ label: "owned" });
}

async function titled(): String {
  await scheduler.yield();
  return "titled";
}

async function taking(note: Note): i32 {
  await scheduler.yield();
  console.log(`taking ${note.label}`);
  return 1;
}

async function passing(note: Note): Note {
  await scheduler.yield();
  return note;
}

async function measuring(text: String): usize {
  await scheduler.yield();
  return text.byteLength;
}

async function failing(fail: boolean): i32 throws Failure {
  await scheduler.yield();
  if (fail) throw Failure({ code: 4 });
  return 2;
}

async function failingOwned(fail: boolean): Note throws Failure {
  await scheduler.yield();
  if (fail) throw Failure({ code: 5 });
  return new Note({ label: "kept" });
}

async function moved(): i32 {
  let { x: position, y } = Coordinates({ x: 20, y: 22 });
  await scheduler.yield();
  position = position + y;
  y = 0;
  return position + y;
}

function reassigned(): void {
  let { x: position, y } = Coordinates({ x: 20, y: 22 });
  position = position + y;
  y = 0;
  console.log(`position ${position} ${y}`);
  let { title, count } = Snapshot({ title: "first", tags: Array<String>("a"), count: 1 });
  title = "second";
  count = count + 1;
  console.log(`${title} ${count}`);
  let { left } = Pair({ left: new Note({ label: "l1" }), right: new Note({ label: "r1" }) });
  console.log(left.label);
  left = new Note({ label: "l2" });
  console.log(left.label);
}

async function main(): i32 {
  reassigned();
  const position = await moved();
  console.log(`moved ${position}`);
  const made = await owned();
  console.log(made.label);
  const title = await titled();
  const size = await measuring(copy title);
  console.log(`${title} ${size}`);
  const took = await taking(new Note({ label: "given" }));
  const passed = await passing(new Note({ label: "passed" }));
  console.log(`${passed.label} ${took}`);
  const fine = attempt await failing(false);
  match (fine) {
    success(value) => console.log(`fine ${value}`);
    failure(error) => console.log(`failed ${error.code}`);
  }
  const bad = attempt await failing(true);
  match (bad) {
    success(value) => console.log(`fine ${value}`);
    failure(error) => console.log(`failed ${error.code}`);
  }
  const kept = attempt await failingOwned(false);
  match (kept) {
    success(note) => console.log(note.label);
    failure(error) => console.log(`failed ${error.code}`);
  }
  const lost = attempt await failingOwned(true);
  match (lost) {
    success(note) => console.log(note.label);
    failure(error) => console.log(`failed ${error.code}`);
  }
  return 0;
}
