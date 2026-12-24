// C++ runs the overload Z chose, whatever width the header gives an integer.
import console from "std/console";
import { widths as w } from "widths.hpp";
import header from "widths.hpp";

function main(): i32 {
  const wide: i64 = 5;
  const large: u64 = 5;
  const size: usize = 5;
  console.log(`${w.longs(wide)} ${w.longs(large)}`);
  console.log(`${w.narrow(i8(1))} ${w.narrow(1.5)}`);
  console.log(`${w.shorts(i16(1))} ${w.shorts(u16(1))}`);
  console.log(`${w.size(size)} ${w.size(5)}`);
  console.log(`${w.hidden(wide)} ${w.plain(wide)}`);
  const first = w.Counter(wide);
  const second = w.Counter(large);
  console.log(`${first.value()} ${second.value()}`);
  console.log(`${first.add(i8(1))} ${first.add(1.5)}`);
  console.log(`${w.Counter.from(u32(1))} ${w.Counter.from(wide)}`);
  console.log(`${header.global_width(wide)} ${header.global_width(large)}`);
  return 0;
}
