// As qualified.zs, through a generic struct's method, a static generic
// method, and a generic function that relays to another module's private
// `Wire<T>`.
import console from "std/console";
import lib from "./lib.zs";
import { outer } from "./mid.zs";

struct Wire<T> {
  other: T;
}

function main(): i32 {
  const codec = lib.Codec<lib.Wire<i32>>({ count: 0 });
  const a = codec.encode(lib.Wire<i32>({ value: 1 }));
  const b = lib.Tools.pack<lib.Wire<i32>>(lib.Wire<i32>({ value: 2 }));
  const c = outer<lib.Wire<i32>>(lib.Wire<i32>({ value: 3 }));
  const d = outer<Wire<i32>>(Wire<i32>({ other: 4 }));
  console.log(a);
  console.log(b);
  console.log(c);
  console.log(d);
  return 0;
}
