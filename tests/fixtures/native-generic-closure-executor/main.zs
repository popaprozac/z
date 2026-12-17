import console from "std/console";
import { thread } from "std/thread";

@thread(main)
class Box {
  value: i32;
  function get(): i32 { return this.value; }
}

@thread(main)
function plain(run: @thread(main) () => i32): i32 { return run(); }
@thread(main)
function generic<T>(run: @thread(main) () => T): T { return run(); }
@thread(main)
function fromValue<T>(value: T, run: @thread(main) (in current: T) => T): T { return run(value); }
@thread(main)
function closureFirst<T>(run: @thread(main) (in current: T) => T, value: T): T { return run(value); }

@thread(main)
function main(): i32 {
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
