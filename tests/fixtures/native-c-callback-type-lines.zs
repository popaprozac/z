import console from "std/console";
import native from "./native-c-callback-type-lines.h";

class Clicks { count: i32; }

function main(): i32 {
  // A nullable opaque pointer takes a borrowed handle or null.
  const context = native.z_tl_context_default();
  console.log(`${native.z_tl_context_iterate(context, 2)} ${native.z_tl_context_iterate(null, 1)}`);
  // The type line makes the item non-null, so the closure needs no check.
  console.log(`${native.z_tl_visit((item) => native.z_tl_item_value(item) + 2, 0)}`);
  // The header erases the handler's type; the type line states it, and the
  // two-parameter release frees the closure.
  const clicks = new Clicks({ count: 0 });
  const button = native.z_tl_button_get();
  native.z_tl_connect(button, move (clicked) => {
    clicks.count = clicks.count + 1;
    return native.z_tl_button_id(clicked) + clicks.count;
  });
  console.log(`${native.z_tl_emit()} ${native.z_tl_emit()} ${native.z_tl_disconnect()} ${clicks.count}`);
  return 0;
}
