import console from "std/console";
import math from "std/math";

// math.toF32 rounds an f64 to the nearest f32, where f32(x) stops the program
// on a value the f32 cannot hold exactly.
function rounded(value: f64): f32 {
  return math.toF32(value);
}

function main(): i32 {
  const tenth: f64 = 0.1;
  const near = math.toF32(tenth);
  const wide = f64(near);
  console.log(`${wide} ${wide == tenth} ${f64(math.toF32(tenth * 3.0))}`);
  const exact = math.toF32(1.5);
  console.log(`${f64(exact)} ${exact == f32(1.5)} ${f64(rounded(-2.0))} ${f64(math.toF32(16777217.0))}`);
  // Beyond the f32 range is an infinity, too small is zero, and NaN stays NaN.
  const huge: f64 = 1.0e39;
  const tiny: f64 = 1.0e-60;
  const zero: f64 = 0.0;
  const nan = math.toF32(zero / zero);
  console.log(`${f64(math.toF32(huge))} ${f64(math.toF32(-huge))} ${f64(math.toF32(tiny))} ${nan != nan}`);
  return 0;
}
