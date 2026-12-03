import console from "std/console";
import { Item, Outer, size } from "./shape.zs";
import { Item as Thing } from "./shape.zs";
import shape from "./shape.zs";

// The payload of an enum another module declares, written as an object
// literal: this module never names the payload struct.
function main(): i32 {
  const full = Item.group({ name: "ab", size: 4 });
  const aliased = Thing.group({ name: "abc", size: 5 });
  const qualified = shape.Item.group({ name: "abcd", size: 6 });
  const hidden = Item.hidden({ depth: 9 });
  const outer = Outer({ item: Item.group({ name: "a", size: 7 }) });
  let items = Array<Item>();
  items.push(Item.group({ name: "", size: 8 }));
  items.push(Item.empty);
  let total = 0;
  for (const item of items) {
    total = total + size(in item);
  }
  console.log(`${size(in full)} ${size(in aliased)} ${size(in qualified)} ${size(in hidden)}`);
  console.log(`${size(in outer.item)} ${total}`);
  return 0;
}
