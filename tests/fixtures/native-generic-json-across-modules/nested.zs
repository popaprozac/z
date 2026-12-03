// The other module's own generic struct as the type argument
// (`Wire<Wire<i32>>` in the module that declares both).
import console from "std/console";
import lib from "./lib.zs";

function main(): i32 {
  const nested = lib.encode<lib.Wire<i32>>(lib.Wire<i32>({ value: 7 }));
  console.log(nested);
  const twice = lib.encode<Option<lib.Wire<String>>>(Option.some(lib.Wire<String>({ value: "s" })));
  console.log(twice);
  return 0;
}
