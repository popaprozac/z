import console from "std/console";

// None of these declarations is used. Each nests a function type inside an
// optional, an Array, a class field, or another function type, and native
// emission still defines every C type those wrappers name.
struct Entry {
  title: String;
  enabled?: () => boolean;
}

struct Handlers {
  runs: Array<() => i32>;
  nested: () => Array<() => i32>;
  each: (items: Array<(value: i32) => i32>) => void;
}

class Holder {
  runs: Array<() => i32>;
}

function keep(in runs: Array<() => i32>): usize {
  return runs.length;
}

function make(): Array<() => i32> {
  return Array<() => i32>();
}

struct Plain {
  name: String;
}

function main(): i32 {
  const value = Plain({ name: "plain" });
  console.log(value.name);
  return 0;
}
