// Leaves out optional fields of generic instances it does not name itself:
// each is none, as if written `Option.none` in lib.zs.
import console from "std/console";
import { Opts, describe } from "./lib.zs";
import { Cell } from "./lib.zs";

function main(): i32 {
  const bare = Opts({ name: "a" });
  const text1 = describe(bare);
  console.log(text1);
  const some = Opts({ name: "b", label: new Cell<String>({ value: "hi" }) });
  const text2 = describe(some);
  console.log(text2);
  let later = Opts({ name: "c" });
  later.flag = Option.some(new Cell<boolean>({ value: true }));
  const text3 = describe(later);
  console.log(text3);
  const moved = move later;
  const text4 = describe(moved);
  console.log(text4);
  return 0;
}
