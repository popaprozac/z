import Foundation from "Foundation/Foundation.h";
import console from "std/console";
import { scheduler } from "std/async";

// `usize.addressOf(in object)` reads an Objective-C object's address without
// retaining it. NSObject's hash is its address.

function sameAddress(in object: Foundation.NSObject): boolean {
  return u64(usize.addressOf(in object)) == u64(object.hash);
}

async function acrossAwait(): boolean {
  const object = Foundation.NSObject.alloc().init();
  const before = usize.addressOf(in object);
  await scheduler.yield();
  return before == usize.addressOf(in object) && u64(before) == u64(object.hash);
}

@thread(main)
function onMain(): boolean {
  const object = Foundation.NSObject.alloc().init();
  return u64(usize.addressOf(in object)) == u64(object.hash);
}

async function main(): i32 {
  const object = Foundation.NSObject.alloc().init();
  const other = Foundation.NSObject.alloc().init();
  console.log("objc", sameAddress(in object), usize.addressOf(in object) == usize.addressOf(in other));
  console.log("async", await acrossAwait());
  console.log("main", onMain());
  return 0;
}
