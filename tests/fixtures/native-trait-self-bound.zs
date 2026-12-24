import console from "std/console";
import { Iterator } from "std/iteration";

// A trait value meets a bound on its own trait: the type parameter is then the
// trait, and the generic body calls through the value.

trait Shape { function area(): f64; function grow(inout this, by: f64): void; }
trait Source<T> { function get(): T; }
trait Loader { async function load(key: i32): String; }

struct Square implements Shape {
  side: f64;
  function area(): f64 { return this.side * this.side; }
  function grow(inout this, by: f64): void { this.side = this.side + by; }
}

struct Label implements Shape {
  text: String;
  function area(): f64 { return f64(this.text.byteLength); }
  function grow(inout this, by: f64): void { this.text = `${this.text}+`; }
  deinit { console.log(`drop ${this.text}`); }
}

class Circle implements Shape {
  r: f64;
  constructor(r: f64) { this.r = r; }
  function area(): f64 { return 3.0 * this.r * this.r; }
  function grow(inout this, by: f64): void { this.r = this.r + by; }
}

struct Word implements Source<String> { function get(): String { return "word"; } }

struct Countdown implements Iterator<i32> {
  current: i32;
  function next(inout this): Option<i32> {
    if (this.current == 0) return Option.none;
    this.current = this.current - 1;
    return Option.some(this.current + 1);
  }
}

async function pause(): i32 { return 0; }

class Disk implements Loader {
  base: i32;
  constructor(base: i32) { this.base = base; }
  async function load(key: i32): String {
    const zero = await pause();
    return `disk ${this.base + key + zero}`;
  }
}

function boxed(shape: Shape): f64 { return shape.area(); }
function owned<T: Shape>(x: T): f64 { return boxed(move x); }
function lent<T: Shape>(in x: T): f64 { return x.area(); }
function grown<T: Shape>(inout x: T): f64 { x.grow(1.0); return x.area(); }
function total<T: Shape>(in items: Array<T>): f64 {
  let sum = 0.0;
  for (const item of items) { sum = sum + item.area(); }
  return sum;
}
function outer<T: Shape>(x: T): f64 { return lent(x) + owned(move x); }
function read<U, S: Source<U>>(in source: S): U { return source.get(); }
async function fetch<L: Loader>(in loader: L, key: i32): String { return await loader.load(key); }
function sum<I: Iterator<i32>>(inout source: I): i32 {
  let all = 0;
  for (const value of inout source) { all = all + value; }
  return all;
}

function stepped(): void {
  let steps: Iterator<i32> = Countdown({ current: 2 });
  for (const value of inout steps) { console.log(`step ${value}`); }
}

class Shelf<T: Shape> {
  items: Array<T>;
  constructor() { this.items = Array<T>(); }
  function add(inout this, item: T): void { this.items.push(move item); }
  function area(): f64 { return total(this.items); }
}

async function main(): i32 {
  const label: Shape = Label({ text: "abc" });
  console.log(`lent ${lent(label)}`);
  console.log(`owned ${owned(move label)}`);
  let square: Shape = Square({ side: 2.0 });
  console.log(`grown ${grown(inout square)}`);
  const circle: Shape = new Circle(1.0);
  console.log(`outer ${outer(move circle)}`);
  const shapes = Array<Shape>(Square({ side: 1.0 }), Label({ text: "zz" }), new Circle(2.0));
  console.log(`total ${total(shapes)}`);
  console.log(`explicit ${owned<Shape>(Square({ side: 5.0 }))}`);
  const source: Source<String> = Word({});
  const word = read<String, Source<String>>(source);
  console.log(word);
  const shelf = new Shelf<Shape>();
  shelf.add(Label({ text: "shelf" }));
  shelf.add(new Circle(1.0));
  console.log(`shelf ${shelf.area()}`);
  const loader: Loader = new Disk(40);
  const loaded = await fetch(loader, 2);
  console.log(loaded);
  let steps: Iterator<i32> = Countdown({ current: 3 });
  console.log(`sum ${sum(inout steps)}`);
  stepped();
  return 0;
}
