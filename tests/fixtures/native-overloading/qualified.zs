// Functions read as values through a namespace import behave as they do by
// name: an overload set's member is chosen by the expected type wherever a
// value has one.
import console from "std/console";
import kit from "./kit.zs";

type Coder = (code: i32) => String;

struct Holder { run: (text: String) => String; }

function applyTo(f: (code: i32) => String, code: i32): String { return f(code); }
function chooser(): (text: String) => String { return kit.emit; }
function attempted(f: (code: i32) => String throws String): String {
  const outcome = attempt f(6);
  return match (outcome) {
    success(value) => value;
    failure(error) => error;
  };
}

struct Shadow { plain: (code: i32) => String; limit: i32; }

// A local that shadows the namespace is read and called as itself.
function shadowed(): String {
  const kit = Shadow({ plain: (code) => `local ${code}`, limit: 9 });
  const read = kit.plain;
  const called = kit.plain(8);
  return `${read(7)} ${called} ${kit.limit}`;
}

export function runQualified(): void {
  const typed: Coder = kit.plain;
  const untyped = kit.plain;
  const chosen: (code: i32) => String = kit.emit;
  const passed = applyTo(kit.emit, 2);
  const returned = chooser();
  const list: Coder[2] = [kit.plain, kit.emit];
  const holder = Holder({ run: kit.emit });
  let assigned: Coder = (code) => "unset";
  assigned = kit.emit;
  let field = Holder({ run: (text) => text });
  field.run = kit.emit;
  console.log(`${typed(1)} ${untyped(2)} ${chosen(3)} ${passed} ${returned("r")} ${list[0](4)} ${list[1](5)} ${holder.run("h")} ${assigned(6)} ${field.run("f")}`);

  // `@abi(c)` functions and re-exports, and a function that cannot fail
  // where one that may is expected.
  const doubled = kit.twice;
  const scaled: (value: i32, by: i32) => i32 = kit.scale;
  const flagged = kit.flagText;
  const displayed: (value: String) => String = kit.display;
  const widened = attempted(kit.plain);
  console.log(`${doubled(3)} ${scaled(2, 7)} ${flagged(false)} ${displayed("d")} ${widened} ${shadowed()} ${kit.limit}`);
}

// A `@thread(main)` function is a value only where code runs on thread.main.
@thread(main)
export function runOnMain(): i32 {
  const onMain: @thread(main) (value: i32) => i32 = kit.onMain;
  return onMain(1);
}
