// A struct holding a C++ value is lent to a call in written order. Its C++
// type has no default constructor, and `ManagedValue` also forbids a move, so
// the value is constructed where the call uses it.
import console from "std/console";
import moved from "move-only.hpp";
import copied from "foreign-values.hpp";

struct Owner {
  value: moved.zcpp.UniqueValue;
  label: String;
}

struct Managed {
  value: copied.zcpp.ManagedValue;
}

function step(n: i32): i32 {
  console.log(`${n}`);
  return n;
}

function owner(in item: Owner): i32 { return item.value.value(); }
function managed(in item: Managed): i32 { return item.value.value(); }
function sum(a: i32, b: i32, c: i32): i32 { return a + b + c; }

function run(): void {
  sum(step(1), owner(Owner({ value: moved.zcpp.UniqueValue(step(2)), label: `${step(3)}` })), step(4));
  sum(step(5), managed(Managed({ value: copied.zcpp.ManagedValue(step(6)) })), step(7));
}

function main(): i32 {
  run();
  console.log(`live=${moved.zcpp.unique_live()} ${copied.zcpp.managed_live()}`);
  return 0;
}
