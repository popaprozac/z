// `Array<Trait>(...)` built from implementors: each element becomes the
// trait value the array holds, as `push` makes it. Struct and class
// implementors, a call result and a stored local, nested arrays, and a
// `thread.main` trait as Zapp writes its views.
import console from "std/console";
import { thread } from "std/thread";

trait Shape {
  function area(): i32;
  function name(): String;
}

struct Square implements Shape {
  side: i32;
  function area(): i32 { return this.side * this.side; }
  function name(): String { return "square"; }
}

class Label implements Shape {
  text: String;
  function area(): i32 { return i32(this.text.byteLength); }
  function name(): String { return `label ${this.text}`; }
}

function square(side: i32): Square {
  return Square({ side });
}

trait Piece on thread.main {
  function size(): i32;
}

struct Text on thread.main implements Piece {
  value: String;
  function size(): i32 { return 1; }
}

struct Column on thread.main implements Piece {
  children: Array<Piece>;
  function size(): i32 {
    let total: i32 = 0;
    for (const child of this.children) {
      total = total + child.size();
    }
    return total;
  }
}

function shapes(): void {
  const stored = Square({ side: 4 });
  const label = new Label({ text: "abc" });
  const all = Array<Shape>(Square({ side: 2 }), label, square(3), stored, new Label({ text: "z" }));
  let total: i32 = 0;
  let names = "";
  for (const shape of all) {
    total = total + shape.area();
    names = `${names}${shape.name()};`;
  }
  console.log(`${all.length} ${total} ${names}`);
}

function main(): i32 {
  shapes();
  const tree = Column({ children: Array<Piece>(
    Text({ value: "a" }),
    Column({ children: Array<Piece>(Text({ value: "b" }), Text({ value: "c" })) }),
    Column({ children: Array<Piece>() })
  ) });
  console.log(`pieces ${tree.size()}`);
  return 0;
}
