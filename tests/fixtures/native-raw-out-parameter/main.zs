import console from "std/console";

function step(in left: i32, inout right: i32, out output: i32): i32 = raw c {
  *right += *left;
  *output = *right * 2;
  return *output + 1;
}

function main(): i32 {
  const left: i32 = 20;
  let right: i32 = 2;
  let output: i32;
  const observed = step(in left, inout right, out output);
  console.log(`${observed} ${right} ${output}`);
  return 0;
}
