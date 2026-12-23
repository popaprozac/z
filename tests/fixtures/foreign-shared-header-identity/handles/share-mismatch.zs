import console from "std/console";
import a from "./a.h";
import c from "./c.h";

// c.h.zd takes a reference with another function, so its ZObject is another
// type.
function main(): i32 {
  const one = a.a_make(1);
  console.log(`${c.c_value(in one)}`);
  return 0;
}
