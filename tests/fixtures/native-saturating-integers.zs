import console from "std/console";

// `saturatingAdd`, `saturatingSubtract`, and `saturatingMultiply` on every
// integer type: the exact result when it fits, the bound it passed when it
// does not. A signed product saturates toward the sign of the true result.
// The wrapping methods, on the widths the first native tier left out.

function i8Bounds(): void {
  const low: i8 = -128;
  const lowest = low;
  const high: i8 = 127;
  const two: i8 = 2;
  const three: i8 = 3;
  const over = high.saturatingAdd(two);
  const under = lowest.saturatingSubtract(three);
  const product = high.saturatingMultiply(three);
  const exact = two.saturatingAdd(three).saturatingMultiply(three).saturatingSubtract(two);
  const negative: i8 = -3;
  const down = high.saturatingMultiply(negative);
  const up = lowest.saturatingMultiply(negative);
  const back = lowest.saturatingAdd(negative);
  const forward = high.saturatingSubtract(negative);
  console.log(`i8 ${over} ${under} ${product} ${exact} ${down} ${up} ${back} ${forward}`);
}

function i16Bounds(): void {
  const low: i16 = -32768;
  const lowest = low;
  const high: i16 = 32767;
  const two: i16 = 2;
  const three: i16 = 3;
  const over = high.saturatingAdd(two);
  const under = lowest.saturatingSubtract(three);
  const product = high.saturatingMultiply(three);
  const exact = two.saturatingAdd(three).saturatingMultiply(three).saturatingSubtract(two);
  const negative: i16 = -3;
  const down = high.saturatingMultiply(negative);
  const up = lowest.saturatingMultiply(negative);
  const back = lowest.saturatingAdd(negative);
  const forward = high.saturatingSubtract(negative);
  console.log(`i16 ${over} ${under} ${product} ${exact} ${down} ${up} ${back} ${forward}`);
}

function i32Bounds(): void {
  const low: i32 = -2147483648;
  const lowest = low;
  const high: i32 = 2147483647;
  const two: i32 = 2;
  const three: i32 = 3;
  const over = high.saturatingAdd(two);
  const under = lowest.saturatingSubtract(three);
  const product = high.saturatingMultiply(three);
  const exact = two.saturatingAdd(three).saturatingMultiply(three).saturatingSubtract(two);
  const negative: i32 = -3;
  const down = high.saturatingMultiply(negative);
  const up = lowest.saturatingMultiply(negative);
  const back = lowest.saturatingAdd(negative);
  const forward = high.saturatingSubtract(negative);
  console.log(`i32 ${over} ${under} ${product} ${exact} ${down} ${up} ${back} ${forward}`);
}

function i64Bounds(): void {
  const low: i64 = -9223372036854775807;
  const lowest = low.saturatingSubtract(1);
  const high: i64 = 9223372036854775807;
  const two: i64 = 2;
  const three: i64 = 3;
  const over = high.saturatingAdd(two);
  const under = lowest.saturatingSubtract(three);
  const product = high.saturatingMultiply(three);
  const exact = two.saturatingAdd(three).saturatingMultiply(three).saturatingSubtract(two);
  const negative: i64 = -3;
  const down = high.saturatingMultiply(negative);
  const up = lowest.saturatingMultiply(negative);
  const back = lowest.saturatingAdd(negative);
  const forward = high.saturatingSubtract(negative);
  console.log(`i64 ${over} ${under} ${product} ${exact} ${down} ${up} ${back} ${forward}`);
}

function isizeBounds(): void {
  const low: isize = -9223372036854775807;
  const lowest = low.saturatingSubtract(1);
  const high: isize = 9223372036854775807;
  const two: isize = 2;
  const three: isize = 3;
  const over = high.saturatingAdd(two);
  const under = lowest.saturatingSubtract(three);
  const product = high.saturatingMultiply(three);
  const exact = two.saturatingAdd(three).saturatingMultiply(three).saturatingSubtract(two);
  const negative: isize = -3;
  const down = high.saturatingMultiply(negative);
  const up = lowest.saturatingMultiply(negative);
  const back = lowest.saturatingAdd(negative);
  const forward = high.saturatingSubtract(negative);
  console.log(`isize ${over} ${under} ${product} ${exact} ${down} ${up} ${back} ${forward}`);
}

function u8Bounds(): void {
  const lowest: u8 = 0;
  const high: u8 = 255;
  const two: u8 = 2;
  const three: u8 = 3;
  const over = high.saturatingAdd(two);
  const under = lowest.saturatingSubtract(three);
  const product = high.saturatingMultiply(three);
  const exact = two.saturatingAdd(three).saturatingMultiply(three).saturatingSubtract(two);
  console.log(`u8 ${over} ${under} ${product} ${exact}`);
}

function u16Bounds(): void {
  const lowest: u16 = 0;
  const high: u16 = 65535;
  const two: u16 = 2;
  const three: u16 = 3;
  const over = high.saturatingAdd(two);
  const under = lowest.saturatingSubtract(three);
  const product = high.saturatingMultiply(three);
  const exact = two.saturatingAdd(three).saturatingMultiply(three).saturatingSubtract(two);
  console.log(`u16 ${over} ${under} ${product} ${exact}`);
}

function u32Bounds(): void {
  const lowest: u32 = 0;
  const high: u32 = 4294967295;
  const two: u32 = 2;
  const three: u32 = 3;
  const over = high.saturatingAdd(two);
  const under = lowest.saturatingSubtract(three);
  const product = high.saturatingMultiply(three);
  const exact = two.saturatingAdd(three).saturatingMultiply(three).saturatingSubtract(two);
  console.log(`u32 ${over} ${under} ${product} ${exact}`);
}

function u64Bounds(): void {
  const lowest: u64 = 0;
  const high: u64 = 18446744073709551615;
  const two: u64 = 2;
  const three: u64 = 3;
  const over = high.saturatingAdd(two);
  const under = lowest.saturatingSubtract(three);
  const product = high.saturatingMultiply(three);
  const exact = two.saturatingAdd(three).saturatingMultiply(three).saturatingSubtract(two);
  console.log(`u64 ${over} ${under} ${product} ${exact}`);
}

function usizeBounds(): void {
  const lowest: usize = 0;
  const high: usize = 18446744073709551615;
  const two: usize = 2;
  const three: usize = 3;
  const over = high.saturatingAdd(two);
  const under = lowest.saturatingSubtract(three);
  const product = high.saturatingMultiply(three);
  const exact = two.saturatingAdd(three).saturatingMultiply(three).saturatingSubtract(two);
  console.log(`usize ${over} ${under} ${product} ${exact}`);
}

// Wrapping methods on the widths that have no always-present helper.
function wrappingBounds(): void {
  const low: i8 = -128;
  const short: i16 = 32767;
  const wide: i64 = 9223372036854775807;
  const word: isize = -9223372036854775807;
  const pair: u16 = 65535;
  const one8: i8 = 1;
  const one16: i16 = 1;
  const one64: i64 = 1;
  const two: isize = 2;
  const pairTwo: u16 = 2;
  console.log(`wrapping ${low.wrappingSubtract(one8)} ${short.wrappingAdd(one16)} ${wide.wrappingAdd(one64)} ${word.wrappingSubtract(two)} ${pair.wrappingMultiply(pairTwo)}`);
}

function main(): i32 {
  wrappingBounds();
  i8Bounds();
  i16Bounds();
  i32Bounds();
  i64Bounds();
  isizeBounds();
  u8Bounds();
  u16Bounds();
  u32Bounds();
  u64Bounds();
  usizeBounds();
  return 0;
}
