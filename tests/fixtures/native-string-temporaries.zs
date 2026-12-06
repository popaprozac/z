// A String a call or a template made, compared with == or !=, or read
// with byteAt, copyBytes, byteLength, or isEmpty where it stands: each is
// held for its statement and destroyed after it. One a template part makes
// is freed by the template once written. A conditional with such an arm is
// treated the same way, and a local arm moves into it.
import console from "std/console";

function made(count: i32): String {
  return `ab${count}`;
}

function main(): i32 {
  let hits: i32 = 0;
  if (made(3) == "ab3") hits = hits + 1;
  if (`ab${4}` == made(4)) hits = hits + 10;
  if (made(5) != made(6)) hits = hits + 100;
  if (made(5).byteAt(2) == 53) hits = hits + 1000;
  if (made(7).byteLength == 3 && !made(8).isEmpty) hits = hits + 10000;
  const piece = made(9).copyBytes(0, 2);
  let count: i32 = 0;
  while (made(count) != "ab3") { count = count + 1; }
  const either = made(1) == "x" || made(2) == "ab2";
  const name = made(1);
  const viewed = view name;
  const same = viewed == made(1);
  console.log(`hits ${hits} ${piece} ${count} ${either} ${same}`);
  const local = made(2);
  const parts = `${made(1)}-${`<${made(2)}>`}-${copy local}`;
  const flag = hits > 0;
  const moved = made(3);
  const chosen = `${flag ? made(4) : "none"} ${(flag ? made(5) : copy local).byteLength}`;
  const picked = (flag ? moved : made(6)) == "ab3";
  console.log(`${parts} ${chosen} ${picked} ${local}`);
  return 0;
}
