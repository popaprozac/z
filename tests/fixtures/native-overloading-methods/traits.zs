// A set satisfies a trait's requirement through the member with its exact
// signature, for a bound, a trait value, and a loop's iterator.
import console from "std/console";
import { Iterator } from "std/iteration";

trait Shape { function area(scale: i32): i32; function name(): String; }
trait Sink<T> { function put(inout this, x: T): void; }
trait Loader { async function load(id: i32): i32; }

class Square implements Shape, Loader {
  side: i32;
  constructor(side: i32) { this.side = side; }
  overload function area(): i32 { return this.side; }
  overload function area(scale: String): i32 { return -1; }
  overload function area(scale: i32): i32 { return this.side * scale; }
  overload function name(): String { return "square"; }
  overload function name(suffix: i32): String { return "nope"; }
  overload async function load(id: String): i32 { return -1; }
  overload async function load(id: i32): i32 { return this.side + id; }
}

// Two instances of one generic trait take two members of the set.
struct Log implements Sink<i32>, Sink<String> {
  total: i32;
  overload function put(inout this, x: i32): void { this.total = this.total + x; }
  overload function put(inout this, x: String): void { this.total = this.total + 1000; }
  overload function put(inout this, x: boolean): void { this.total = -5; }
}

struct Count implements Iterator<i32> {
  at: i32;
  overload function next(inout this, by: i32): Option<i32> { this.at = this.at + by; return Option.some(this.at); }
  overload function next(inout this): Option<i32> {
    if (this.at >= 3) return Option<i32>.none;
    this.at = this.at + 1;
    return Option.some(this.at);
  }
}

function describe<T: Shape>(in shape: T): String { return `${shape.name()} ${shape.area(3)}`; }
function dynamic(in shape: Shape): String { return `${shape.name()} ${shape.area(4)}`; }
function number<S: Sink<i32>>(inout sink: S): void { sink.put(7); }
function text<S: Sink<String>>(inout sink: S): void { sink.put("a"); }
async function loaded(loader: Loader): i32 { return await loader.load(5); }
async function loadedBy<L: Loader>(loader: L): i32 { return await loader.load(6); }

function looped(): i32 {
  let sum: i32 = 0;
  for (const value of Count({ at: 0 })) { sum = sum + value; }
  let rest = Count({ at: 0 });
  rest.next(2);
  for (const value of inout rest) { sum = sum * 10 + value; }
  return sum;
}

export async function runTraits(): void {
  const square = new Square(5);
  console.log(`${square.area() + square.area(2)} ${describe(square)} ${dynamic(square)} ${looped()}`);
  let log = Log({ total: 0 });
  number(inout log);
  text(inout log);
  const total = log.total;
  log.put(true);
  console.log(`${total} ${log.total} ${await loaded(square)} ${await loadedBy(square)}`);
}
