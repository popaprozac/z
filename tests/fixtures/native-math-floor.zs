import console from "std/console";
import math from "std/math";

function main(): i32 {
  const down = math.floor(2.7);
  const negative = math.floor(-2.2);
  const whole = math.floor(5.0);
  const small: f32 = 1.5;
  const smallDown = math.floor(small);
  const cut = math.trunc(-2.7);
  console.log(`${down} ${negative} ${whole} ${cut}`);
  const pixels = i32(math.floor(-0.5));
  const smallPixels = i32(smallDown);
  console.log(`${pixels} ${smallPixels}`);
  return 0;
}
