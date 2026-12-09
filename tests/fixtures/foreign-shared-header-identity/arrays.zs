import console from "std/console";
import a from "./a.h";
import b from "./b.h";

function main(): i32 {
  let points = Array<a.ZPoint>();
  points.push(a.a_make());
  const listed: Array<b.ZPoint> = points;
  console.log(`${b.b_sum(listed[0])}`);
  return 0;
}
