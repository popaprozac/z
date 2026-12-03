import console from "std/console";

// A borrowed method call on a computed value that owns nothing: the
// receiver is held for the statement, made once, and only where it runs.

struct Inner {
  n: i32;
  function twice(): i32 { return this.n * 2; }
}

struct Point {
  x: i32;
  y: i32;
  function sum(): i32 { return this.x + this.y; }
  function plus(in other: Point): Point { return Point({ x: this.x + other.x, y: this.y + other.y }); }
  function scaled(by: i32): Point { return Point({ x: this.x * by, y: this.y * by }); }
  static function unit(): Point { return Point({ x: 1, y: 1 }); }
}

struct Wrap {
  inner: Inner;
  point: Point;
}

struct Box<T> {
  value: T;
  function get(): T { return this.value; }
}

function point(seed: i32): Point {
  console.log(`made ${seed}`);
  return Point({ x: seed, y: seed + 1 });
}

function wrap(seed: i32): Wrap {
  return Wrap({ inner: Inner({ n: seed }), point: Point({ x: seed, y: seed }) });
}

function boxed(seed: i32): Box<i32> { return Box<i32>({ value: seed }); }

function risky(seed: i32): Point throws String {
  if (seed < 0) throw "negative";
  return Point({ x: seed, y: 1 });
}

function tried(seed: i32): i32 throws String {
  return (try risky(seed)).sum();
}

function returned(): i32 {
  return point(20).sum();
}

function main(): i32 {
  const called = point(1).sum();
  const base = Point({ x: 1, y: 2 });
  const chained = base.plus(Point({ x: 3, y: 4 })).scaled(2).sum();
  const fromStatic = Point.unit().sum();
  const flag = base.x > 0;
  const chosen = (flag ? base : Point.unit()).sum();
  console.log(`${called} ${chained} ${fromStatic} ${chosen}`);

  const off = false;
  if (off && point(7).sum() > 3) console.log("ran 7");
  if (!off || point(8).sum() > 3) console.log("skipped 8");
  if (!off && point(9).sum() > 3) console.log("ran 9");

  let turn: i32 = 0;
  while (point(turn).sum() < 5) {
    turn = turn + 1;
  }
  const ordered = point(11).sum() + point(12).sum() * point(13).sum();
  console.log(`${turn} ${ordered} ${point(5).sum()} ${Point.unit().scaled(3).sum()}`);

  const members = wrap(3).point.sum() + wrap(4).inner.twice();
  const generic = boxed(9).get() + Box<i32>({ value: 1 }).get();
  const direct = match (attempt tried(4)) {
    success(value) => value;
    failure(_) => -1;
  };
  const failed = match (attempt tried(-4)) {
    success(value) => value;
    failure(_) => -1;
  };
  console.log(`${members} ${generic} ${direct} ${failed} ${returned()}`);
  return 0;
}
