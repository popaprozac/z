import a from "./a.h";
import c from "./c.h";

// c.h.zd takes a reference with another function, so its ZObject is another
// type: c.c_value(in one) borrows one for the call, but nothing stores it as
// a c.ZObject.
function main(): i32 {
  const one = a.a_make(1);
  let items = Array<c.ZObject>();
  items.push(one);
  return c.c_value(in one);
}
