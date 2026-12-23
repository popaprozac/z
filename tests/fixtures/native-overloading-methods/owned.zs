// Members that take, keep, and give up owned values.
import console from "std/console";

class Item {
  name: String;
  constructor(name: String) { this.name = name; }
  deinit { console.log(`drop ${this.name}`); }
}

struct Full { size: i32; }

class Holder {
  items: Array<Item>;
  label: String;
  overload constructor(label: String, first: Item) {
    this.label = label;
    this.items = Array<Item>(first);
  }
  overload constructor(items: Array<Item>) { this.label = "many"; this.items = items; }
  overload constructor(label: String, items: Array<Item>, limit: usize) throws Full {
    if (items.length > limit) throw Full({ size: i32(items.length) });
    this.label = label;
    this.items = items;
  }
  overload function add(inout this, item: Item): usize { this.items.push(item); return this.items.length; }
  overload function add(inout this, name: String): usize { this.items.push(new Item(name)); return this.items.length; }
  overload function title(): String { return copy this.label; }
  overload function title(suffix: String): String { return `${this.label}-${suffix}`; }
}

struct Bag {
  parts: Array<String>;
  overload function take(move this): Array<String> { return move this.parts; }
  overload function take(move this, extra: String): Array<String> {
    let parts = move this.parts;
    parts.push(extra);
    return parts;
  }
}

class Slot<T> {
  value: T;
  overload constructor(value: T) { this.value = value; }
  overload constructor(unused: T, value: T) { this.value = value; }
  overload function swap(inout this, next: T): void { this.value = next; }
  overload function swap(inout this, next: T, result: i32): i32 { this.value = next; return result; }
}

function limited(count: i32): String {
  let items = Array<Item>();
  let index = 0;
  while (index < count) { items.push(new Item(`l${index}`)); index = index + 1; }
  return match (attempt new Holder("limited", items, 1)) {
    success(holder) => holder.title();
    failure(error) => `full ${error.size}`;
  };
}

export function runOwned(): void {
  const holder = new Holder("one", new Item("a"));
  holder.add(new Item("b"));
  console.log(`${holder.add("c")} ${holder.title()} ${holder.title("x")}`);
  const many = new Holder(Array<Item>(new Item("d")));
  console.log(`${many.title()} ${limited(1)} ${limited(2)}`);
  const bag = Bag({ parts: Array<String>("u") });
  const other = Bag({ parts: Array<String>("v") });
  const taken = bag.take();
  const more = other.take("w");
  console.log(`${taken.length} ${more.length} ${more[1]}`);
  const slot = new Slot(new Item("in"));
  slot.swap(new Item("next"));
  const swapped = slot.swap(new Item("last"), 3);
  console.log(`${swapped} ${new Slot("s1", "s2").value}`);
}
