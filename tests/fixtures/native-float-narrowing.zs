import console from "std/console";

// f32(x) keeps an f64 value the narrower type holds exactly.
function narrow(value: f64): f32 {
  return f32(value);
}

function main(): i32 {
  const half: f64 = 1.5;
  const narrowed = f32(half);
  const whole = narrow(-2.0);
  const wide = f64(narrowed);
  console.log(`${i32(narrowed * 2)} ${i32(whole)} ${i32(wide * 4)}`);
  return 0;
}
