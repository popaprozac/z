import console from "std/console";
import native from "./native-c-callback-signal-overloads.h";

class Counter { count: i32; }

function main(): i32 {
  const clicks = new Counter({ count: 0 });
  const button = native.z_so_button();
  const window = native.z_so_window();
  // The signal name chooses the declaration, and with it the instance and
  // handler types.
  native.z_so_signal_connect(button, "clicked", move (clicked) => {
    clicks.count = clicks.count + native.z_so_button_id(clicked);
  }, 0);
  native.z_so_signal_connect(window, "close-request", move (closing) => native.z_so_window_id(closing) + clicks.count, 0);
  native.z_so_emit_clicked();
  native.z_so_emit_clicked();
  console.log(`${clicks.count} ${native.z_so_emit_close_request()} ${native.z_so_disconnect_all()}`);
  return 0;
}
