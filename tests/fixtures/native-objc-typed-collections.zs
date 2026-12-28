// A C function can take or return a collection that says what it holds. Z has
// it as the plain collection, as it does for a method.
import console from "std/console";
import Foundation from "Foundation/Foundation.h";
import native from "./native-objc-typed-collections.h";

function main(): i32 {
  const names = native.z_names();
  const first: Foundation.NSString = "one";
  const found = names.containsObject(first) ? "one" : "nothing";
  console.log(`${names.count} names, first ${found}`);
  const dash: Foundation.NSString = "-----";
  console.log(`joined ${native.z_joined(names, dash)}`);
  const counts = native.z_counts(0);
  console.log(`${native.z_info(counts)} counts`);
  if (native.z_info(native.z_counts(1)) < 0) console.log("no info");
  console.log(`${native.z_list(names)} in a list`);
  return 0;
}
