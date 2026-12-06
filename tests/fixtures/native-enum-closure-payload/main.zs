import console from "std/console";

class Sig<T> {
  value: T;
  constructor(value: T) { this.value = value; }
  function get(): T { return copy this.value; }
}

type TextFn = () => String;

enum TextProp { value String, signal Sig<String>, compute TextFn }

function read(in prop: TextProp): String {
  return match (in prop) { value(v) => copy v; signal(s) => s.get(); compute(f) => f(); };
}

struct Label { text: TextProp; }

// A closure literal written as an enum payload is built from the payload's
// function type, inline, in a field, with a block body, and in an Option.
function main(): i32 {
  const suffix = "-captured";
  const inline = TextProp.compute(move (): String => `closure${suffix}`);
  const label = Label({ text: TextProp.compute(move () => "field") });
  const block = TextProp.compute(move (): String => {
    const parts = "block";
    return `${parts}!`;
  });
  const maybe = Option<TextFn>.some(move () => "some");
  let picked = "none";
  match (in maybe) {
    some(f) => picked = f();
    none => {}
  }
  console.log(`${read(inline)} ${read(label.text)} ${read(block)} ${picked}`);
  return 0;
}
