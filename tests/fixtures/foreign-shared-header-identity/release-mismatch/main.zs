import console from "std/console";
import a from "./res-a.h";
import b from "./res-b.h";

// Each import gives ZRes its own release, so the two are different types.
function main(): i32 {
  const res = a.a_make();
  console.log(`${b.b_id(in res)}`);
  return 0;
}
