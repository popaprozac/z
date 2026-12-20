// Imports only the struct from a module whose generic trait takes a closure.
// Stage 0 has no generic trait values.
import console from "std/console";
import { Count } from "./choosers.zs";

function main(): i32 {
  const count = Count({ value: 4 });
  console.log(`count ${count.value}`);
  return 0;
}
