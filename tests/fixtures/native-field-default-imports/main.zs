import console from "std/console";
import { Options } from "./lib.zs";

function main(): i32 {
  const options = Options();
  const custom = Options({ retries: 9 });
  console.log(`${options.scheduler.ticks} ${options.retries} ${options.label} ${custom.retries} ${custom.label}`);
  return 0;
}
