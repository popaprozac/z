import console from "std/console";

type Id = usize;
type Slot = Id;

// A transparent alias of an integer type indexes as that type.
function main(): i32 {
  let items = Array<i32>(7, 8, 9);
  const id: Id = 1;
  const slot: Slot = 2;
  items[slot] = 10;
  console.log(`${items[id]} ${items[slot]}`);
  return 0;
}
