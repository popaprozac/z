// C's `long` types behind names and pointers, which are as wide as one of Z's
// integers and still another type to C. `long` differs by platform, so the
// program takes its types from C.
import console from "std/console";
import native from "./native-integer-types.h";

function open(count: i32): native.ZintAnyReader | null {
  let reader;
  match (attempt native.zint_open(native.zint_count(count), null, out reader)) {
    success => return reader;
    failure(status) => console.log(`not open: ${status}`);
  }
  return null;
}

function read(in reader: native.ZintAnyReader): void {
  let chunk: u8[4] = [0, 0, 0, 0];
  let count = native.zint_count(9);
  match (attempt native.zint_read(reader, inout chunk, out count)) {
    success => console.log(`read ${count}: ${chunk[0]}`);
    failure(status) => console.log(`status ${status}, count ${count}`);
  }
}

function main(): i32 {
  const reader = open(5);
  if (reader != null) {
    // Filled through a name for the struct's pointer.
    let area: native.ZintArea;
    const filled = native.zint_area(reader, out area);
    native.zint_widen(inout area);
    console.log(`area ${filled} ${area.width} ${area.height}`);
    read(reader);
    read(reader);
    read(reader);
  }
  if (open(0) == null) console.log("nothing to read");

  let half = native.zint_count(0);
  const even = native.zint_half(native.zint_count(12), out half);
  console.log(`half ${even} ${half}`);
  const odd = native.zint_half(native.zint_count(7), out half);
  console.log(`half ${odd} ${half}`);

  let wide = native.zint_wide(3);
  native.zint_twice(inout wide);
  native.zint_twice(inout wide);
  const twelve = native.zint_count(12);
  console.log(`twice ${wide} ${native.zint_same(wide, twelve)}`);
  const four: i32 = 4;
  match (attempt native.zint_check(four)) {
    success => console.log("checked");
    failure(status) => console.log(`status ${status}`);
  }

  let mark: u32 = 0;
  let next: u32 = 0;
  const marked = native.zint_mark(7, out mark, out next);
  console.log(`mark ${marked} ${mark} ${next}`);
  // Numbers that a library holds.
  const first: u32 = native.zint_first_mark;
  console.log(`most ${native.zint_most} ratio ${native.zint_ratio * 2.0} first ${first == mark}`);
  return 0;
}
