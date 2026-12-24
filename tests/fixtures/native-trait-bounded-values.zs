import console from "std/console";

// In a generic body, a value of a type parameter becomes a value of any trait
// that bounds it, wherever an implementor does.

trait Shape { function area(): f64; }
trait Named { function name(): String; }
trait Source<T> { function get(): T; }

struct Square implements Shape, Named {
  side: f64;
  function area(): f64 { return this.side * this.side; }
  function name(): String { return "square"; }
}

struct Label implements Shape {
  text: String;
  function area(): f64 { return f64(this.text.byteLength); }
  deinit { console.log(`drop ${this.text}`); }
}

class Circle implements Shape {
  r: f64;
  constructor(r: f64) { this.r = r; }
  function area(): f64 { return 3.0 * this.r * this.r; }
}

struct Word implements Source<String> { function get(): String { return "word"; } }

struct Holder { shape: Shape; }

function boxed(shape: Shape): f64 { return shape.area(); }
function measure(in shape: Shape): f64 { return shape.area(); }
function nameOf(in named: Named): String { return named.name(); }

function argument<T: Shape>(x: T): f64 { return measure(x) + boxed(move x); }
function initializer<T: Shape>(x: T): f64 { const shape: Shape = move x; return shape.area(); }
function assignment<T: Shape>(x: T): f64 {
  let shape: Shape = Square({ side: 1.0 });
  shape = move x;
  return shape.area();
}
function returned<T: Shape>(first: boolean, x: T, y: T): Shape {
  if (first) return move x;
  return move y;
}
function elements<T: Shape, U: Shape>(x: T, y: U): Array<Shape> { return Array<Shape>(move x, move y); }
function payload<T: Shape>(x: T): Option<Shape> { return Option.some(move x); }
function held<T: Shape>(x: T): Holder { return Holder({ shape: move x }); }
function collect<T: Shape & Named>(in items: Array<T>): Array<Shape> {
  let found = Array<Shape>();
  for (const item of items) {
    const name = nameOf(item);
    console.log(name);
    found.push(copy item);
  }
  return found;
}
function source<U, S: Source<U>>(value: S): Source<U> { return move value; }
async function pause(): void {}
async function later<T: Shape>(x: T): f64 { await pause(); return boxed(move x); }

class Shelf<T: Shape> {
  items: Array<Shape>;
  constructor() { this.items = Array<Shape>(); }
  function add(inout this, item: T): void { this.items.push(move item); }
  function total(): f64 {
    let sum = 0.0;
    for (const item of this.items) { sum = sum + item.area(); }
    return sum;
  }
}

// A named value moved or copied into a trait value, with no generic involved.
function moved(x: Label): f64 { return boxed(move x); }
function pushed(x: Label): f64 {
  let all = Array<Shape>();
  all.push(move x);
  return all[0].area();
}
function copied(in holder: Array<Square>): f64 { return boxed(copy holder[0]); }

async function main(): i32 {
  console.log(`argument ${argument(Label({ text: "a" }))} ${argument(new Circle(1.0))}`);
  console.log(`initializer ${initializer(Label({ text: "bb" }))}`);
  console.log(`assignment ${assignment(Label({ text: "ccc" }))}`);
  const chosen = returned(false, Label({ text: "first" }), Label({ text: "second" }));
  console.log(`returned ${chosen.area()}`);
  const both = elements(new Circle(2.0), Square({ side: 3.0 }));
  console.log(`elements ${both[0].area()} ${both[1].area()}`);
  match (payload(Square({ side: 4.0 }))) {
    some(shape) => console.log(`payload ${shape.area()}`);
    none => console.log("payload none");
  }
  const holder = held(Square({ side: 5.0 }));
  console.log(`field ${holder.shape.area()}`);
  const squares = Array<Square>(Square({ side: 1.0 }), Square({ side: 2.0 }));
  const shapes = collect(squares);
  console.log(`collect ${shapes[1].area()}`);
  const words = source<String, Word>(Word({}));
  const word = words.get();
  console.log(word);
  console.log(`later ${await later(Square({ side: 6.0 }))}`);
  const shelf = new Shelf<Square>();
  shelf.add(Square({ side: 1.0 }));
  shelf.add(Square({ side: 2.0 }));
  console.log(`shelf ${shelf.total()}`);
  console.log(`moved ${moved(Label({ text: "dd" }))} ${pushed(Label({ text: "eee" }))} ${copied(squares)}`);
  return 0;
}
