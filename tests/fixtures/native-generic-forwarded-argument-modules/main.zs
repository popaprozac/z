import console from "std/console";
import { count, hold } from "./lib.zs";

// This module's own struct, given to another module's generic functions:
// one builds a third module's generic aggregate around it (Holder<Item>),
// the other takes it inside another type (Array<Array<Item>>).
struct Item {
  name: String;
}

function main(): i32 {
  const items = Array<Item>(Item({ name: "a" }), Item({ name: "b" }));
  const holder = hold(items, (in previous: Item, in next: Item): boolean => previous.name == next.name);
  const left = copy holder.values[0];
  const right = copy holder.values[1];
  const same = holder.same(in left, in right);
  console.log(`${holder.values.length} ${holder.values[1].name} ${same}`);
  const first = match (in holder.first) {
    some(item) => copy item.name;
    none => "none";
  };
  console.log(first);
  const nested = Array<Array<Item>>(Array<Item>(Item({ name: "c" })), Array<Item>());
  console.log(`${count(nested)}`);
  return 0;
}
