// A static method read as a value: `Type.m` is one function, and the type
// the value must have chooses the member of an overload set.
import console from "std/console";
import callbacks from "../callbacks.h";
import library from "./counters.zs";

class Maker {
  static function nine(): i32 { return 9; }
  static function plus(x: i32): i32 { return x + 100; }
  static function check(x: i32): i32 throws String { if (x > 3) throw "big"; return x; }
  static function multiply(left: i32, right: i32): i32 { return left * right; }
  private static function hidden(): i32 { return 5; }
  static function reveal(): i32 { return run(Maker.hidden); }
  overload static function same(x: i32): i32 { return x + 1; }
  overload static function same(x: String): String { return `<${x}>`; }
  overload static function same(left: i32, right: i32): i32 { return left + right; }
}

struct Holder { apply: (x: i32) => i32; }

function run(f: () => i32): i32 { return f(); }
function apply(f: (x: i32) => i32, x: i32): i32 { return f(x); }
function attempted(f: (x: i32) => i32 throws String, x: i32): i32 {
  return match (attempt f(x)) { success(value) => value; failure(_) => -1; };
}
function relay<T>(x: T, f: (x: T) => T): T { return f(x); }

export function runValues(): void {
  const nine = Maker.nine;
  const typed: () => i32 = Maker.nine;
  console.log(`${nine()} ${typed()} ${run(Maker.nine)} ${Maker.reveal()}`);
  console.log(`${attempted(Maker.check, 2)} ${attempted(Maker.check, 9)} ${attempted(Maker.plus, 1)}`);
  const number: (x: i32) => i32 = Maker.same;
  const text: (x: String) => String = Maker.same;
  const holder = Holder({ apply: Maker.same });
  const held = holder.apply;
  console.log(`${number(1)} ${text("hi")} ${apply(Maker.same, 41)} ${held(7)} ${relay(5, Maker.same)}`);
  const make: (name: String) => library.Counter = library.Counter.start;
  const made = make("abcd");
  console.log(`${made.count} ${callbacks.z_apply_i32(6, 7, Maker.multiply)} ${callbacks.z_apply_i32(6, 7, Maker.same)}`);
}
