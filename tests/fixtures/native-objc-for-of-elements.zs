// The binding of a `for...of` over Objective-C objects, returned, passed,
// stored, and captured. It was a pointer to a const object, which clang
// refused to convert to an ordinary object pointer. The counts are the
// tracked objects alive; the header aborts at exit if any is left.
import native from "native-objc-for-of-elements.h";
import console from "std/console";

class Shelf {
  last: native.ZForOfItem | null;
}

function item(tag: i32): native.ZForOfItem {
  const value = native.ZForOfItem.alloc().init();
  value.tag = tag;
  return value;
}

function find(in items: Array<native.ZForOfItem>, tag: i32): native.ZForOfItem | null {
  for (const element of items) {
    if (element.tag == tag) return element;
  }
  return null;
}

function tagOf(in value: native.ZForOfItem): i32 {
  return value.tag;
}

function taken(value: native.ZForOfItem): i32 {
  return value.tag * 10;
}

function returns(in items: Array<native.ZForOfItem>): void {
  const found = find(in items, 2);
  const missing = find(in items, 9);
  const tag = found != null ? found.tag : -1;
  console.log("returns", tag, missing == null, native.z_for_of_count());
}

function passes(in items: Array<native.ZForOfItem>): void {
  let total = 0;
  for (const element of items) {
    total = total + tagOf(in element) + taken(element);
  }
  console.log("passes", total, native.z_for_of_count());
}

function stores(in items: Array<native.ZForOfItem>): void {
  let kept = Array<native.ZForOfItem>();
  let last: native.ZForOfItem | null = null;
  let shelf = new Shelf({ last: null });
  for (const element of items) {
    kept.push(element);
    last = element;
    shelf.last = element;
  }
  const lastTag = last != null ? last.tag : -1;
  const shelved = shelf.last;
  const shelfTag = shelved != null ? shelved.tag : -1;
  console.log("stores", kept.length, lastTag, shelfTag, native.z_for_of_count());
}

function captures(in items: Array<native.ZForOfItem>): void {
  let readers = Array<() => i32>();
  let total = 0;
  for (const element of items) {
    const read = (): i32 => element.tag;
    total = total + read();
    readers.push(move (): i32 => element.tag + 100);
  }
  for (const reader of readers) {
    total = total + reader();
  }
  console.log("captures", total, native.z_for_of_count());
}

function main(): i32 {
  native.z_for_of_watch();
  {
    const items = Array<native.ZForOfItem>(item(1), item(2), item(3));
    returns(in items);
    passes(in items);
    stores(in items);
    captures(in items);
  }
  console.log("after", native.z_for_of_count());
  return 0;
}
