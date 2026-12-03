import console from "std/console";
import lib from "./lib.zs";
import { Mark, best, make, read } from "./lib.zs";
function main(): i32 {
  const hidden = lib.make(4);
  const other = make(5);
  console.log(lib.read(hidden), read(other), hidden.value, other.doubled(), hidden.label);
  console.log(lib.rank(lib.mode(true)), lib.rank(lib.mode(false)));
  const low = Mark({ points: 1 });
  const high = lib.Mark({ points: 6 });
  console.log(best(low, high), lib.best(high, low));
  match (lib.wrap(3)) {
    some(found) => console.log(found.value, lib.read(found));
    none => console.log("none");
  }
  match (lib.wrap(0)) {
    some(found) => console.log(found.value);
    none => console.log("none");
  }
  return 0;
}
