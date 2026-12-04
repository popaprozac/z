// An `inout` Objective-C parameter, read and assigned without a closure,
// then captured by a closure that only reads it.
import native from "native-objc-closure-captures.h";
import console from "std/console";

function named(length: i32): native.ZNamed {
  const value = native.ZNamed.alloc().init();
  value.length = length;
  return value;
}

function swapInto(inout slot: native.ZNamed, in next: native.ZNamed): i32 {
  const before = i32(slot.length);
  slot = next;
  return before;
}

function readInto(inout slot: native.ZNamed): i32 {
  const measure = (): i32 => i32(slot.length);
  return measure();
}

function main(): i32 {
  native.z_capture_watch();
  let slot = named(1);
  const next = named(2);
  const before = swapInto(inout slot, next);
  console.log(before, slot.length, readInto(inout slot), native.z_capture_count());
  return 0;
}
