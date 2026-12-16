import { helperDouble } from "./helpers.zs";

@abi(c, name: "ZGeoPoint")
struct Point {
  x: i32;
  y: i32;
}

@abi(c, name: "ZGeoStatus")
enum Status: i32 {
  negative,
  zero,
  positive,
}

@abi(c, name: "zgeo_add")
export function add(left: i32, right: i32): i32 {
  return left + right;
}

// Calls `add` by its Z name; the C symbol is zgeo_add.
@abi(c, name: "zgeo_answer")
export function answer(): i32 {
  return add(helperDouble(10), 22);
}

@abi(c, name: "zgeo_translate")
export function translate(point: Point, dx: i32, dy: i32): Point {
  return Point({ x: point.x + dx, y: point.y + dy });
}

@abi(c, name: "zgeo_classify")
export function classify(value: i32): Status {
  if (value < 0) return Status.negative;
  if (value == 0) return Status.zero;
  return Status.positive;
}

// C-only: C sees zgeo_private_sum, Z importers of this module don't see it.
@abi(c)
function zgeo_private_sum(left: i32, right: i32): i32 {
  return add(left, right) + 1;
}
