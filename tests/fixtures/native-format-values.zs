import console from "std/console";

// Values written in a template or to the console: a struct as
// `Name { field: value }`, an enum as `Name.variant(payload)`, an Array, a
// Slice, or a fixed array as `[a, b]`, each element and field written the
// same way. Both compilers print the same text.

struct Point { x: i32; y: i32; }
struct Pair<T> { left: T; right: T; }
struct Named { name: String; point: Point; tags: Array<String>; ratio: f64; flag: boolean; big: u64; small: u8; }
enum Kind { one, two }
enum Shape { circle i32, square Point, none }
class Counter { value: i32; }

function main(): i32 {
  const point = Point({ x: 20, y: 22 });
  const pair = Pair<i32>({ left: 1, right: 2 });
  const named = Named({ name: "ada", point, tags: Array<String>("a", "b"), ratio: 1.5, flag: true, big: 18446744073709551615, small: 7 });
  const kind = Kind.two;
  const shape = Shape.square(point);
  const circle = Shape.circle(3);
  const bare = Shape.none;
  const some: Option<i32> = Option.some(3);
  const none: Option<i32> = Option.none;
  const text: Option<String> = Option.some("hi");
  const fixed = [1, 2, 3];
  const list = Array<Point>(point, Point({ x: 1, y: 2 }));
  const negative: i64 = -5;
  console.log(`${point} | ${pair} | ${named}`);
  console.log(`${kind} | ${shape} | ${circle} | ${bare}`);
  console.log(`${some} | ${none} | ${text} | ${fixed} | ${list} | ${negative}`);
  console.log("console", point, pair, kind, shape, some, none, fixed, list, 1.5, negative);
  return 0;
}
