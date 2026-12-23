import console from "std/console";
import { seven } from "./steps.zs";
import steps from "./steps.zs";

// A function's own name passed to an `in` parameter: a value with no stored
// place, which the caller holds for the call.

enum Problem { bad }

function eight(): i32 { return 8; }
function twice(value: i32): i32 { return value * 2; }

function call(in run: () => i32): i32 { return run(); }
function apply(in change: (value: i32) => i32, value: i32): i32 { return change(value); }
function risky(in run: () => i32 throws Problem): i32 {
  return match (attempt run()) { success(value) => value; failure(_) => -1; };
}

class Runner {
  bias: i32;
  constructor(in run: () => i32) { this.bias = run(); }
  function now(in run: () => i32): i32 { return run() + this.bias; }
  static function shared(in run: () => i32): i32 { return run(); }
}

async function lent(in run: () => i32): i32 { return run(); }

async function main(): i32 {
  console.log(call(eight), call(seven), call(steps.seven), apply(twice, 21));
  // The borrow may be written out.
  console.log(call(in eight), apply(in twice, 4));
  // One that cannot fail, where one that may is expected.
  console.log(risky(eight), risky(steps.seven));

  const runner = new Runner(eight);
  console.log(runner.bias, runner.now(steps.seven), Runner.shared(eight));

  // A stored closure that borrows the value for each call.
  const show: (in run: () => i32) => i32 = (in run: () => i32) => run();
  console.log(show(eight), show(eight));

  // An async call borrows named storage, so the function is bound first.
  const bound: () => i32 = eight;
  console.log(await lent(bound));
  return 0;
}
