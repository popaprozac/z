import console from "std/console";
import { Box, Options, Window, center, pick, total } from "./options.zs";

function greet(name: String, punctuation: String = "!", times: i32 = 1): String {
  let text = "";
  let count = 0;
  while (count < times) {
    text = `${text}${name}${punctuation}`;
    count = count + 1;
  }
  return text;
}

// A default may itself call a function with defaults.
function shout(text: String = greet("hey", "!!")): String { return text; }

function measure(in text: String = "default-text"): usize { return text.byteLength; }

struct Counter {
  n: i32;
  function bump(inout this, by: i32 = 1): void { this.n = this.n + by; }
}

// A bare object literal takes its type from where it goes.
function made(): Options { return { label: "made" }; }

function labelOf(options: Option<Options>): String {
  return match (options) {
    some(value) => copy value.label;
    none => "none";
  };
}

// A generic body calling a function with defaults.
function tagged<T>(value: T): T {
  const label = greet("g");
  console.log(label);
  return value;
}

function main(): i32 {
  const plain = center();
  const fancy = center(Options({ label: "fancy" }), 9);
  console.log(`${plain} ${fancy}`);
  const once = greet("hi");
  const twice = greet("hi", ".", 2);
  const loud = shout();
  console.log(`${once} ${twice} ${loud}`);
  console.log(`${measure()} ${measure("abc")}`);
  const window = Window.make();
  const animated = window.center();
  const still = window.center(Options());
  console.log(`${animated} ${still}`);
  let counter = Counter({ n: 0 });
  counter.bump();
  counter.bump(5);
  const box = Box<i32>({ value: 3 });
  const described = box.describe();
  const crate = box.describe("crate");
  console.log(`${counter.n} ${described} ${crate} ${pick(4)} ${pick(5, 1)} ${total()} ${total(Array<i32>(10))}`);
  console.log(`${tagged(7)}`);
  const viaArgument = center({ label: "bare" });
  const declared: Options = { label: "declared" };
  let assigned = Options();
  assigned = { label: "assigned", animate: true };
  const returned = made();
  const payload = labelOf(Option<Options>.some({ label: "payload" }));
  console.log(`${viaArgument} ${declared.label} ${assigned.label}:${assigned.animate} ${returned.label} ${payload}`);
  return 0;
}
