import console from "std/console";
import objc from "std/objc";
import Foundation from "Foundation/Foundation.h";

// objc.pool closures assign the bindings they capture: a `let` number, an
// owned String, an NSString, and an `inout` parameter, from void and
// value-returning pools. The pool helper took every capture as a const
// pointer, which clang refused to assign through.
function bump(inout count: i32): void {
  objc.pool((): void => {
    count = count + 100;
  });
}

function main(): i32 {
  let total: i32 = 0;
  objc.pool((): void => {
    total = total + 5;
  });
  let label = "start";
  const doubled = objc.pool((): i32 => {
    label = `${label}-pooled`;
    total = total * 2;
    return total + 1;
  });
  let word: Foundation.NSString = "before";
  objc.pool((): void => {
    word = "after";
    total = total + 1;
  });
  bump(inout total);
  const kept = total;
  console.log(`total ${kept} doubled ${doubled} label ${label} word ${word} ${word.length}`);
  return 0;
}
