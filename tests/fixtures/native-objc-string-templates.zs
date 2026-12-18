// A non-null NSString interpolates as its UTF-8 bytes: a stored one, a
// message or property result that only ARC owns, a narrowed nullable one,
// and one among other values. Each part is a fresh String the template frees.
import Foundation from "Foundation/Foundation.h";
import console from "std/console";

function maybe(present: boolean): Foundation.NSString | null {
  if (present) return "maybe";
  return null;
}

function shout(in text: Foundation.NSString): String {
  return `${text.uppercaseString}!`;
}

function main(): i32 {
  const text: Foundation.NSString = "héllo";
  const empty: Foundation.NSString = "";
  console.log(`stored=${text} empty=[${empty}]`);
  console.log(`temporary=${text.stringByAppendingString(" wörld")} property=${text.uppercaseString}`);
  const value = maybe(true);
  if (value != null) console.log(`narrowed=${value}`);
  const label = "count";
  const count: i32 = 3;
  console.log(`${label}=${count} ${text}/${shout(text)} ok=${true} ratio=${0.5}`);
  let total: usize = 0;
  let index: i32 = 0;
  while (index < 1000) {
    const line = `${text.stringByAppendingString("-")}${index}`;
    total = total + line.byteLength;
    index = index + 1;
  }
  const describe = move (): String => `closure=${text.uppercaseString}`;
  const described = describe();
  console.log(`total=${total} ${described}`);
  return 0;
}
