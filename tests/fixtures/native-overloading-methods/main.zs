// Overloaded methods, static methods, and constructors: each call runs the
// member that matches its arguments best, among the members of its kind.
import console from "std/console";
import counters from "./counters.zs";
import { Counter, Counter as Tally } from "./counters.zs";
import { runEffects, runOnMain } from "./effects.zs";
import { runGeneric } from "./generic.zs";
import { runOwned } from "./owned.zs";
import { runTraits } from "./traits.zs";
import { runValues } from "./values.zs";

struct Tool {
  n: i32;
  overload function show(x: i32): String { return `i32 ${x} ${this.n}`; }
  overload function show(x: String): String { return `text ${x} ${this.n}`; }
  overload function show(): String { return this.show(this.n); }
  // A static member and an instance member never compete.
  overload static function make(n: i32): Tool { return Tool({ n }); }
  overload static function make(name: String): Tool { return Tool({ n: 50 }); }
  overload function make(n: i32): String { return `instance ${n}`; }
}

// `overload` is an ordinary name everywhere else.
struct Field { overload: i32; }
class Names {
  start: i32;
  constructor(overload: i32) { this.start = overload; }
  overload function overload(by: i32): i32 { return this.start + by; }
  overload function overload(by: String): i32 { const overload = 40; return overload; }
}

class Point {
  x: i32;
  y: i32;
  label: String;
  overload constructor(x: i32, y: i32) { this.x = x; this.y = y; this.label = "xy"; }
  overload constructor(label: String) { this.x = 0; this.y = 0; this.label = label; }
  overload constructor() { this.x = 7; this.y = 8; this.label = "none"; }
  overload function show(): String { return `${this.x},${this.y} ${this.label}`; }
  overload function show(prefix: String): String { return `${prefix} ${this.show()}`; }
  // Defaults count as they do in a set of functions.
  overload function moved(by: i32, times: i32 = 2): i32 { return this.x + by * times; }
  overload function moved(by: String): i32 { return -1; }
}

// One marked member needs no other.
class Lone {
  overload constructor() {}
  overload function only(): i32 { return 1; }
}

// A call through an optional receiver chooses its member as any call does.
function through(point: Option<Point>): String {
  const text = point?.show("maybe");
  return match (text) { some(shown) => shown; none => "nothing"; };
}

async function main(): i32 {
  const tool = Tool.make(3);
  const named = Tool.make("hello");
  console.log(`${tool.show(1)} | ${tool.show("a")} | ${named.show()} | ${tool.make(4)}`);
  const names = new Names(2);
  const field = Field({ overload: 6 });
  console.log(`${field.overload} ${names.overload(3)} ${names.overload("x")}`);
  const point = new Point(1, 2);
  const label = new Point("q");
  const empty = new Point();
  console.log(`${point.show()} | ${label.show("Q")} | ${empty.show("R")}`);
  const lone = new Lone();
  console.log(`${point.moved(3)} ${point.moved(3, 3)} ${point.moved("x")} ${lone.only()}`);
  console.log(`${through(Option.some(point))} ${through(Option<Point>.none)}`);
  // Through an import, a renamed import, and a namespace.
  const first = new Counter(5);
  const second = new Tally("four");
  const third = new counters.Counter("eleven chars");
  const fourth = counters.Counter.start("abc");
  console.log(`${first.add(1)} ${second.add("xx")} ${third.count} ${fourth.count} ${Counter.start(9).count}`);
  runGeneric();
  runOwned();
  await runTraits();
  runValues();
  await runEffects();
  runOnMain();
  return 0;
}
