import console from "std/console";
import { Map } from "std/collections";

// `Option.some(value)` written without type arguments takes its type from
// the storage it is written into: an enum payload, an Array element, a Map
// value. No typed local is needed first.

struct Note {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

enum Item {
  count Option<i32>,
  boxed Option<Note>,
  text Option<String>,
  deep Option<Option<i32>>,
  nothing,
}

function show(item: Item): void {
  match (item) {
    count(inner) => match (inner) {
      some(value) => console.log(`count ${value}`);
      none => console.log("no count");
    }
    boxed(inner) => match (inner) {
      some(note) => console.log(`note ${note.label}`);
      none => console.log("no note");
    }
    text(inner) => match (inner) {
      some(words) => console.log(`text ${words}`);
      none => console.log("no text");
    }
    deep(outer) => match (outer) {
      some(inner) => match (inner) {
        some(value) => console.log(`deep ${value}`);
        none => console.log("deep inner none");
      }
      none => console.log("deep none");
    }
    nothing => console.log("nothing");
  }
}

function made(value: i32): Item {
  return Item.count(Option.some(value));
}

function shown(value: Option<i32>): void {
  match (value) {
    some(found) => console.log(`some ${found}`);
    none => console.log("none");
  }
}

function main(): i32 {
  show(Item.count(Option.some(40)));
  show(Item.boxed(Option.some(Note({ label: "a" }))));
  show(Item.text(Option.some("words")));
  show(Item.deep(Option.some(Option.some(7))));
  show(made(9));
  const stored = Item.count(Option.some(10));
  show(stored);

  let items = Array<Item>();
  items.push(Item.count(Option.some(11)));
  items.push(Item.boxed(Option.some(Note({ label: "b" }))));
  items.push(Item.nothing);
  for (const item of items) {
    match (item) {
      count(inner) => match (inner) {
        some(value) => console.log(`pushed count ${value}`);
        none => console.log("pushed no count");
      }
      boxed(inner) => match (inner) {
        some(note) => console.log(`pushed note ${note.label}`);
        none => console.log("pushed no note");
      }
      _ => console.log("pushed other");
    }
  }

  let values = Array<Option<i32>>();
  values.push(Option.some(12));
  values.push(Option.some(13));
  for (const value of values) {
    shown(copy value);
  }
  const built = Array<Option<i32>>(Option.some(14), Option.some(15));
  for (const value of built) {
    shown(copy value);
  }

  let table = Map<String, Option<i32>>();
  table.set("a", Option.some(16));
  const found = table.get("a");
  match (in found) {
    some(inner) => shown(copy inner);
    none => console.log("missing");
  }
  console.log("done");
  return 0;
}
