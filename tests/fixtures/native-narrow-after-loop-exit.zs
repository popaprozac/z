// After an `if` whose null branch always leaves the block, the binding is
// non-null for the rest of the block: `return`, or in a loop `break` and
// `continue`, alone, ending a nested block, or in both branches of an `if`.
import Foundation from "Foundation/Foundation.h";
import console from "std/console";

function next(index: i32): Foundation.NSString | null {
  if (index >= 3) return null;
  const item: Foundation.NSString = "item";
  return item;
}

// Odd indices have no item.
function sparse(index: i32): Foundation.NSString | null {
  if (index % 2 == 1) return null;
  const item: Foundation.NSString = "ab";
  return item;
}

function firstLength(): usize {
  const item = next(0);
  if (item == null) return 0;
  return item.length;
}

function totalLength(): usize {
  let total: usize = 0;
  let index = 0;
  while (true) {
    const item = next(index);
    if (item == null) break;
    total = total + item.length;
    index = index + 1;
  }
  return total;
}

function skippedLength(): usize {
  let total: usize = 0;
  let index = 0;
  while (index < 4) {
    const item = sparse(index);
    index = index + 1;
    if (item == null) continue;
    total = total + item.length;
  }
  return total;
}

function countedLength(): usize {
  let total: usize = 0;
  let misses: usize = 0;
  let index = 0;
  while (true) {
    const item = next(index);
    if (item == null) {
      misses = misses + 1;
      break;
    }
    total = total + item.length;
    index = index + 1;
  }
  return total + misses;
}

function branchedLength(): usize {
  let total: usize = 0;
  let index = 0;
  while (index < 6) {
    const item = sparse(index);
    index = index + 1;
    if (item == null) {
      if (index > 4) break;
      else continue;
    }
    total = total + item.length;
  }
  return total;
}

function elseLength(): usize {
  let total: usize = 0;
  let index = 0;
  while (true) {
    const item = next(index);
    index = index + 1;
    if (item != null) total = total + 1;
    else break;
    total = total + item.length;
  }
  return total;
}

function main(): i32 {
  const first = firstLength();
  const total = totalLength();
  const skipped = skippedLength();
  const counted = countedLength();
  const branched = branchedLength();
  const otherwise = elseLength();
  console.log(`${first} ${total} ${skipped} ${counted} ${branched} ${otherwise}`);
  if (first != 4 || total != 12 || skipped != 4 || counted != 13 || branched != 6 || otherwise != 15) return 1;
  return 0;
}
