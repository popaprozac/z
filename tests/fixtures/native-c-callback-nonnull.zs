import console from "std/console";
import native from "./native-c-callback-nonnull.h";

// A `_Nonnull` callback handle needs no null check; if C passes NULL anyway,
// the adapter stops the program before the closure runs.
function main(): i32 {
  console.log(`${native.z_cb_item_check(1, (item) => native.z_cb_item_value(item) * 2)}`);
  return native.z_cb_item_check(-1, (item) => native.z_cb_item_value(item));
}
