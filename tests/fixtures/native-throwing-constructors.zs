import console from "std/console";

// A class constructor that throws gives the object or the error. When it
// fails, nothing was built: its locals go, then the parameters it owns, then
// the fields it had stored, last declared first, then the object's storage.
// The class's `deinit` does not run.

class Marker {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

enum Failure { negative, tooLarge, empty, odd }

function reason(error: Failure): String {
  return match (error) {
    negative => "negative";
    tooLarge => "too large";
    empty => "empty";
    odd => "odd";
  };
}

function show(in name: String, in outcome: Result<i32, Failure>): void {
  match (in outcome) {
    success(value) => console.log(`${name} ${value}`);
    failure(error) => console.log(`${name} failed: ${reason(error)}`);
  }
}

function checked(value: i32): i32 throws Failure {
  if (value < 0) { throw Failure.negative; }
  return value;
}

function even(value: i32): i32 throws Failure {
  if (value % 2 != 0) { throw Failure.odd; }
  return value;
}

function nonEmpty(in text: String): String throws Failure {
  if (text.byteLength == 0) { throw Failure.empty; }
  return `<${text}>`;
}

function mark(in label: String): Marker throws Failure {
  if (label.byteLength == 0) { throw Failure.empty; }
  return new Marker({ label: copy label });
}

// A failing `try` and a `throw`, with a local, an owned parameter, and
// fields stored before and after the failure.
class Session {
  private first: Marker;
  private name: String;
  private id: i32;
  private second: Marker;

  constructor(name: String, id: i32, spare: Marker) throws Failure {
    this.first = new Marker({ label: `first of ${name}` });
    this.name = name;
    const local = new Marker({ label: "local" });
    this.id = try checked(id);
    if (id > 100) {
      throw Failure.tooLarge;
    }
    this.second = move spare;
  }

  deinit {
    console.log(`session ${this.name} closed`);
  }

  function identifier(): i32 {
    return this.id;
  }
}

function open(in name: String, id: i32): i32 throws Failure {
  const session = try new Session(copy name, id, new Marker({ label: `spare of ${name}` }));
  return session.identifier();
}

// A failure in a match arm and in a loop; a field stored twice; fields whose
// values come from a `try`, an owned String and a class.
class Record {
  private tag: Marker;
  private stamp: Marker;
  private title: String;
  private total: i32;
  private notes: String;

  constructor(title: String, strict: boolean, first: i32, count: i32) throws Failure {
    this.tag = new Marker({ label: "draft" });
    this.tag = new Marker({ label: `tag of ${title}` });
    this.notes = "notes:";
    this.title = try nonEmpty(title);
    const stampLabel = strict ? "strict stamp" : "stamp";
    this.stamp = try mark(stampLabel);
    this.total = 0;
    if (strict) {
      const guard = new Marker({ label: "strict guard" });
      if (count == 0) { throw Failure.empty; }
    }
    let value = first;
    while (value < first + count) {
      const step = new Marker({ label: `step ${value}` });
      this.total = this.total + try even(value * first);
      this.notes = `${this.notes} ${value}`;
      value = value + 1;
    }
  }

  deinit {
    console.log(`record ${this.title} closed with ${this.notes}`);
  }

  function sum(): i32 {
    return this.total;
  }
}

function total(in title: String, strict: boolean, first: i32, count: i32): i32 throws Failure {
  const record = try new Record(copy title, strict, first, count);
  return record.sum();
}

// A constructor that fails inside another constructor: the outer one
// releases the object it had already built.
class Pair {
  private left: Record;
  private right: Record;

  constructor(first: i32, count: i32) throws Failure {
    this.left = try new Record("left", false, first, count);
    this.right = try new Record("right", true, first, 0);
  }

  function sum(): i32 {
    return this.left.sum() + this.right.sum();
  }
}

function pair(first: i32, count: i32): i32 throws Failure {
  const both = try new Pair(first, count);
  return both.sum();
}

// A generic class.
class Box<T> {
  private value: T;
  private label: String;

  constructor(value: T, label: String, ok: boolean) throws Failure {
    this.label = label;
    if (!ok) { throw Failure.odd; }
    this.value = value;
  }

  function get(): T {
    return this.value;
  }
}

// Outside a constructor, a class field stored through `try` releases the
// object it replaces, and keeps it when the call fails.
class Holder {
  held: Marker;
  name: String;

  function replace(inout this, in label: String): void throws Failure {
    this.held = try mark(label);
    this.name = try nonEmpty(label);
  }
}

function main(): i32 {
  const good = attempt open("good", 7);
  show("good", good);
  const bad = attempt open("bad", -3);
  show("bad", bad);
  const big = attempt open("big", 500);
  show("big", big);

  const summed = attempt total("summed", true, 2, 2);
  show("summed", summed);
  const untitled = attempt total("", false, 2, 2);
  show("untitled", untitled);
  const strict = attempt total("strict", true, 2, 0);
  show("strict", strict);
  const odd = attempt total("odd", false, 1, 3);
  show("odd", odd);
  const paired = attempt pair(2, 2);
  show("pair", paired);

  const made = attempt new Box<i32>(7, "seven", true);
  match (made) {
    success(box) => console.log(`box ${box.get()}`);
    failure(error) => console.log(`box failed: ${reason(error)}`);
  }
  const refused = attempt new Box<i64>(9, "nine", false);
  match (refused) {
    success(box) => console.log(`box ${box.get()}`);
    failure(error) => console.log(`box failed: ${reason(error)}`);
  }

  let holder = new Holder({ held: new Marker({ label: "first" }), name: "first" });
  const swapped = attempt holder.replace("second");
  const kept = attempt holder.replace("");
  match (kept) {
    success => console.log("replaced");
    failure(error) => console.log(`kept: ${reason(error)}`);
  }
  console.log(`holder has ${holder.held.label} ${holder.name}`);
  return 0;
}
