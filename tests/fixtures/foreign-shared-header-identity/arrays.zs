import console from "std/console";
import a from "./a.h";
import b from "./b.h";

overload function measure(point: a.ZPoint): f64 {
  return b.b_sum(point);
}

overload function measure(count: i32): f64 {
  return 9.5;
}

function main(): i32 {
  let points = Array<a.ZPoint>();
  points.push(a.a_make());
  const listed: Array<b.ZPoint> = points;
  console.log(`${b.b_sum(listed[0])} ${measure(listed[0])} ${measure(1)}`);
  return 0;
}
