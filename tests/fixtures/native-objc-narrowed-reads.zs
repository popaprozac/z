// `instanceof` narrows a local whose storage is a typed superclass: every
// read of it is the proved class.
import Foundation from "Foundation/Foundation.h";
import console from "std/console";

function message(in value: Foundation.NSObject): i32 {
  if (value instanceof Foundation.NSString) {
    return i32(value.length);
  }
  return -1;
}

function guarded(value: Foundation.NSObject): i32 {
  if (!(value instanceof Foundation.NSString)) return -1;
  const text: Foundation.NSString = value;
  return i32(text.length) + i32(value.length);
}

function chained(in value: Foundation.NSObject): boolean {
  return value instanceof Foundation.NSString && value.length > 3;
}

function lengthOf(in text: Foundation.NSString): i32 {
  return i32(text.length);
}

function passed(in value: Foundation.NSObject): i32 {
  if (value instanceof Foundation.NSString) return lengthOf(value);
  return -1;
}

function copied(in value: Foundation.NSObject): i32 {
  if (value instanceof Foundation.NSString) {
    const text: String = value;
    return i32(text.byteLength);
  }
  return -1;
}

async function pause(): i32 {
  return 1;
}

async function awaited(value: Foundation.NSObject): i32 {
  if (value instanceof Foundation.NSString) {
    const one = await pause();
    return i32(value.length) + one;
  }
  return -1;
}

function reassigned(in first: Foundation.NSObject, in second: Foundation.NSString): i32 {
  let value: Foundation.NSObject = first;
  if (value instanceof Foundation.NSString) {
    const before = i32(value.length);
    value = second;
    return before * 10 + i32(value.length);
  }
  return -1;
}

// A negated check that continues or breaks keeps its proof for the rest of
// the loop body.
function loopLengths(in first: Foundation.NSObject, in second: Foundation.NSObject): i32 {
  let total: i32 = 0;
  let round = 0;
  while (round < 4) {
    round = round + 1;
    let value: Foundation.NSObject = first;
    if (round % 2 == 0) value = second;
    if (!(value instanceof Foundation.NSString)) continue;
    total = total + i32(value.length);
  }
  while (true) {
    const value: Foundation.NSObject = second;
    if (!(value instanceof Foundation.NSString)) {
      total = total + 100;
      break;
    }
    total = total + i32(value.length);
    break;
  }
  return total;
}

async function main(): i32 {
  const text: Foundation.NSString = "hello";
  const longer: Foundation.NSString = "goodbye";
  const value: Foundation.NSObject = text;
  const other = Foundation.NSObject.alloc().init();
  console.log(`${message(value)} ${guarded(value)} ${chained(value)} ${passed(value)} ${copied(value)}`);
  console.log(`${message(other)} ${guarded(other)} ${chained(other)} ${passed(other)} ${copied(other)}`);
  const viaAwait = await awaited(value);
  console.log(`${viaAwait} ${reassigned(value, longer)} ${reassigned(other, longer)}`);
  console.log(`${loopLengths(value, other)} ${loopLengths(other, value)}`);
  return 0;
}
