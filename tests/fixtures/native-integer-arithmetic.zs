// Checked math in every integer type. Without an argument it prints results next
// to each type's limits; with one, such as `i8-add`, it passes a limit and stops.
import console from "std/console";
import process from "std/process";

function addI8(a: i8, b: i8): i8 { return a + b; }
function subtractI8(a: i8, b: i8): i8 { return a - b; }
function multiplyI8(a: i8, b: i8): i8 { return a * b; }
function divideI8(a: i8, b: i8): i8 { return a / b; }
function remainderI8(a: i8, b: i8): i8 { return a % b; }
function negateI8(a: i8): i8 { return -a; }
function addI16(a: i16, b: i16): i16 { return a + b; }
function subtractI16(a: i16, b: i16): i16 { return a - b; }
function multiplyI16(a: i16, b: i16): i16 { return a * b; }
function divideI16(a: i16, b: i16): i16 { return a / b; }
function remainderI16(a: i16, b: i16): i16 { return a % b; }
function negateI16(a: i16): i16 { return -a; }
function addI32(a: i32, b: i32): i32 { return a + b; }
function subtractI32(a: i32, b: i32): i32 { return a - b; }
function multiplyI32(a: i32, b: i32): i32 { return a * b; }
function divideI32(a: i32, b: i32): i32 { return a / b; }
function remainderI32(a: i32, b: i32): i32 { return a % b; }
function negateI32(a: i32): i32 { return -a; }
function addI64(a: i64, b: i64): i64 { return a + b; }
function subtractI64(a: i64, b: i64): i64 { return a - b; }
function multiplyI64(a: i64, b: i64): i64 { return a * b; }
function divideI64(a: i64, b: i64): i64 { return a / b; }
function remainderI64(a: i64, b: i64): i64 { return a % b; }
function negateI64(a: i64): i64 { return -a; }
function addIsize(a: isize, b: isize): isize { return a + b; }
function subtractIsize(a: isize, b: isize): isize { return a - b; }
function multiplyIsize(a: isize, b: isize): isize { return a * b; }
function divideIsize(a: isize, b: isize): isize { return a / b; }
function remainderIsize(a: isize, b: isize): isize { return a % b; }
function negateIsize(a: isize): isize { return -a; }
function addU8(a: u8, b: u8): u8 { return a + b; }
function subtractU8(a: u8, b: u8): u8 { return a - b; }
function multiplyU8(a: u8, b: u8): u8 { return a * b; }
function divideU8(a: u8, b: u8): u8 { return a / b; }
function remainderU8(a: u8, b: u8): u8 { return a % b; }
function addU16(a: u16, b: u16): u16 { return a + b; }
function subtractU16(a: u16, b: u16): u16 { return a - b; }
function multiplyU16(a: u16, b: u16): u16 { return a * b; }
function divideU16(a: u16, b: u16): u16 { return a / b; }
function remainderU16(a: u16, b: u16): u16 { return a % b; }
function addU32(a: u32, b: u32): u32 { return a + b; }
function subtractU32(a: u32, b: u32): u32 { return a - b; }
function multiplyU32(a: u32, b: u32): u32 { return a * b; }
function divideU32(a: u32, b: u32): u32 { return a / b; }
function remainderU32(a: u32, b: u32): u32 { return a % b; }
function addU64(a: u64, b: u64): u64 { return a + b; }
function subtractU64(a: u64, b: u64): u64 { return a - b; }
function multiplyU64(a: u64, b: u64): u64 { return a * b; }
function divideU64(a: u64, b: u64): u64 { return a / b; }
function remainderU64(a: u64, b: u64): u64 { return a % b; }
function addUsize(a: usize, b: usize): usize { return a + b; }
function subtractUsize(a: usize, b: usize): usize { return a - b; }
function multiplyUsize(a: usize, b: usize): usize { return a * b; }
function divideUsize(a: usize, b: usize): usize { return a / b; }
function remainderUsize(a: usize, b: usize): usize { return a % b; }

function pass(in name: String): i32 {
  if (name == "i8-add") { console.log(`${addI8(127, 1)}`); return 0; }
  if (name == "i8-subtract") { console.log(`${subtractI8(-128, 1)}`); return 0; }
  if (name == "i8-multiply") { console.log(`${multiplyI8(127, 2)}`); return 0; }
  if (name == "i8-divide") { console.log(`${divideI8(-128, -1)}`); return 0; }
  if (name == "i8-remainder") { console.log(`${remainderI8(-128, -1)}`); return 0; }
  if (name == "i8-negate") { console.log(`${negateI8(-128)}`); return 0; }
  if (name == "i16-add") { console.log(`${addI16(32767, 1)}`); return 0; }
  if (name == "i16-subtract") { console.log(`${subtractI16(-32768, 1)}`); return 0; }
  if (name == "i16-multiply") { console.log(`${multiplyI16(32767, 2)}`); return 0; }
  if (name == "i16-divide") { console.log(`${divideI16(-32768, -1)}`); return 0; }
  if (name == "i16-remainder") { console.log(`${remainderI16(-32768, -1)}`); return 0; }
  if (name == "i16-negate") { console.log(`${negateI16(-32768)}`); return 0; }
  if (name == "i32-add") { console.log(`${addI32(2147483647, 1)}`); return 0; }
  if (name == "i32-subtract") { console.log(`${subtractI32(-2147483648, 1)}`); return 0; }
  if (name == "i32-multiply") { console.log(`${multiplyI32(2147483647, 2)}`); return 0; }
  if (name == "i32-divide") { console.log(`${divideI32(-2147483648, -1)}`); return 0; }
  if (name == "i32-remainder") { console.log(`${remainderI32(-2147483648, -1)}`); return 0; }
  if (name == "i32-negate") { console.log(`${negateI32(-2147483648)}`); return 0; }
  if (name == "i64-add") { console.log(`${addI64(9223372036854775807, 1)}`); return 0; }
  if (name == "i64-subtract") { console.log(`${subtractI64(-9223372036854775808, 1)}`); return 0; }
  if (name == "i64-multiply") { console.log(`${multiplyI64(9223372036854775807, 2)}`); return 0; }
  if (name == "i64-divide") { console.log(`${divideI64(-9223372036854775808, -1)}`); return 0; }
  if (name == "i64-remainder") { console.log(`${remainderI64(-9223372036854775808, -1)}`); return 0; }
  if (name == "i64-negate") { console.log(`${negateI64(-9223372036854775808)}`); return 0; }
  if (name == "isize-add") { console.log(`${addIsize(9223372036854775807, 1)}`); return 0; }
  if (name == "isize-subtract") { console.log(`${subtractIsize(-9223372036854775808, 1)}`); return 0; }
  if (name == "isize-multiply") { console.log(`${multiplyIsize(9223372036854775807, 2)}`); return 0; }
  if (name == "isize-divide") { console.log(`${divideIsize(-9223372036854775808, -1)}`); return 0; }
  if (name == "isize-remainder") { console.log(`${remainderIsize(-9223372036854775808, -1)}`); return 0; }
  if (name == "isize-negate") { console.log(`${negateIsize(-9223372036854775808)}`); return 0; }
  if (name == "u8-add") { console.log(`${addU8(255, 1)}`); return 0; }
  if (name == "u8-subtract") { console.log(`${subtractU8(0, 1)}`); return 0; }
  if (name == "u8-multiply") { console.log(`${multiplyU8(255, 2)}`); return 0; }
  if (name == "u8-divide") { console.log(`${divideU8(1, 0)}`); return 0; }
  if (name == "u8-remainder") { console.log(`${remainderU8(1, 0)}`); return 0; }
  if (name == "u16-add") { console.log(`${addU16(65535, 1)}`); return 0; }
  if (name == "u16-subtract") { console.log(`${subtractU16(0, 1)}`); return 0; }
  if (name == "u16-multiply") { console.log(`${multiplyU16(65535, 2)}`); return 0; }
  if (name == "u16-divide") { console.log(`${divideU16(1, 0)}`); return 0; }
  if (name == "u16-remainder") { console.log(`${remainderU16(1, 0)}`); return 0; }
  if (name == "u32-add") { console.log(`${addU32(4294967295, 1)}`); return 0; }
  if (name == "u32-subtract") { console.log(`${subtractU32(0, 1)}`); return 0; }
  if (name == "u32-multiply") { console.log(`${multiplyU32(4294967295, 2)}`); return 0; }
  if (name == "u32-divide") { console.log(`${divideU32(1, 0)}`); return 0; }
  if (name == "u32-remainder") { console.log(`${remainderU32(1, 0)}`); return 0; }
  if (name == "u64-add") { console.log(`${addU64(18446744073709551615, 1)}`); return 0; }
  if (name == "u64-subtract") { console.log(`${subtractU64(0, 1)}`); return 0; }
  if (name == "u64-multiply") { console.log(`${multiplyU64(18446744073709551615, 2)}`); return 0; }
  if (name == "u64-divide") { console.log(`${divideU64(1, 0)}`); return 0; }
  if (name == "u64-remainder") { console.log(`${remainderU64(1, 0)}`); return 0; }
  if (name == "usize-add") { console.log(`${addUsize(18446744073709551615, 1)}`); return 0; }
  if (name == "usize-subtract") { console.log(`${subtractUsize(0, 1)}`); return 0; }
  if (name == "usize-multiply") { console.log(`${multiplyUsize(18446744073709551615, 2)}`); return 0; }
  if (name == "usize-divide") { console.log(`${divideUsize(1, 0)}`); return 0; }
  if (name == "usize-remainder") { console.log(`${remainderUsize(1, 0)}`); return 0; }
  return 2;
}

type Small = i8;
type Offset = isize;

struct Range { start: isize; small: i16; }

function next(value: Small): Small { return value + 1; }
function moved(offset: Offset): Offset { return offset * 2; }
function twice<T>(value: T, change: (input: T) => T): T { return change(change(value)); }

function main(): i32 {
  const names = process.args();
  if (names.length > 0) return pass(in names[0]);

  console.log(`i8 ${addI8(126, 1)} ${subtractI8(-127, 1)} ${multiplyI8(63, 2)} ${divideI8(127, -3)} ${remainderI8(127, -3)} ${negateI8(127)}`);
  console.log(`i16 ${addI16(32766, 1)} ${subtractI16(-32767, 1)} ${multiplyI16(16383, 2)} ${divideI16(32767, -3)} ${remainderI16(32767, -3)} ${negateI16(32767)}`);
  console.log(`i32 ${addI32(2147483646, 1)} ${subtractI32(-2147483647, 1)} ${multiplyI32(1073741823, 2)} ${divideI32(2147483647, -3)} ${remainderI32(2147483647, -3)} ${negateI32(2147483647)}`);
  console.log(`i64 ${addI64(9223372036854775806, 1)} ${subtractI64(-9223372036854775807, 1)} ${multiplyI64(4611686018427387903, 2)} ${divideI64(9223372036854775807, -3)} ${remainderI64(9223372036854775807, -3)} ${negateI64(9223372036854775807)}`);
  console.log(`isize ${addIsize(9223372036854775806, 1)} ${subtractIsize(-9223372036854775807, 1)} ${multiplyIsize(4611686018427387903, 2)} ${divideIsize(9223372036854775807, -3)} ${remainderIsize(9223372036854775807, -3)} ${negateIsize(9223372036854775807)}`);
  console.log(`u8 ${addU8(254, 1)} ${subtractU8(1, 1)} ${multiplyU8(127, 2)} ${divideU8(255, 3)} ${remainderU8(255, 3)}`);
  console.log(`u16 ${addU16(65534, 1)} ${subtractU16(1, 1)} ${multiplyU16(32767, 2)} ${divideU16(65535, 3)} ${remainderU16(65535, 3)}`);
  console.log(`u32 ${addU32(4294967294, 1)} ${subtractU32(1, 1)} ${multiplyU32(2147483647, 2)} ${divideU32(4294967295, 3)} ${remainderU32(4294967295, 3)}`);
  console.log(`u64 ${addU64(18446744073709551614, 1)} ${subtractU64(1, 1)} ${multiplyU64(9223372036854775807, 2)} ${divideU64(18446744073709551615, 3)} ${remainderU64(18446744073709551615, 3)}`);
  console.log(`usize ${addUsize(18446744073709551614, 1)} ${subtractUsize(1, 1)} ${multiplyUsize(9223372036854775807, 2)} ${divideUsize(18446744073709551615, 3)} ${remainderUsize(18446744073709551615, 3)}`);
  const range = Range({ start: 5000000000, small: 300 });
  const offsets = Array<isize>(-6000000000, 7000000000);
  console.log(`fields ${range.start + 1} ${range.small * 100} ${-range.start}`);
  console.log(`items ${offsets[0] - offsets[1]} ${offsets[1] / 1000 + 1}`);
  console.log(`aliases ${next(126)} ${moved(3000000000)}`);
  console.log(`closures ${twice<isize>(5000000000, (input: isize): isize => input + 5)}`);
  let index: isize = 5000000000;
  while (index > 4999999998) { index = index - 1; }
  console.log(`loop ${index}`);
  return 0;
}
