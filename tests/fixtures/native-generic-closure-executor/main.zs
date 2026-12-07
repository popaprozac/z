import console from "std/console";
import { thread } from "std/thread";

class Box on thread.main {
  value: i32;
  function get(): i32 { return this.value; }
}

function plain(run: () => i32 on thread.main): i32 on thread.main { return run(); }
function generic<T>(run: () => T on thread.main): T on thread.main { return run(); }
function fromValue<T>(value: T, run: (in current: T) => T on thread.main): T on thread.main { return run(value); }
function closureFirst<T>(run: (in current: T) => T on thread.main, value: T): T on thread.main { return run(value); }

function main(): i32 on thread.main {
  const box = new Box({ value: 2 });
  const a = plain(move (): i32 => box.get());
  const b = generic<i32>(move (): i32 => box.get());
  // T is settled by the closure, which still runs on thread.main.
  const c = generic(move (): i32 => box.get());
  const d = fromValue(1, move (in current: i32): i32 => current + box.get());
  const e = closureFirst(move (in current: i32): i32 => current * box.get(), 5);
  const f = generic(move (): i32 => {
    const doubled = box.get() * 2;
    return doubled;
  });
  console.log(a, b, c, d, e, f);
  return 0;
}
