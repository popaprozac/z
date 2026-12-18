import Foundation from "Foundation/Foundation.h";
import console from "std/console";

// `??` on a nullable NSString gives the string, or the fallback for nil,
// also along a chain.

function saved(present: boolean): Foundation.NSString | null {
  if (present) return "ada";
  return null;
}

function main(): i32 {
  const missing = saved(false);
  const found = saved(true);
  const greeting: String = missing ?? "guest";
  const name: String = found ?? "guest";
  console.log(`Hello ${greeting} and ${name}`);
  const first: String = missing ?? found ?? "nobody";
  const last: String = missing ?? missing ?? "nobody";
  console.log(`names ${first} ${last}`);
  return 0;
}
