import console from "std/console";
import { Generator } from "std/iteration";

// A counter that starts at 0 and goes up by one at most once a pass can't get
// ahead of what counts the passes. The C for these has no overflow check.
function countItems(in items: Array<u8>, wanted: u8): usize {
  let found: usize = 0;
  for (const item of items) {
    if (item == wanted) { found = found + 1; }
  }
  return found;
}

function countBytes(in text: String, wanted: u8): usize {
  let found: usize = 0;
  let at: usize = 0;
  while (at < text.byteLength) {
    if (text.byteAt(at) == wanted) { found = found + 1; }
    at = at + 1;
  }
  return found;
}

// The index may also skip ahead: it still goes up in every pass.
function countWords(in text: String, longest: usize): u64 {
  let words: u64 = 0;
  let at: usize = 0;
  while (at < text.byteLength && at < longest) {
    if (text.byteAt(at) == 32) {
      at = at + 2;
    } else {
      words = words + 1;
    }
    at = at + 1;
  }
  return words;
}

function countLater(in items: Array<u8>, counts: boolean): usize {
  let found: usize = 0;
  if (counts) {
    for (const item of items) {
      if (item > 1) {
        found = found + 1;
        if (found == 3) { break; }
      }
    }
  }
  return found;
}

// Each of these keeps its check.
function startsHigher(in items: Array<u8>): usize {
  let next: usize = 1;
  for (const item of items) {
    if (item > 0) { next = next + 1; }
  }
  return next;
}

function countsTwice(in items: Array<u8>): usize {
  let found: usize = 0;
  for (const item of items) {
    if (item > 0) { found = found + 1; }
    if (item > 1) { found = found + 1; }
  }
  return found;
}

function countsNested(in rows: Array<Array<u8>>): usize {
  let found: usize = 0;
  for (const row of rows) {
    for (const item of row) {
      if (item > 0) { found = found + 1; }
    }
  }
  return found;
}

function raise(inout number: usize): void { number = number + 10; }

function countsLent(in items: Array<u8>): usize {
  let found: usize = 0;
  for (const item of items) {
    if (item > 1) { raise(inout found); }
    found = found + 1;
  }
  return found;
}

function countsInClosure(in items: Array<u8>): usize {
  let found: usize = 0;
  const more = (): void => { found = found + 10; };
  for (const item of items) {
    if (item > 1) { more(); }
    found = found + 1;
  }
  return found;
}

// The index starts over, so the passes have no limit.
function startsOver(times: usize): usize {
  let passes: usize = 0;
  let at: usize = 0;
  let left: usize = times;
  while (at < 4) {
    passes = passes + 1;
    at = at + 1;
    if (at == 3 && left > 0) {
      at = 0;
      left = left - 1;
    }
  }
  return passes;
}

function goesOnEarly(in items: Array<u8>): usize {
  let seen: usize = 0;
  let at: usize = 0;
  while (at < items.length) {
    seen = seen + 1;
    if (seen < 4) { continue; }
    at = at + 1;
  }
  return seen;
}

function risesSometimes(in items: Array<u8>): usize {
  let seen: usize = 0;
  let at: usize = 0;
  while (at < items.length) {
    seen = seen + 1;
    if (seen > 3) { at = at + 1; }
  }
  return seen;
}

function eitherLimit(first: usize, second: usize): usize {
  let seen: usize = 0;
  let at: usize = 0;
  while (at < first || seen < second) {
    seen = seen + 1;
    at = at + 1;
  }
  return seen;
}

function upToLast(last: usize): usize {
  let seen: usize = 0;
  let at: usize = 0;
  while (at <= last) {
    seen = seen + 1;
    at = at + 1;
  }
  return seen;
}

// Fewer than all items of a list fit in these.
function countsNarrow(in items: Array<u8>): u32 {
  let found: u32 = 0;
  for (const item of items) {
    if (item > 0) { found = found + 1; }
  }
  return found;
}

function steps(): Generator<u8> {
  let step: u8 = 0;
  while (step < 5) {
    yield step;
    step = step + 1;
  }
}

function countsSteps(): usize {
  let found: usize = 0;
  const source = steps();
  for (const step of source) {
    if (step > 0) { found = found + 1; }
  }
  return found;
}

function main(): i32 {
  const items = Array<u8>(0, 1, 2, 3, 2);
  const text = "one two  three";
  console.log(`${countItems(in items, 2)} ${countBytes(in text, 101)} ${countWords(in text, 100)}`);
  console.log(`${countLater(in items, true)} ${countLater(in items, false)}`);
  console.log(`${startsHigher(in items)} ${countsTwice(in items)}`);
  const rows = Array<Array<u8>>(Array<u8>(0, 1), Array<u8>(2, 3));
  console.log(`${countsNested(in rows)} ${countsLent(in items)} ${countsInClosure(in items)}`);
  console.log(`${startsOver(2)} ${goesOnEarly(in items)} ${risesSometimes(in items)}`);
  console.log(`${eitherLimit(2, 4)} ${upToLast(3)} ${countsNarrow(in items)} ${countsSteps()}`);
  return 0;
}
