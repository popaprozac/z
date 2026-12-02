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

  function wrap<T>(inout this, value: T): Cell<T> {
    this.made = this.made + 1;
    return new Cell<T>({ value: value });
  }

  static function pair<L, R>(left: L, right: R): Cell<Pair<L, R>> {
    const both = Pair<L, R>({ first: left, second: right });
    return new Cell<Pair<L, R>>({ value: both });
  }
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
  return 0;
}
