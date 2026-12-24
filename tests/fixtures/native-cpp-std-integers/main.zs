// `std::int8_t` and the rest are the C integer names, wherever a header uses them.
import console from "std/console";
import { bytes } from "buffer.hpp";

function main(): i32 {
  const start: usize = 40;
  let buffer = bytes.Buffer(start);
  buffer.grow(u32(2));
  const size: usize = buffer.size();
  const shifted: i16 = buffer.shifted(i8(-2));
  const low: u8 = bytes.Buffer.low(u64(258));
  const twice: usize = bytes.twice(size);
  console.log(`${size} ${shifted} ${low} ${twice}`);
  return 0;
}
