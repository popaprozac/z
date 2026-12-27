import console from "std/console";
import Foundation from "Foundation/Foundation.h";

// A local may have the name of an Objective-C class the body uses.

function parses(NSURL: String): boolean {
  const parsed = Foundation.NSURL.URLWithString(NSURL);
  return parsed != null;
}

function main(): i32 {
  const NSProcessInfo = Foundation.NSProcessInfo.processInfo;
  const NSDate = Foundation.NSDate.date();
  const NSNumber = 3;
  console.log(`${parses("https://example.com")} ${NSProcessInfo.processorCount > 0} ${NSNumber}`);
  return 0;
}
