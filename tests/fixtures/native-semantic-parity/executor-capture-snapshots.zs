import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

// A hop to a @thread(main) function takes private copies of its by-value
// arguments: a String or a cleanup-free value (scalars, fixed arrays, structs,
// enums, Option).

struct Point {
  x: i32;
  y: i32;
}

enum Shape {
  dot Point,
  empty,
}

@thread(main)
async function total(label: String, point: Point, shape: Shape, maybe: Option<i32>, fixed: i32[3]): i32 {
  const fromShape = match (shape) {
    dot(inner) => inner.x + inner.y;
    empty => 0;
  };
  const fromOption = match (maybe) {
    some(value) => value;
    none => 0;
  };
  console.log(`${label} ${point.x + point.y} ${fromShape} ${fromOption} ${fixed[0] + fixed[2]}`);
  return point.x + point.y + fromShape + fromOption + fixed[0] + fixed[2];
}

async function summarize(): i32 {
  const label = "sum";
  const point = Point({ x: 1, y: 2 });
  const shape = Shape.dot(Point({ x: 3, y: 4 }));
  const maybe = Option<i32>.some(5);
  const fixed = [6, 7, 8];
  await delay(1);
  return await total(copy label, point, shape, maybe, fixed);
}

async function main(): i32 {
  const total = await summarize();
  console.log(`total ${total}`);
  return total - 29;
}
