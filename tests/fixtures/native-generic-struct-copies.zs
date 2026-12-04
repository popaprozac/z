import console from "std/console";
import json from "std/json";

struct Wire<T> {
  value: T;
}

function viaCopy<T>(in text: String): T throws json.JsonError {
  const wire = try json.decode<Wire<T>>(in text);
  const whole = copy wire;
  return copy whole.value;
}

function main(): i32 {
  const numberText = `{"value":3}`;
  const stringText = `{"value":"hi"}`;
  const n = attempt viaCopy<i32>(in numberText);
  const s = attempt viaCopy<String>(in stringText);
  match (n) {
    success(value) => console.log(`n ${value}`);
    failure(_) => console.log("n failed");
  }
  match (s) {
    success(value) => console.log(`s ${value}`);
    failure(_) => console.log("s failed");
  }
  let list = Array<String>();
  list.push("a");
  list.push("b");
  const names = Wire<Array<String>>({ value: move list });
  let other = copy names;
  other.value.push("c");
  console.log(`${names.value.length} ${other.value.length}`);
  return 0;
}
