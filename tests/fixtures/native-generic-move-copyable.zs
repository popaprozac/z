// `move` in a generic body of a value whose type is built from a type
// parameter: a move where the instance's type owns storage, a plain copy where
// it is copyable.
import console from "std/console";

struct Named {
  name: String;
}

struct Box<T> {
  item: T;
}

class Slot<T> {
  item: Option<T>;

  function put(inout this, value: T): void {
    this.item = Option<T>.some(move value);
  }
}

function handOver<T>(value: T): T {
  return move value;
}

function boxed<T>(value: T): Box<T> {
  return Box<T>({ item: move value });
}

function maybe<T>(value: Option<T>): Option<T> {
  return move value;
}

function reboxed<T>(value: Box<T>): Box<T> {
  return move value;
}

function respread<T>(value: Box<T>): Box<T> {
  return Box<T>({ move ...value });
}

function listed<T>(values: Array<T>): Array<T> {
  return move values;
}

function first<T>(in values: Array<T>): T {
  return copy values[0];
}

function orElse<T>(in value: Option<T>, fallback: T): T {
  match (in value) {
    some(item) => return copy item;
    none => return move fallback;
  }
}

function main(): i32 {
  const name = handOver<String>("text");
  const count = handOver<usize>(3);
  const named = handOver<Named>(Named({ name: "named" }));
  const box = boxed<usize>(7);
  const text = boxed<String>("boxed");
  const slot = new Slot<i64>({ item: Option<i64>.none });
  slot.put(9);
  let number: i64 = 0;
  match (in slot.item) {
    some(value) => number = value;
    none => {}
  }
  const labels = new Slot<String>({ item: Option<String>.none });
  labels.put("slotted");
  let label = "";
  match (in labels.item) {
    some(value) => label = copy value;
    none => {}
  }
  console.log(`${name} ${count} ${named.name} ${box.item} ${text.item} ${number} ${label}`);
  const someCount = maybe<usize>(Option<usize>.some(4));
  const someText = maybe<String>(Option<String>.some("maybe"));
  const countBox = reboxed<usize>(Box<usize>({ item: 5 }));
  const textBox = reboxed<String>(Box<String>({ item: "reboxed" }));
  const spreadCount = respread<usize>(Box<usize>({ item: 6 }));
  const spreadText = respread<String>(Box<String>({ item: "respread" }));
  let countValues = Array<usize>();
  countValues.push(8);
  const counts = listed<usize>(move countValues);
  let textValues = Array<String>();
  textValues.push("listed");
  const texts = listed<String>(move textValues);
  console.log(`${orElse<usize>(in someCount, 0)} ${orElse<String>(in someText, "")} ${countBox.item} ${textBox.item} ${spreadCount.item} ${spreadText.item} ${first<usize>(in counts)} ${first<String>(in texts)}`);
  return 0;
}
