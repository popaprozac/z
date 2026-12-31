// A loop that waits reads a C++ value in its list, for a move-only one can't be
// copied out of it.
import console from "std/console";
import { Generator } from "std/iteration";
import { delay } from "std/time";
import native from "move-only.hpp";

struct Kept {
  value: native.zcpp.UniqueValue;
  label: String;
}

function kept(number: i32): Kept {
  return Kept({ value: native.zcpp.UniqueValue(number), label: `kept with a longer label ${number}` });
}

function all(): Array<Kept> {
  let made = Array<Kept>();
  made.push(kept(1));
  made.push(kept(2));
  return made;
}

function each(items: Array<Kept>): Generator<i32> {
  for (const item of items) {
    yield item.value.value();
    yield item.value.value() * 10;
  }
}

function added(): i32 {
  let total: i32 = 0;
  for (const value of each(all())) {
    total = total + value;
  }
  return total;
}

async function main(): i32 {
  const items = all();
  for (const item of items) {
    await delay(1);
    const line = `${item.label} ${item.value.value()}`;
    console.log(line);
  }
  const sum = `sum ${added()}`;
  console.log(sum);
  return 0;
}
