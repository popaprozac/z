// A Map can keep lists, texts, sets and other maps: they are moved in, lent by
// `get` and a loop, changed in place by `update`, and moved out by `remove`.
import console from "std/console";
import { Map, Set } from "std/collections";

trait Index {
  function lookup(in lists: Map<String, Array<i32>>): usize;
}

struct Longest implements Index {
  function lookup(in lists: Map<String, Array<i32>>): usize {
    let most: usize = 0;
    for (const { key, value } of lists) {
      if (value.length > most) most = value.length;
    }
    return most;
  }
}

class Book {
  names: Map<String, String>;
  tags: Map<String, Set<String>>;

  function tag(inout this, in name: String, in tag: String): usize {
    return this.tags.update(name, Set<String>(), (inout tags): usize => {
      const added = tags.add(copy tag);
      return tags.length;
    });
  }
}

function texts(): void {
  let names = Map<String, String>();
  names.set("a", "first");
  names.set("a", `second ${names.length}`);
  names.update("b", "x", (inout text): void => { text = `${text}y`; });
  names.update("b", "x", (inout text): void => { text = `${text}y`; });
  match (names.get("a")) { some(name) => console.log(`${name}, ${name.byteLength}`); none => console.log("none"); }
  for (const { key, value } of names) { console.log(`${key}=${value}`); }
  match (names.remove("a")) { some(name) => console.log(name); none => console.log("none"); }
  names.clear();
  console.log(`${names.length}`);
}

function lists(): void {
  let groups = Map<String, Array<i32>>();
  groups.set("one", Array<i32>(1));
  const keys = Array<String>("one", "two", "one");
  for (const key of keys) {
    groups.update(key, Array<i32>(), (inout list): void => { list.push(i32(list.length) * 10); });
  }
  match (groups.get("one")) {
    some(list) => { for (const n of list) { console.log(`${n}`); } }
    none => console.log("none");
  }
  let taken = match (groups.remove("one")) { some(list) => list; none => Array<i32>(); };
  taken.push(9);
  groups.set("three", move taken);
  console.log(`${Longest({}).lookup(groups)} ${groups.has("two")} ${groups.delete("two")} ${groups.length}`);
  const frozen: readonly Map<String, Array<i32>> = groups.freeze();
  console.log(`${frozen.length}`);
}

function maps(): void {
  let counts = Map<String, Map<String, i32>>();
  const keys = Array<String>("x", "y", "x");
  for (const key of keys) {
    counts.update("all", Map<String, i32>(), (inout inner): void => {
      inner.update(key, 0, (inout n): void => { n = n + 1; });
    });
  }
  match (counts.get("all")) {
    some(inner) => { for (const { key, value } of inner) { console.log(`${key} ${value}`); } }
    none => console.log("none");
  }
}

function main(): i32 {
  texts();
  lists();
  maps();
  let book = new Book({ names: Map<String, String>(), tags: Map<String, Set<String>>() });
  book.names.set("k", "v");
  console.log(`${book.tag("k", "red")} ${book.tag("k", "blue")} ${book.tag("k", "red")} ${book.names.length}`);
  return 0;
}
