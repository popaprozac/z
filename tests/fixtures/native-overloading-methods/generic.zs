// In generic code a member is chosen once, when the body is checked, and
// every instance calls it.
import console from "std/console";

class Box<T> {
  value: T;
  overload constructor(value: T) { this.value = value; }
  overload constructor(value: T, note: String) { this.value = value; console.log(note); }
  overload function with(x: i32): i32 { return x + 1; }
  overload function with(x: String): i32 { return 100; }
  overload function with(x: boolean, y: T): i32 { return 200; }
  function all(): i32 { return this.with(1) + this.with("a") + this.with(true, copy this.value); }
  overload static function count(x: T): i32 { return 3; }
  overload static function count(x: T, n: i32): i32 { return 3 + n; }
}

struct Reader {
  id: i32;
  // More specialized beats less specialized, and non-generic beats generic.
  overload function kind<T>(x: T): i32 { return 1; }
  overload function kind<T>(x: Array<T>): i32 { return 2; }
  overload function kind(x: i32): i32 { return 3; }
  overload function first<T>(x: T, other: i32): T { return x; }
  overload function first<T>(x: T, other: String): T { return x; }
}

// `kind(value)` is the generic member for every T, i32 included.
function relay<T>(box: Box<T>, reader: Reader, value: T): i32 {
  return box.with(2) * 1000 + reader.kind(value) * 10 + reader.kind(5);
}

function build<T>(value: T): Box<T> { return new Box<T>(value, "built"); }

export function runGeneric(): void {
  const number = new Box<i32>(5);
  const text = new Box<String>("x");
  const reader = Reader({ id: 1 });
  const list = Array<i32>(1, 2);
  console.log(`${number.all()} ${text.all()} ${reader.kind("s")}${reader.kind(list)}${reader.kind(1)}`);
  console.log(`${relay(number, reader, 3)} ${relay(text, reader, "q")}`);
  console.log(`${reader.first("left", 1)} ${reader.first(4, "r")} ${build(9).value} ${Box.count(3)} ${Box.count("z", 1)}`);
}
