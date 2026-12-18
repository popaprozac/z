import console from "std/console";
import { Set } from "std/collections";
import { delay } from "std/time";

// An async function holds a class across a suspension, also through the
// Result a throwing constructor helper gives. The frame holds a counted
// reference, so a field a frame could not hold itself (a Set) is no bar.

class Tags {
  seen: Set<i32>;

  function count(): usize { return this.seen.length; }
}

function open(fail: boolean): Tags throws i32 {
  if (fail) throw 7;
  let seen = Set<i32>();
  seen.add(1);
  seen.add(2);
  return new Tags({ seen });
}

async function main(): i32 {
  const opened = attempt open(false);
  const tags = match (opened) {
    success(tags) => tags;
    failure(status) => return status;
  };
  const failed = attempt open(true);
  await delay(1);
  const status = match (failed) {
    success(_) => 0;
    failure(code) => code;
  };
  console.log(`tags=${tags.count()} status=${status}`);
  return 0;
}
