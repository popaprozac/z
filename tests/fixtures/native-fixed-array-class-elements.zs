// A fixed array literal owns its elements: a class reference read from a
// local, a parameter, a field, or an array is retained; a new one is stored
// as it is.
import console from "std/console";

class Item {
  value: i32;

  deinit {
    console.log(`drop ${this.value}`);
  }
}

struct Pair { items: Item[2]; }

class Shelf {
  slots: Item[2];
  spare: Item;

  function both(): Item[2] {
    return [this.spare, this.slots[0]];
  }
}

function total(in items: Item[2]): i32 {
  return items[0].value + items[1].value;
}

function fresh(): i32 {
  const built: Item[2] = [new Item({ value: 5 }), new Item({ value: 6 })];
  return total(built);
}

function firstTwo(in items: Array<Item>): Item[2] {
  return [items[0], items[1]];
}

function pick(flag: boolean, in a: Item, in b: Item): Item[2] {
  return [flag ? a : b, flag ? b : a];
}

function main(): i32 {
  const root = new Item({ value: 1 });
  const child = new Item({ value: 2 });
  const pair = Pair({ items: [root, child] });
  const local: Item[2] = [child, root];
  console.log(`${total(pair.items)} ${total(local)} ${root.value + child.value}`);
  console.log(`${fresh()}`);

  let swap: Item[2] = [root, root];
  swap[1] = child;
  const grid: Item[2][2] = [[root, child], [child, root]];
  const picked = pick(false, root, child);
  console.log(`${total(swap)} ${total(grid[0]) + total(grid[1])} ${picked[0].value}${picked[1].value}`);

  let items = Array<Item>();
  items.push(new Item({ value: 7 }));
  items.push(new Item({ value: 8 }));
  const two = firstTwo(items);
  const shelf = new Shelf({ slots: [root, items[1]], spare: items[0] });
  const both = shelf.both();
  console.log(`${total(two)} ${total(shelf.slots)} ${both[0].value}${both[1].value}`);
  return 0;
}
