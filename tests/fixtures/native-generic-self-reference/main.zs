// A generic class or struct whose instance names itself in a field: an
// Option of its own instance, an Array and a Map of it, and an Option of an
// Array of it, declared here and in another module.
import console from "std/console";
import { Map } from "std/collections";
import { Chain, single } from "./lib.zs";

class Cell<T> {
  next: Option<Cell<T>>;
  item: T;

  deinit {
    console.log("drop cell");
  }
}

struct Tree<T> {
  children: Array<Tree<T>>;
  named: Map<String, Tree<T>>;
  value: T;
}

struct Outline<T> {
  parts: Option<Array<Outline<T>>>;
  title: T;
}

function leaf(in text: String): Tree<String> {
  return Tree<String>({ children: Array<Tree<String>>(), named: Map<String, Tree<String>>(), value: copy text });
}

function count(in tree: Tree<String>): i32 {
  let total = 1;
  for (const child of tree.children) {
    total = total + count(child);
  }
  return total;
}

function length(in cell: Cell<String>): i32 {
  match (in cell.next) {
    some(rest) => return 1 + length(rest);
    none => return 1;
  }
}

function main(): i32 {
  let top = new Cell<String>({ next: Option<Cell<String>>.none, item: "a" });
  top = new Cell<String>({ next: Option.some(top), item: "b" });
  const numbers = new Cell<i32>({ next: Option.some(new Cell<i32>({ next: Option<Cell<i32>>.none, item: 4 })), item: 3 });
  let sum = numbers.item;
  match (in numbers.next) {
    some(rest) => sum = sum + rest.item;
    none => {}
  }
  console.log(`${length(top)} ${top.item} ${sum}`);

  let children = Array<Tree<String>>();
  children.push(leaf("a"));
  children.push(leaf("b"));
  const root = Tree<String>({ children: move children, named: Map<String, Tree<String>>(), value: "root" });
  let parts = Array<Outline<i32>>();
  parts.push(Outline<i32>({ parts: Option<Array<Outline<i32>>>.none, title: 2 }));
  const outline = Outline<i32>({ parts: Option.some(move parts), title: 1 });
  let titles = outline.title;
  match (in outline.parts) {
    some(list) => titles = titles + list[0].title;
    none => {}
  }
  console.log(`${count(root)} ${root.children[1].value} ${titles}`);

  const tail = single<i32>(2);
  const head = new Chain<i32>({ next: Option.some(tail), item: 1 });
  const words = new Chain<String>({ next: Option<Chain<String>>.none, item: "w" });
  console.log(`${head.depth()} ${head.item} ${words.depth()} ${words.item}`);
  return 0;
}
