// Raw native source is an explicit last-resort boundary. Prefer a header import
// plus an adjacent .zd contract whenever the API can be described safely.

@raw(c)
function add(left: i32, right: i32): i32 {
  return left + right;
}

@raw(c)
function accumulate(in left: i32, inout right: i32, out output: i32): i32 {
  *right += *left;
  *output = *right;
  return *output;
}

@raw(c)
function labelStatus(label: cstring): i32 {
  return label[0] == 'r' ? 0 : 1;
}

function main(): i32 {
  const left: i32 = 20;
  let right: i32 = 2;
  let output: i32;

  const observed = accumulate(in left, inout right, out output);
  const label: cstring = "raw";

  return add(observed, 20) - 42 + labelStatus(label);
}
