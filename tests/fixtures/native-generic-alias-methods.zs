// A method called on a value whose type is an alias of a generic instance:
// the alias supplies the type arguments, as it does for a field.
import console from "std/console";

async function pause(): i32 { return 1; }

class Box<T> {
  private value: T;
  constructor(value: T) { this.value = value; }
  function get(): T { return copy this.value; }
  function set(inout this, value: T): void { this.value = value; }
  function pick<U>(other: U): U { return other; }
  async function later(add: i32): i32 { const step = await pause(); return add + step; }
}

struct Pair<T> {
  left: T;
  right: T;
  function second(): T { return copy this.right; }
  async function sum(move this, add: i32): i32 { const step = await pause(); return add + step; }
}

type Names = Box<String>;
type Ints = Pair<i32>;

function read(in names: Names): String { return names.get(); }
function ints(right: i32): Ints { return Pair({ left: 1, right }); }

async function main(): i32 {
  const names: Names = new Box<String>("a");
  names.set("b");
  const later = await names.later(4);
  console.log(`${read(names)} ${names.pick(4)} ${later}`);
  let all = Array<Ints>();
  all.push(ints(2));
  all.push(ints(3));
  let total: i32 = 0;
  for (const each of all) { total = total + each.second(); }
  const made = ints(5);
  const sum = await made.sum(6);
  console.log(`${total} ${sum}`);
  return 0;
}
