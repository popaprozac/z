// A C pointer and its length are one `Slice<u8>` in Z, declared by a `project`
// line. C gets the pointer and a length checked against its own type.
import console from "std/console";
import native from "./native-byte-buffers.h";

class Counter {
  count: i32;
  function next(inout this): i32 {
    this.count = this.count + 1;
    return this.count;
  }
}

function numbered(inout counter: Counter, through: i32): Array<u8> {
  console.log(`made ${counter.next()}`);
  let bytes = Array<u8>();
  let value = 0;
  while (value < through) { value = value + 1; bytes.push(u8(value)); }
  return bytes;
}

function total(bytes: Slice<u8>): i32 { return native.zbuf_sum(bytes); }

function store(in bytes: Array<u8>): i32 throws i32 {
  const kept = native.zbuf_open(bytes);
  if (kept == null) return -1;
  let back: u8[8] = [0, 0, 0, 0, 0, 0, 0, 0];
  let wrote: u32 = 0;
  try native.zbuf_read(kept, inout back, out wrote);
  console.log(`read ${wrote}: ${native.zbuf_sum(back)}`);
  try native.zbuf_put(kept, bytes.slice(1, 3));
  try native.zbuf_read(kept, inout back, out wrote);
  console.log(`read ${wrote}: ${back[0]} ${back[1]}`);
  let long = Array<u8>();
  long.appendRepeated(1, 65);
  try native.zbuf_put(kept, long);
  return 0;
}

// A length that goes to C through a pointer and comes back as another number.
function take(in bytes: Array<u8>): void {
  const kept = native.zbuf_open(bytes);
  if (kept == null) return;
  let back = Array<u8>();
  let size;
  const asked = native.zbuf_take(kept, inout back, out size);
  console.log(`asked ${asked}: ${size}`);
  back.appendRepeated(0, size + 2);
  const taken = native.zbuf_take(kept, inout back, out size);
  console.log(`taken ${taken}: ${size} of ${back.length}, ${native.zbuf_sum(back.slice(0, size))}`);
  let few: u8[2] = [0, 0];
  const short = native.zbuf_take(kept, inout few, out size);
  console.log(`short ${short}: ${size} ${few[0]}`);
  let room;
  const marked = native.zbuf_mark(inout few, out room);
  console.log(`marked ${marked}: ${room} ${few[1]}`);
}

function main(): i32 {
  let counter = new Counter({ count: 0 });
  const bytes = numbered(inout counter, 4);
  const fixed: u8[3] = [20, 21, 1];
  console.log(`sum ${native.zbuf_sum(bytes)} ${native.zbuf_sum(fixed)} ${total(bytes)} ${total(bytes.slice(1, 3))}`);
  console.log(`counts ${native.zbuf_sum32(bytes)} ${native.zbuf_first(bytes.slice(2, 4))} ${native.zbuf_tiny(bytes)}`);

  const empty = Array<u8>();
  console.log(`empty ${native.zbuf_sum(empty)} ${native.zbuf_first(empty)} ${native.zbuf_first(bytes.slice(4, 4))}`);

  // The argument runs once, though C is given two parts of it.
  const rest = native.zbuf_sum(bytes.slice(usize(counter.next()), 4));
  console.log(`once ${rest}, then ${counter.next()}`);

  let filled: u8[4] = [1, 1, 1, 1];
  native.zbuf_fill(inout filled, 9);
  let grown = Array<u8>();
  grown.appendRepeated(1, 3);
  native.zbuf_fill(inout grown, 5);
  native.zbuf_mix(fixed, inout grown);
  console.log(`written ${filled[0]} ${filled[3]} ${grown[0]} ${grown[1]} ${grown[2]}`);

  match (attempt store(bytes)) {
    success(value) => console.log(`stored ${value}`);
    failure(status) => console.log(`failed ${status}`);
  }
  take(bytes);
  let large = Array<u8>();
  large.appendRepeated(1, 65);
  const refused = native.zbuf_open(large);
  if (refused == null) console.log("too large");
  return 0;
}
