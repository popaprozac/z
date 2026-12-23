// Overloaded module functions: each call runs the member that matches its
// arguments best, by per-argument rank and then the tie-breaks.
import console from "std/console";
import { target } from "std/target";
import { show, showFlag } from "./format.zs";
import { show as again } from "./relay.zs";
import { Holder, Signal, Square, deep, measured, shallow, show as same, tag, unbounded, viaClosure } from "./generic.zs";
import { runValues } from "./values.zs";
import { runOnMain, runQualified } from "./qualified.zs";

struct Box<T> { value: T; }
struct Pair<A, B> { first: A; second: B; }

trait Shape { function area(): i32; }
trait Named { function name(): String; }
struct Circle implements Shape, Named {
  r: i32;
  function area(): i32 { return this.r * this.r * 3; }
  function name(): String { return "circle"; }
}

// An integer literal as another integer type (rank 2) beats it as a float
// (rank 3).
overload function width(x: i64): String { return "i64"; }
overload function width(x: f64): String { return "f64"; }

// A literal at its default type is exact.
overload function small(x: u8): String { return "u8"; }
overload function small(x: i32): String { return "i32"; }

// A member that wins every argument at least as well, and one better.
overload function mixed(a: i32, b: i64): String { return "i32,i64"; }
overload function mixed(a: i64, b: i64): String { return "i64,i64"; }

// Non-generic beats generic.
overload function kind(x: i32): String { return "plain"; }
overload function kind<T>(x: T): String { return "generic"; }

// More specialized generics beat less specialized ones.
overload function shape<T>(x: T): String { return "T"; }
overload function shape<T>(x: Box<T>): String { return "Box<T>"; }
overload function shape<T>(x: Array<T>): String { return "Array<T>"; }
overload function pair<A, B>(x: Pair<A, B>): String { return "Pair<A, B>"; }
overload function pair<T>(x: Pair<T, T>): String { return "Pair<T, T>"; }

// More trait bounds beat fewer.
overload function bound<T>(x: T): String { return "T"; }
overload function bound<T: Shape>(x: T): String { return "T: Shape"; }
overload function more<T: Shape>(x: T): String { return "Shape"; }
overload function more<T: Shape & Named>(x: T): String { return "Shape & Named"; }

// The exact generic beats boxing into a trait value.
overload function area(s: Shape): String { return "boxed"; }
overload function area<T: Shape>(s: T): String { return "generic"; }

// Defaults in a set.
overload function greet(name: String, times: i32 = 1): String {
  let text = "";
  let count = 0;
  while (count < times) {
    text = `${text}${name}!`;
    count = count + 1;
  }
  return text;
}
overload function greet(code: i32): String { return `code ${code}`; }

// Closures rank by shape: parameter count, then annotated types.
overload function apply(f: (x: i32) => i32): String { return "one"; }
overload function apply(f: (x: i32, y: i32) => i32): String { return "two"; }
overload function each(f: (x: i32) => i32): String { return "i32"; }
overload function each(f: (x: String) => i32): String { return "String"; }

// A bare `Option.none` fits only an Option parameter, so with T = Option<String>
// no closure member can take it.
overload function make<T>(value: T): String { return "value"; }
overload function make<T>(compute: () => T): String { return "compute"; }
overload function seed<T>(value: T): String { return "value"; }
overload function seed<T>(compute: () => T): String { return "compute"; }
overload function seed<T>(compute: (in previous: Option<T>) => T): String { return "previous"; }
overload function pick(value: i32): String { return "i32"; }
overload function pick(value: Option<i32>): String { return "option"; }

// Effects follow the chosen member.
overload function parse(text: String): i32 throws String {
  if (text == "bad") throw "bad input";
  return i32(text.byteLength);
}
overload function parse(code: i32): i32 throws String { return code * 2; }
overload async function fetch(id: i32): String { return `id ${id}`; }
overload async function fetch(name: String): String { return `name ${name}`; }

// Members call each other, and one may be recursive.
overload function count(x: i32): i32 { return x <= 0 ? 0 : 1 + count(x - 1); }
overload function count(x: String): i32 { return count(i32(x.byteLength)); }

// `@if` alternatives with different parameter types form a set.
@if(target.macos || !target.macos)
overload function host(x: i32): String { return "int host"; }
@if(target.macos || !target.macos)
overload function host(x: String): String { return "text host"; }

function parsed(): i32 throws String {
  return try parse("abcd") + try parse(21);
}

async function main(): i32 {
  const a = width(3);
  const b = width(2.5);
  const c = small(3);
  const byte: u8 = 3;
  const d = small(byte);
  const e = mixed(1, 2);
  console.log(`${a} ${b} ${c} ${d} ${e}`);

  const f = kind(3);
  const g = kind("s");
  const h = shape(Box<i32>({ value: 1 }));
  let numbers = Array<i32>();
  numbers.push(1);
  numbers.push(2);
  const i = shape(numbers);
  const j = shape(true);
  const k = pair(Pair<i32, i32>({ first: 1, second: 2 }));
  const l = pair(Pair<i32, String>({ first: 1, second: "x" }));
  console.log(`${f} ${g} ${h} ${i} ${j} ${k} ${l}`);

  const circle = Circle({ r: 2 });
  const m = bound(circle);
  const n = bound(4);
  const o = more(circle);
  const p = area(circle);
  console.log(`${m} ${n} ${o} ${p}`);

  const q = greet("hi");
  const r = greet("yo", 2);
  const s = greet(7);
  const t = apply((x) => x + 1);
  const u = apply((x, y) => x + y);
  const v = each((x: String) => 1);
  console.log(`${q} ${r} ${s} ${t} ${u} ${v}`);
  console.log(`${make<Option<String>>(Option.none)} ${seed<Option<String>>(Option.none)} ${pick(Option.none)} ${seed(() => 1)}`);

  const both = attempt parsed();
  const w = match (both) {
    success(value) => `${value}`;
    failure(error) => error;
  };
  const bad = attempt parse("bad");
  const badText = match (bad) {
    success(value) => `${value}`;
    failure(error) => error;
  };
  const fetchedId = await fetch(7);
  const fetchedName = await fetch("z");
  const counted = count("abc");
  const nested = count(count(2));
  const hostInt = host(1);
  const hostText = host("x");
  console.log(`${w} ${badText} ${fetchedId} ${fetchedName} ${counted} ${nested} ${hostInt} ${hostText}`);

  // An imported set, through a re-export too, with a default and a generic
  // member instantiated from here.
  const imported = show(3);
  const importedText = show("x");
  const importedFloat = again(2.5);
  const importedDigits = again(2.5, 4);
  let extra = Array<i32>();
  extra.push(5);
  const importedArray = again(extra);
  const flag = showFlag(true);
  console.log(`${imported} ${importedText} ${importedFloat} ${importedDigits} ${importedArray} ${flag}`);

  // Inside generic code a call's member is chosen once, for every instance.
  const signal = Signal<i32>({ value: 7 });
  const unchanged = same(signal);
  const square = Square({ side: 3 });
  console.log(`${same(5)} ${unchanged.value} ${tag(7)} ${tag(signal)} ${measured(square)} ${unbounded(square)}`);
  const holder = Holder<Signal<i32>>({ value: signal });
  console.log(`${holder.describe()} ${holder.against(signal)} ${viaClosure(signal)} ${deep(5)} ${shallow(5)}`);

  // Read as values, members keep their effects, which the function type spells.
  const parseCode: (code: i32) => i32 throws String = parse;
  const fetchName: async (name: String) => String = fetch;
  const parsedCode = attempt parseCode(4);
  const parsedText = match (parsedCode) {
    success(value) => `${value}`;
    failure(error) => error;
  };
  const fetchedValue = await fetchName("value");
  console.log(`${parsedText} ${fetchedValue}`);
  runValues();
  runQualified();
  console.log(`${runOnMain()}`);
  return 0;
}
