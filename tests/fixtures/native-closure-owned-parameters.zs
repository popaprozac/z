// An expression-bodied closure owns its by-value parameters, as a block body
// does: one the body only reads is destroyed after the body, and one it moves
// on (into a call, a returned value, or the arm a conditional selects) is not.
import console from "std/console";

struct Box {
  text: String;
}

function make(count: i32): String {
  return `abc${count}`;
}

function consume(text: String): i32 {
  return i32(text.byteLength);
}

function apply(f: (text: String) => i32, text: String): i32 {
  return f(text);
}

function main(): i32 {
  const check = (text: String): boolean => text.byteLength == 4;
  const keep = (text: String): String => text;
  const maybe = (text: String, flag: boolean): i32 => flag ? consume(text) : 0;
  const either = (text: String, flag: boolean): String => flag ? text : "none";
  const boxed = (text: String): Box => Box({ text });
  const copied = (text: String): String => copy text;
  const twice = (left: String, right: String): i32 => consume(left) + i32(right.byteLength);
  const suffix = make(0);
  const joined: (text: String) => i32 = move (text: String): i32 => i32(text.byteLength + suffix.byteLength);
  const applied = apply((text: String): i32 => i32(text.byteLength), make(12));
  console.log(`${check(make(1))} ${keep(make(2))} ${maybe(make(3), true)} ${maybe(make(4), false)}`);
  const box = boxed(make(5));
  console.log(`${either(make(6), true)} ${either(make(7), false)} ${box.text} ${copied(make(8))}`);
  console.log(`${twice(make(9), make(10))} ${joined(make(11))} ${applied}`);
  return 0;
}
