import console from "std/console";
import objc from "std/objc";
import Foundation from "Foundation/Foundation.h";
import { Map, Set } from "std/collections";
import { Hashable, Hasher } from "std/hash";

// Structs that hold an Objective-C object, as the values of a Map, its keys,
// and the items of a Set. A map that holds its values weakly tells which
// objects are still there.

type Seen = Foundation.NSMapTable;

readonly struct Tag implements Hashable {
  name: String;
  text: Foundation.NSMutableString;

  function equals(in other: Tag): boolean { return this.name == other.name; }
  function hash(inout hasher: Hasher): void { hasher.add(this.name); }
}

struct Page {
  text: Foundation.NSMutableString;
  views: i32;
}

function text(in seen: Seen, in key: String): Foundation.NSMutableString {
  const made = Foundation.NSMutableString.stringWithString(`a text that is too long to be stored in a pointer, ${key}`);
  seen.setObject(made, Foundation.NSString.stringWithString(key));
  return made;
}

function tag(in seen: Seen, name: String): Tag {
  const made = text(seen, name);
  return Tag({ name, text: made });
}

function alive(in seen: Seen, in name: String, count: i32): i32 {
  let found: i32 = 0;
  objc.pool((): void => {
    let index: i32 = 0;
    while (index < count) {
      const key = Foundation.NSString.stringWithString(`${name}${index}`);
      if (seen.objectForKey(key) != null) found = found + 1;
      index = index + 1;
    }
  });
  return found;
}

// Memory that is given back full of numbers that are no objects.
function leaveNumbers(): void {
  let blocks = Array<Array<u64>>();
  let size: usize = 1;
  while (size < 64) {
    let block = Array<u64>();
    while (block.length < size * 2) { block.push(18764998447377); }
    blocks.push(block);
    size = size + 1;
  }
}

function page(in seen: Seen, key: String, views: i32): Page {
  return Page({ text: text(seen, key), views });
}

function values(in seen: Seen): void {
  leaveNumbers();
  let pages = Map<i32, Page>();
  objc.pool((): void => {
    let index: i32 = 0;
    while (index < 20) {
      pages.set(index, page(seen, `v${index}`, index));
      index = index + 1;
    }
  });
  console.log(`values ${alive(seen, "v", 20)}`);
  objc.pool((): void => { pages.set(3, page(seen, "w0", 1)); });
  console.log(`replaced ${alive(seen, "v", 20)}`);
  const last = pages.delete(19);
  const first = pages.delete(0);
  console.log(`deleted ${last} ${first} ${alive(seen, "v", 20)}`);
  objc.pool((): void => {
    match (pages.remove(5)) {
      some(taken) => console.log(`took ${taken.views} ${taken.text.length}`);
      none => {}
    }
  });
  console.log(`removed ${alive(seen, "v", 20)}`);
  pages.clear();
  console.log(`cleared ${alive(seen, "v", 20)} ${alive(seen, "w", 1)}`);
  objc.pool((): void => { pages.set(1, page(seen, "w1", 1)); });
}

function keys(in seen: Seen): void {
  leaveNumbers();
  let views = Map<Tag, i32>();
  let tags = Set<Tag>();
  objc.pool((): void => {
    let index: i32 = 0;
    while (index < 20) {
      views.set(tag(seen, `k${index}`), index);
      tags.add(tag(seen, `s${index}`));
      index = index + 1;
    }
  });
  console.log(`keys ${alive(seen, "k", 20)} ${alive(seen, "s", 20)}`);
  objc.pool((): void => {
    const same = tag(seen, "k19");
    const other = tag(seen, "s0");
    const gone = views.delete(same);
    const left = tags.delete(other);
    console.log(`deleted ${gone} ${left}`);
  });
  console.log(`left ${views.length} ${tags.length} ${alive(seen, "k", 20)} ${alive(seen, "s", 20)}`);
  objc.pool((): void => {
    const wanted = tag(seen, "x0");
    match (tags.remove(wanted)) {
      some(taken) => console.log(taken.name);
      none => console.log("no x0");
    }
  });
  tags.clear();
  console.log(`cleared ${alive(seen, "s", 20)}`);
}

function main(): i32 {
  const seen = Foundation.NSMapTable.strongToWeakObjectsMapTable();
  objc.pool((): void => { values(seen); });
  objc.pool((): void => { keys(seen); });
  console.log(`end ${alive(seen, "v", 20)} ${alive(seen, "w", 2)} ${alive(seen, "k", 20)} ${alive(seen, "x", 1)}`);
  return 0;
}
