// A fixed array of Objective-C objects: built from locals, held in a
// struct, read, and assigned through its element accessors.
import Foundation from "Foundation/Foundation.h";
import console from "std/console";

struct Labels { texts: Foundation.NSString[2]; }

function lengths(in texts: Foundation.NSString[2]): i32 {
  return i32(texts[0].length) + i32(texts[1].length);
}

function main(): i32 {
  const first: Foundation.NSString = "one";
  const second: Foundation.NSString = "three";
  let pair: Foundation.NSString[2] = [first, second];
  const labels = Labels({ texts: [second, first] });
  const before = lengths(pair);
  pair[0] = second;
  let total = 0;
  for (const text of pair) {
    total = total + i32(text.length);
  }
  console.log(`${before} ${total} ${lengths(labels.texts)} ${i32(labels.texts[0].length)} ${i32(first.length)}`);
  return 0;
}
