// A local in one declaration shares its name with a function, a constant, or
// a differently typed local that a later declaration uses.
import console from "std/console";

const limit: i32 = 10;

class Store {
  private run: () => i32;

  constructor(run: () => i32) {
    this.run = run;
  }

  function call(): i32 {
    const run = this.run;
    return run();
  }
}

function run(): i32 {
  const store = new Store(() => 7);
  return store.call();
}

function early(): i32 {
  const limit = "ten";
  const helper = (value: i32): i32 => value * 2;
  const total = helper(4);
  return i32(limit.byteLength) + total;
}

function helper(value: i32): i32 {
  return value + 1;
}

function usesConstant(): i32 {
  return limit + 1;
}

function usesFunction(): i32 {
  return helper(4);
}

struct Counter {
  count: i32;

  function bump(): i32 {
    const total = "sum";
    return this.count + i32(total.byteLength);
  }

  function later(): i32 {
    const total = this.count * 3;
    const apply = (step: i32): i32 => total + step;
    return apply(1);
  }
}

function nested(): i32 {
  const base = 5;
  const outer = (): i32 => {
    const inner = (): i32 => base + 1;
    return inner() + base;
  };
  return outer();
}

function main(): i32 {
  const counter = Counter({ count: 4 });
  console.log(`${run()} ${early()} ${usesConstant()} ${usesFunction()}`);
  console.log(`${counter.bump()} ${counter.later()} ${nested()}`);
  return 0;
}
