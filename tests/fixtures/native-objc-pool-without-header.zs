import console from "std/console";
import objc from "std/objc";

// objc.pool with no Objective-C header imported: the std/objc import alone
// makes the program Objective-C. Native built it as C, where clang refused
// @autoreleasepool.
function pooled(limit: i32): i32 {
  return objc.pool((): i32 => {
    if (limit > 100) return 0;
    return limit + 1;
  });
}

function main(): i32 {
  const total = objc.pool((): i32 => {
    return pooled(4) + pooled(200);
  });
  console.log(`pooled ${total}`);
  return 0;
}
