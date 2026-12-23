// Overload sets read as function values: the type the value must have
// chooses the non-generic member with exactly that function type, wherever a
// value has an expected type.
import console from "std/console";
import { show } from "./format.zs";
import { show as again } from "./relay.zs";

overload function label(value: i32): String { return `int ${value}`; }
overload function label(value: String): String { return `text ${value}`; }
overload function label(value: i32, width: i32): String { return `int ${value}/${width}`; }
overload function label<T>(values: Array<T>): String { return `array ${values.length}`; }

type Labeler = (value: i32) => String;

struct Formatter { format: (value: String) => String; }

function applyTo(f: (value: i32) => String, value: i32): String { return f(value); }
function chooser(): (value: String) => String { return label; }

// Passed to an overloaded call, the value takes each member's parameter type
// in that member's trial: only feed(f: (value: String) => String) accepts it.
overload function feed(f: (value: String) => String): String { return f("fed"); }
overload function feed(f: (flag: boolean) => String): String { return "boolean"; }

// In generic code the value's member is chosen once, as a call's is.
function relayed<T>(x: T): String {
  const f: (value: i32) => String = label;
  return f(7);
}

export function runValues(): void {
  const a: (value: i32) => String = label;
  let b: (value: String) => String = (value) => value;
  b = label;
  const c = applyTo(label, 3);
  const chosen = chooser();
  const d = chosen("returned");
  const list: Labeler[2] = [label, label];
  const literal = Formatter({ format: label });
  let formatter = Formatter({ format: (value) => value });
  formatter.format = label;
  const pair: (value: i32, width: i32) => String = label;
  console.log(`${a(1)} ${b("assigned")} ${c} ${d} ${list[1](2)} ${literal.format("field")} ${formatter.format("set")} ${pair(4, 8)}`);

  // An imported set, through a re-export too. A default is not part of a
  // function type, so the value of show(value: f64, digits: i32 = 2) takes both.
  const imported: (value: f64, digits: i32) => String = show;
  const relayedShow: (value: String) => String = again;
  console.log(`${imported(2.5, 3)} ${relayedShow("x")} ${feed(label)} ${relayed(true)} ${relayed("s")}`);
}
