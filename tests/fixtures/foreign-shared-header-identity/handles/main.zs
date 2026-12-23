import console from "std/console";
import a from "./a.h";
import b from "./b.h";

// A shared handle made through one import is the other's type too: alone, in a
// field, in an Array or Option, and in a function type.
struct Holder {
  item: b.ZObject;
}

function total(in items: Array<b.ZObject>): i32 {
  let sum = 0;
  for (const item of items) {
    sum = sum + b.b_value(in item);
  }
  return sum;
}

function apply(use: (in item: b.ZObject) => i32, in item: a.ZObject): i32 {
  return use(in item);
}

function run(): void {
  const one = a.a_make(1);
  const holder = Holder({ item: one });
  let items = Array<a.ZObject>();
  items.push(one);
  items.push(b.b_make(5));
  const maybe: Option<b.ZObject> = Option<a.ZObject>.some(one);
  const held = match (maybe) {
    some(item) => a.a_value(in item);
    none => 0;
  };
  const applied = apply((in item: a.ZObject): i32 => a.a_value(in item) + 10, one);
  console.log(`${b.b_value(in one)} ${a.a_value(in holder.item)} ${total(in items)} ${held} ${applied}`);
}

function main(): i32 {
  run();
  console.log(`live ${a.a_live()}`);
  return 0;
}
