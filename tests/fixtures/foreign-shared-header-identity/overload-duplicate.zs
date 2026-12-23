import a from "./a.h";
import b from "./b.h";

// Both name the one C type, so no call could choose between them.
overload function measure(point: a.ZPoint): f64 {
  return b.b_sum(point);
}

overload function measure(point: b.ZPoint): f64 {
  return b.b_sum(point);
}

function main(): i32 {
  return 0;
}
