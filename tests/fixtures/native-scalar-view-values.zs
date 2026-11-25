import console from "std/console";
import { Map } from "std/collections";

// A view of a number or boolean in a value context is the value it looks
// at: an operand, a condition, a template part, or a binding with an owned
// type annotation loads it. The views here are payloads of borrowed lookups
// and projections of elements and fields.

struct Reading { level: i32; ratio: f64; ok: boolean; }

struct Meter {
  count: i32;
  readings: Array<Reading>;

  function summary(): i32 {
    const held = view this.count;
    const doubled = held * 2;
    console.log(`held ${held} doubled ${doubled}`);
    return doubled + held;
  }
}

function describe(in values: Array<i32>, in flags: Array<boolean>, in ratios: Array<f64>): i32 {
  const first = view values[0];
  const last = view values[values.length - 1];
  const sum = first + last;
  const product = first * last - 1;
  const negative = -first;
  const bigger = last > first;
  const same = first == last;
  const flag = view flags[0];
  const inverted = !flag;
  const ratio = view ratios[0];
  const scaled = ratio * 2.0;
  const copied: i32 = last;
  let chosen = 0;
  if (flag) { chosen = 1; }
  if (first < last && !inverted) { chosen = chosen + 10; }
  console.log(`first ${first} last ${last} sum ${sum} product ${product} negative ${negative}`);
  console.log(`bigger ${bigger} same ${same} flag ${flag} inverted ${inverted} ratio ${ratio} scaled ${scaled}`);
  console.log(`copied ${copied} chosen ${chosen}`);
  return sum + copied;
}

function lookups(): i32 {
  let ratios = Map<String, f64>();
  ratios.set("half", 0.5);
  let switches = Map<String, boolean>();
  switches.set("on", true);
  let sizes = Map<String, usize>();
  sizes.set("big", 40);
  const ratio = ratios.get("half");
  const enabled = switches.get("on");
  const size = sizes.get("big");
  let total = 0;
  match (in ratio) {
    some(value) => {
      const twice = value * 2.0;
      console.log(`ratio ${value} twice ${twice}`);
      if (value < 1.0) { total = total + 1; }
    }
    none => {}
  }
  match (in enabled) {
    some(value) => {
      if (value) { total = total + 10; }
      if (!value) { total = total + 100; }
      console.log(`on ${value}`);
    }
    none => {}
  }
  match (in size) {
    some(value) => {
      const more = value + 2;
      const kept: usize = value;
      console.log(`size ${value} more ${more} kept ${kept}`);
      total = total + i32(more);
    }
    none => {}
  }
  return total;
}

struct Pair { left: i32; right: i32; }

// Other value contexts: a returned value, an element pushed or stored in a
// collection, a field, an assignment, and a loop condition.
function firstOf(in values: Array<i32>): i32 {
  const first = view values[0];
  return first;
}

function collect(in values: Array<i32>): i32 {
  const first = view values[0];
  const last = view values[values.length - 1];
  let items = Array<i32>();
  items.push(first);
  items.push(last);
  let total = 0;
  total = first;
  total = total + last;
  const pair = Pair({ left: first, right: last });
  let sizes = Map<String, i32>();
  sizes.set("first", first);
  const stored = sizes.get("first");
  const back = match (in stored) {
    some(value) => value + pair.right;
    none => 0;
  };
  let index = 0;
  while (index < first) {
    index = index + 1;
  }
  console.log(`items ${items.length} total ${total} pair ${pair.left} ${pair.right} back ${back} index ${index}`);
  return total;
}

// Logical operators and conditions read a view of a boolean.
function logic(in flags: Array<boolean>, in values: Array<i32>): i32 {
  const first = view flags[0];
  const second = view flags[1];
  const size = view values[0];
  const both = first && second;
  const either = first || second;
  const mixed = second || size > 2;
  let total = 0;
  total = total + size;
  if (either) { total = total + 10; }
  if (first && !second) { total = total + 100; }
  while (second) { break; }
  console.log(`both ${both} either ${either} mixed ${mixed} total ${total}`);
  return total;
}

function main(): i32 {
  let values = Array<i32>();
  values.push(3);
  values.push(5);
  values.push(8);
  let flags = Array<boolean>();
  flags.push(true);
  let ratios = Array<f64>();
  ratios.push(1.5);
  const described = describe(values, flags, ratios);
  console.log(`described ${described}`);
  const meter = Meter({ count: 7, readings: Array<Reading>() });
  const summary = meter.summary();
  console.log(`summary ${summary}`);
  const looked = lookups();
  console.log(`lookups ${looked}`);
  const head = firstOf(values);
  const collected = collect(values);
  console.log(`first ${head} collected ${collected}`);
  let switches = Array<boolean>();
  switches.push(true);
  switches.push(false);
  const decided = logic(switches, values);
  console.log(`logic ${decided}`);
  return 0;
}
