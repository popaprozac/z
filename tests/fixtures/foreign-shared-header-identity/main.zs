import console from "std/console";
import a from "./a.h";
import b from "./b.h";

// Both headers include shared.h: a struct, a nested struct, and an enum made
// by one import pass to the other's functions as the same C type.
function main(): i32 {
  const point = a.a_make();
  const box = a.a_box();
  const mode = a.a_mode();
  console.log(`${b.b_sum(point)} ${b.b_area(box)} ${b.b_on(mode)}`);
  return 0;
}
