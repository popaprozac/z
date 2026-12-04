// A type argument names another module's generic struct (`lib.Wire<i32>`)
// while this module has a different `Wire<T>` of its own: the callee's body
// builds `Wire<lib.Wire<i32>>` in its own module.
import console from "std/console";
import json from "std/json";
import lib from "./lib.zs";

struct Wire<T> {
  other: T;
}

function main(): i32 {
  const mine = Wire<i32>({ other: 4 });
  const own = attempt json.encode(in mine);
  match (own) {
    success(text) => console.log(text);
    failure(error) => console.log(error.message);
  }
  const nested = lib.encode<lib.Wire<i32>>(lib.Wire<i32>({ value: 7 }));
  console.log(nested);
  return 0;
}
