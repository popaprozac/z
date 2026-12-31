// Loops in a program that has a C++ header: over a list written in the loop's
// head, whose values are made once and released after the last pass, and over
// values that only move, which a pass reads where the list has them.
import console from "std/console";
import { Map } from "std/collections";
import { Generator } from "std/iteration";
import { delay } from "std/time";
import native from "move-only.hpp";

struct Kept {
  value: native.zcpp.UniqueValue;
  label: String;
}

class Noted {
  label: String;
  deinit { console.log(`gone ${this.label}`); }
}

function kept(number: i32): Kept {
  return Kept({ value: native.zcpp.UniqueValue(number), label: `kept with a longer label ${number}` });
}

function said(number: i32): i32 {
  console.log(`said ${number}`);
  return number;
}

function text(number: i32): String {
  return `a text long enough for the heap ${number}`;
}

function each(): Generator<String> {
  for (const line of [text(5), text(6)]) {
    yield copy line;
  }
}

function first(): i32 {
  for (const number of [said(1), said(2)]) {
    if (number == 1) return number;
  }
  return 0;
}

async function waited(): void {
  for (const line of [text(7), text(8)]) {
    await delay(1);
    console.log(line);
  }
}

function lists(): void {
  for (const number of [2, 9]) {
    const doubled = native.zcpp.UniqueValue(number * 2);
    console.log(`${doubled.value()}`);
  }
  for (const line of [text(1), text(2)]) {
    console.log(line);
  }
  for (const noted of [new Noted({ label: "one" }), new Noted({ label: "two" })]) {
    console.log(noted.label);
  }
  for (const line of each()) {
    console.log(line);
  }
}

function moved(): void {
  let all = Array<Kept>();
  all.push(kept(1));
  all.push(kept(2));
  for (const item of all) {
    console.log(`${item.label} ${item.value.value()}`);
  }
  for (const { value, label } of all) {
    console.log(`${label} ${value.value()}`);
  }
  let values = Array<native.zcpp.UniqueValue>();
  values.push(native.zcpp.UniqueValue(4));
  for (const value of values) {
    console.log(`${value.value()}`);
  }
  let named = Map<i32, Kept>();
  named.set(3, kept(3));
  for (const { key, value } of named) {
    console.log(`${key} ${value.label}`);
  }
}

async function main(): i32 {
  lists();
  console.log(`${first()}`);
  moved();
  await waited();
  console.log(`alive ${native.zcpp.unique_live()}`);
  return 0;
}
