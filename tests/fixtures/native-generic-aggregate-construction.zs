import console from "std/console";

class Cell<T> {
  value: T;
}

struct Box<T> {
  value: T;
}

struct Pair<A, B> {
  first: A;
  second: B;
}

class Registry {
  made: i32;

  // The aggregate appears only in the body, never in the signature.
  function count<U>(inout this, value: U): usize {
    this.made = this.made + 1;
    const held = new Cell<U>({ value: value });
    let list = Array<Box<Cell<U>>>();
    list.push(Box<Cell<U>>({ value: held }));
    return list.length;
  }

  function wrap<T>(inout this, value: T): Cell<T> {
    this.made = this.made + 1;
    return new Cell<T>({ value: value });
  }

  static function pair<L, R>(left: L, right: R): Cell<Pair<L, R>> {
    const both = Pair<L, R>({ first: left, second: right });
    return new Cell<Pair<L, R>>({ value: both });
  }
}

class Labeled<T> {
  value: T;
  label: String;

  function describe(): String {
    return `labeled ${this.label}`;
  }
}

// A non-generic method of a generic class builds another generic aggregate.
class Outer<T> {
  seed: T;

  function boxes(): usize {
    const held = new Cell<T>({ value: copy this.seed });
    let list = Array<Box<Cell<T>>>();
    list.push(Box<Cell<T>>({ value: held }));
    return list.length;
  }
}

// `new` that infers its type arguments: from a constructor's parameter, and
// from a synthesized initializer's literal or destination.
class Tagged<T> {
  value: T;

  constructor(value: T) {
    this.value = value;
  }
}

function measure<U>(value: U): usize {
  const held = new Cell<U>({ value: value });
  const boxed = Box<Cell<U>>({ value: held });
  let list = Array<Box<Cell<U>>>();
  list.push(boxed);
  return list.length;
}

function describe<U>(value: U, label: String): String {
  const held = new Labeled<U>({ value: value, label: label });
  return held.describe();
}

function makeCell<T>(value: T): Cell<T> {
  return new Cell<T>({ value: value });
}

// The type parameter is named differently from the aggregate's own.
function makeOther<U>(value: U): Cell<U> {
  const made = new Cell<U>({ value: value });
  return made;
}

function makeBox<U>(value: U): Box<U> {
  return Box<U>({ value: value });
}

function nest<T>(value: T): Cell<Cell<T>> {
  const inner = new Cell<T>({ value: value });
  return new Cell<Cell<T>>({ value: inner });
}

function nestBox<U>(value: U): Box<Box<U>> {
  const inner = Box<U>({ value: value });
  return Box<Box<U>>({ value: inner });
}

function main(): i32 {
  const number = makeCell(1);
  const text = makeCell("text");
  const other = makeOther("other");
  const wide = makeOther<i64>(5);
  const boxed = makeBox("boxed");
  console.log(`${number.value} ${text.value} ${other.value} ${wide.value} ${boxed.value}`);

  let registry = new Registry({ made: 0 });
  const wrapped = registry.wrap("wrapped");
  const counted = registry.wrap(9);
  console.log(`${wrapped.value} ${counted.value} ${registry.made}`);

  const both = Registry.pair("left", 7);
  console.log(`${both.value.first} ${both.value.second}`);

  const deep = nest("deep");
  const deepBox = nestBox(3);
  console.log(`${deep.value.value} ${deepBox.value.value}`);

  const textCount = measure("text");
  const numberCount = measure(2.5);
  const methodCount = registry.count("method");
  console.log(`${textCount} ${numberCount} ${methodCount} ${registry.made}`);
  const outer = new Outer<String>({ seed: "seed" });
  const outerCount = outer.boxes();
  const first = describe("text", "first");
  const second = describe(7, "second");
  console.log(`${outerCount} ${first} ${second}`);
  const tagged = new Tagged("tagged");
  let cells = Array<Cell<i32>>();
  cells.push(new Cell({ value: 4 }));
  const inferred = new Cell({ value: "inferred" });
  console.log(`${tagged.value} ${cells[0].value} ${inferred.value}`);
  return 0;
}
