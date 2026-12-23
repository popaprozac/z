import console from "std/console";
import native from "./native-c-callback-arguments.h";

// A C callback receives opaque handles as borrowed views (nullable unless
// Clang marks them _Nonnull), enums by their Z type, and its context at any
// position, including through a typedef.
function main(): i32 {
  let total = 0;
  let nulls = 0;
  native.z_cb_visit((thing) => {
    if (thing != null) total = total + native.z_cb_thing_value(thing);
    else nulls = nulls + 1;
  });
  const rows = native.z_cb_rows((count, kind, ref) => {
    let id = 0;
    if (ref != null) id = native.z_cb_opaque_id(ref);
    if (kind == native.Z_CB_LARGE) return count * 100 + id;
    return count;
  });
  const offset = 1000;
  native.z_cb_watch(move (thing) => {
    if (thing != null) return native.z_cb_thing_value(thing) + offset;
    return -2;
  });
  const fired = native.z_cb_fire(1);
  const missing = native.z_cb_fire(-1);
  native.z_cb_unwatch();
  native.z_cb_watch_any(move (thing) => {
    if (thing != null) return native.z_cb_thing_value(thing) * 2;
    return -3;
  });
  const anyFired = native.z_cb_fire(2);
  native.z_cb_unwatch();
  console.log(`${total} ${nulls} ${rows} ${fired} ${missing} ${anyFired}`);
  return 0;
}
