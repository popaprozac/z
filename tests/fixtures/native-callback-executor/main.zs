import console from "std/console";
import { thread } from "std/thread";

class Box on thread.main {
  value: i32;
  function get(): i32 { return this.value; }
}

// Thread-free helpers: each only invokes its callback during the call.
function measure(in run: () => i32): i32 { return run(); }
function twice(in run: () => i32): i32 { return measure(run) + measure(run); }

struct Layout {
  scale: i32;
  function apply(in run: (in base: i32) => i32): i32 { return run(this.scale); }
}

function main(): i32 on thread.main {
  const box = new Box({ value: 3 });
  // Each callback runs on main, inside the call, so it may use main-bound box.
  const a = measure(move (): i32 => box.get());
  const b = twice(() => box.get());
  const layout = Layout({ scale: 4 });
  const c = layout.apply(move (in base: i32): i32 => base * box.get());
  // A callback's own callbacks inherit its proof the same way.
  const d = measure(move (): i32 => measure(move (): i32 => box.get() + 1));
  console.log(a, b, c, d);
  return 0;
}
