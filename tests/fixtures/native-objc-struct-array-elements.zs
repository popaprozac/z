// An Array whose element holds an Objective-C reference in a field. Under
// ARC such a struct is not bytes: each line prints how many tracked objects
// are alive, and the header aborts at exit if any is left.
import native from "native-objc-struct-array-elements.h";
import console from "std/console";

struct Placed { view: native.ZTracked; width: f64; }
struct Named { view: native.ZTracked; label: String; }
struct Outer { inner: Placed; id: i32; }

function make(tag: i32): Placed {
  const view = native.ZTracked.alloc().init();
  view.tag = tag;
  return Placed({ view, width: f64(tag) });
}

function grow(): void {
  let items = Array<Placed>();
  let index: i32 = 0;
  while (index < 40) {
    items.push(make(index));
    index = index + 1;
  }
  console.log("grow", items.length, native.z_tracked_count(), items[39].view.tag);
  const last = items.pop();
  match (last) {
    some(placed) => console.log("pop", placed.view.tag, native.z_tracked_count());
    none => console.log("none");
  }
  items[0] = make(100);
  console.log("assign", items[0].view.tag, native.z_tracked_count());
  let total: f64 = 0;
  for (const item of items) { total = total + item.width; }
  console.log("sum", total);
  items.clear();
  console.log("clear", items.length, native.z_tracked_count());
  items.push(make(7));
  console.log("again", items[0].view.tag, native.z_tracked_count());
}

function literal(): void {
  let items = Array<Placed>(make(1), make(2), make(3));
  items.push(make(4));
  console.log("literal", items.length, items[3].view.tag, native.z_tracked_count());
}

function named(): void {
  let items = Array<Named>();
  let index: i32 = 0;
  while (index < 20) {
    items.push(Named({ view: native.ZTracked.alloc().init(), label: `item ${index}` }));
    index = index + 1;
  }
  console.log("named", items.length, items[19].label, native.z_tracked_count());
  const last = items.pop();
  match (last) {
    some(entry) => console.log("named pop", entry.label, native.z_tracked_count());
    none => console.log("none");
  }
}

function nested(): void {
  let items = Array<Outer>.withCapacity(2);
  let index: i32 = 0;
  while (index < 10) {
    items.push(Outer({ inner: make(index), id: index }));
    index = index + 1;
  }
  console.log("nested", items.length, items[9].inner.view.tag, native.z_tracked_count());
}

function main(): i32 {
  native.z_tracked_watch();
  grow();
  console.log("after grow", native.z_tracked_count());
  literal();
  console.log("after literal", native.z_tracked_count());
  named();
  console.log("after named", native.z_tracked_count());
  nested();
  console.log("after nested", native.z_tracked_count());
  return 0;
}
