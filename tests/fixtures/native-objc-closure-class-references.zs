// An expression-bodied closure that names an imported Objective-C class
// (`Foundation.NSNumber`, `Foundation.NSProcessInfo`); the class name was
// taken for a captured local. A block body already worked.
import console from "std/console";
import Foundation from "Foundation/Foundation.h";

function compute(action: () => i32): i32 {
  return action();
}

function check(action: () => boolean): boolean {
  return action();
}

function main(): i32 {
  const base: i32 = 40;
  const answer = compute(move (): i32 => Foundation.NSNumber.numberWithInt(base).intValue + 2);
  console.log(`${answer}`);
  const hasProcessors = check(move (): boolean => Foundation.NSProcessInfo.processInfo.processorCount > 0);
  console.log(`${hasProcessors}`);
  return 0;
}
