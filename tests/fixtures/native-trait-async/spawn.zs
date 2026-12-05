import console from "std/console";
import { Source } from "./source.zs";
import { Disk } from "./impls.zs";

// `task` through a trait value: the child is the implementor's frame.
async function main(): i32 {
  let source: Source = new Disk(0);
  const child = task source.check(9);
  const outcome = attempt await child;
  const value = match (outcome) {
    success(checked) => checked;
    failure(_) => -1;
  };
  console.log(`${value}`);
  return 0;
}
