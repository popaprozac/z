import console from "std/console";

function sum(
  a: i32,
  b: i32,
): i32 {
  return a + b;
}

function first<T,>(value: T,): T {
  return value;
}

function applyTwice(run: (value: i32,) => i32, value: i32): i32 {
  return run(run(value,),);
}

class Counter {
  readonly start: i32;

  constructor(start: i32,) {
    this.start = start;
  }
}

struct Point { x: i32; y: i32; }

export function main(): i32 {
  const items = Array<i32>(1, 2,);
  let nested = Array<Array<i32,>>();
  nested.push(Array<i32>(7,),);
  const point = Point({ x: 1, y: 2, });
  const add = (left: i32, right: i32,): i32 => left + right;
  const counter = new Counter(5,);
  const total = sum(
    3,
    4,
  );
  const doubled = applyTwice((value: i32,): i32 => value * 2, 3,);
  console.log(`${total} ${items.length} ${nested[0][0]} ${point.y} ${first<i32,>(9,)} ${add(1, 2,)} ${counter.start} ${doubled}`);
  return 0;
}
