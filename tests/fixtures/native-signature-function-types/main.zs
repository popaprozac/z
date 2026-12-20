// Imports only the struct from a module whose traits and constructor take
// and return closures.
import console from "std/console";
import { Size } from "./shapes.zs";

function main(): i32 {
  const size = Size({ width: 3 });
  console.log(`width ${size.width}`);
  return 0;
}
