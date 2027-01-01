import console from "std/console";
import { Generator } from "std/iteration";
import { thread } from "std/thread";
import { delay } from "std/time";

// A conditional starts where its condition does, yet each has a type of its
// own. An arm that only says `Option.none` is built as what the whole gives.

function evens(count: i32): Generator<Option<i32>> {
  let at = 0;
  while (at < count) {
    yield at % 2 == 0 ? Option.some(at) : Option.none;
    at = at + 1;
  }
}

// A worker keeps the list it passes as a Slice, not the Slice.
async function last(values: Slice<String>, n: i32): i32 {
  await delay(1);
  console.log(values[1]);
  return n;
}

async function main(): i32 {
  for (const found of evens(3)) {
    match (found) {
      some(even) => console.log(`even ${even}`);
      none => console.log("odd");
    }
  }
  const rows = Array<String>("first", "second");
  const worker = thread.spawn(async move (): i32 => await last(rows, 3));
  console.log(`rows ${await worker}`);
  return 0;
}
