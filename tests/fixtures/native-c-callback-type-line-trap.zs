import console from "std/console";
import native from "./native-c-callback-type-lines.h";

// A type line's `_` makes a handle non-null; if C passes NULL anyway, the
// adapter stops the program before the closure runs.
function main(): i32 {
  console.log(`${native.z_tl_visit((item) => native.z_tl_item_value(item), 0)}`);
  return native.z_tl_visit((item) => native.z_tl_item_value(item), 1);
}
