// A method called on a value read through a class property: the receiver
// is a value, though its path starts at a type.
import Foundation from "Foundation/Foundation.h";
import console from "std/console";

function main(): i32 {
  const direct = Foundation.NSUserDefaults.standardUserDefaults.synchronize();
  const defaults = Foundation.NSUserDefaults.standardUserDefaults;
  const bound = defaults.synchronize();
  const count = Foundation.NSProcessInfo.processInfo.processorCount;
  console.log(`${direct == bound} ${count > 0}`);
  return 0;
}
