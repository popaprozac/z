import { Map } from "std/collections";
import console from "std/console";
import { Generator } from "std/iteration";
import { Mutex } from "std/sync";
import { thread } from "std/thread";
import shapes from "./shapes.zs";
import { Cell, Count as Size, Edge as Side, edge, Measure, open, Secret, secret } from "./shapes.zs";

// An alias is the type it names, wherever a type is written and wherever its
// name is used as a value.

class Item {
  readonly id: i32;

  deinit {
    console.log(`released ${this.id}`);
  }
}

type Watch = Weak<Item>;
type Watches = Array<Watch>;
type Text = view String;
type Found = Option<view Row>;
type Names = Array<String>;
type Table = Map<String, Names>;
type Total = Mutex<i32>;
type Real = f64;
type Change = (value: i32) => i32;
type Changes = Array<Change>;
type Numbers = Generator<i32>;
type Work = Task<i32>;
type Named = HasName;
type Pair = i32[2];
type Inner = Option<i32>;
type Outer = Option<Inner>;

struct Row {
  id: i32;
}

struct Keeper {
  watch: Watch;

  function open(): Item throws WeakExpired {
    return try this.watch.upgrade();
  }
}

class Button {
  private press: Change;

  // A callback moves whether its type is an alias or written out.
  constructor(press: (value: i32) => i32) {
    this.press = move press;
  }

  function replace(inout this, press: Change): void {
    this.press = move press;
  }

  function run(value: i32): i32 {
    return this.press(value);
  }
}

struct Shelf {
  title: String;
  rows: Map<String, Row>;
  names: Names = Names("one", "two");

  function heading(): Text {
    return view this.title;
  }

  function row(in key: String): Found {
    return this.rows.get(key);
  }
}

trait HasName {
  function name(): String;
}

struct Dog implements Named {
  age: i32;

  function name(): String {
    return `dog ${this.age}`;
  }
}

struct Box<T> {
  value: T;
}

function named<T: Named>(in value: T): String {
  return value.name();
}

function same<T>(value: T): T {
  return move value;
}

function upTo(limit: i32): Numbers {
  let next: i32 = 0;
  while (next < limit) {
    yield next;
    next = next + 1;
  }
}

function twice(value: i32): i32 {
  return value * 2;
}

function sum(in pair: Pair): i32 {
  return pair[0] + pair[1];
}

function measured(in side: Side, measure: Measure): Size {
  return match (in side) { some(cell) => measure(copy cell); none => 0; };
}

function width(in side: shapes.Edge): shapes.Count {
  return match (in side) { some(cell) => cell.size; none => 0; };
}

function kept(value: Secret): Secret {
  return value;
}

function nested(): Outer {
  return Outer.some(Inner.some(4));
}

async function answer(): i32 {
  return 42;
}

function weakly(): void {
  const item = new Item({ id: 1 });
  const keeper = Keeper({ watch: weak item });
  match (attempt keeper.open()) {
    success(found) => console.log(`open ${found.id}`);
    failure(_) => console.log("gone");
  }
  let watches = Watches();
  watches.push(weak item);
  const one: Watch = weak item;
  watches.push(one);
  console.log(`watches ${watches.length}`);
}

function collections(): void {
  let rows = Map<String, Row>();
  rows.set("a", Row({ id: 7 }));
  const shelf = Shelf({ title: "shelf", rows });
  const heading = shelf.heading();
  console.log(heading);
  match (shelf.row("a")) { some(row) => console.log(`${row.id}`); none => console.log("none"); }
  console.log(`${shelf.names.length}`);
  let table = Table();
  let names = Names();
  names.push("x");
  table.set("k", names);
  match (table.get("k")) { some(found) => console.log(`${table.length} ${found.length}`); none => {} }
  const box = Box<Names>({ value: Names("p", "q") });
  console.log(`${box.value.length} ${same<Size>(7)}`);
  const count = (in list: Names): usize => list.length;
  console.log(`${count(box.value)}`);
}

function values(): void {
  let changes = Changes();
  changes.push(twice);
  changes.push(move (value: i32): i32 => value + 1);
  let total: Size = 0;
  for (const change of changes) {
    total = total + change(5);
  }
  for (const number of upTo(4)) {
    total = total + number;
  }
  const button = new Button(twice);
  const before = button.run(4);
  button.replace(move (value: i32): i32 => value - 1);
  console.log(`${before} ${button.run(4)}`);
  const pair: Pair = [3, 4];
  const real = Real.fromBits(0x3FF0_0000_0000_0000);
  console.log(`${total} ${sum(pair)} ${real}`);
  match (nested()) {
    some(inner) => match (inner) { some(value) => console.log(`${value}`); none => {} }
    none => {}
  }
  const dog = Dog({ age: 3 });
  const text = named(dog);
  console.log(text);
}

function modules(): void {
  const side = edge(5);
  const longer = measured(side, (cell: Cell): i32 => cell.size + 1);
  const hidden = kept(secret());
  console.log(`${width(side)} ${longer} ${open(hidden)}`);
}

async function main(): i32 {
  weakly();
  collections();
  values();
  modules();
  const total: Total = Total(1);
  const worker = thread.spawn(move (): i32 => {
    total.withLock((inout value): void => { value = value + 1; });
    return 1;
  });
  const done = await worker;
  total.withLock((inout value): void => { console.log(`${value} ${done}`); });
  const work: Work = task answer();
  console.log(`${await work}`);
  return 0;
}
