import console from "std/console";

@raw(c)
function add(left: i32, right: i32): i32 {
  /* Braces in comments and strings stay native source: { */
  const char *close = "}";
  (void)close;
  return left + right;
}

@abi(c)
struct Point {
  x: f64;
  y: f64;
}

@abi(c)
enum Status: i32 {
  ready,
  stopped,
}

@abi(c)
export function z_attribute_fixture_sum(left: i32, right: i32): i32 {
  return add(left, right);
}

function main(): i32 {
  const point = Point({ x: 1.0, y: 2.0 });
  const status = Status.stopped;
  console.log(`${add(2, 3)} ${point.x + point.y} ${status == Status.stopped} ${z_attribute_fixture_sum(1, 2)}`);
  return 0;
}
