// `if comptime` inside an async function across awaits, a generic function,
// a method (nested), and a closure.
import console from "std/console";
import { build } from "std/build";

const DEEP: boolean = true;

async function tick(n: i32): i32 { return n + 1; }

async function work(n: i32): i32 {
  if comptime (build.release) {
    const a = await tick(n);
    return a * 10;
  } else {
    const a = await tick(n);
    const b = await tick(a);
    return b;
  }
}

function pick<T>(value: T, other: T): T {
  if comptime (!build.release) {
    return value;
  }
  return other;
}

struct Counter {
  count: i32;
  function bump(inout this): void {
    if comptime (DEEP) {
      if comptime (build.release) {
        this.count = this.count + 100;
      } else {
        this.count = this.count + 1;
      }
    }
  }
}

async function main(): i32 {
  const w = await work(1);
  const p = pick(7, 8);
  let c = Counter({ count: 0 });
  c.bump();
  const f = (x: i32): i32 => {
    if comptime (build.release) {
      return x * 2;
    } else {
      return x + 1;
    }
  };
  const g = f(5);
  console.log(`${w} ${p} ${c.count} ${g}`);
  return 0;
}
