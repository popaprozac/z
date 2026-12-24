import callbacks from "callbacks.h";
import console from "std/console";
import { thread } from "std/thread";

@thread(main)
class Counter {
  count: i32;

  function add(inout this, value: i32): i32 {
    this.count = this.count + value;
    return this.count;
  }
}

@thread(main)
function sum(left: i32, right: i32): i32 { return left + right; }

@thread(main)
function main(): i32 {
  let counter = new Counter({ count: 0 });
  // Kept by C and called later, as `thread caller` promises, on this thread.
  callbacks.z_register_context_callback(move (value: i32): i32 => counter.add(value));
  const first = callbacks.z_invoke_context_callback(4);
  const second = callbacks.z_invoke_context_callback(3);
  callbacks.z_clear_context_callback();
  console.log(`kept ${first} ${second} ${counter.count}`);
  // Called only during the call, with a context and without one.
  const during = callbacks.z_apply_context_twice_i32(5, (value) => counter.add(value));
  console.log(`during ${during} ${counter.count}`);
  const direct = callbacks.z_apply_i32(5, 6, (left, right) => sum(left, right));
  console.log(`direct ${direct}`);
  return 0;
}
