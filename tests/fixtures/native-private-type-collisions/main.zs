import console from "std/console";
import { leftTotal } from "./left.zs";
import { rightTotal } from "./right.zs";

class Node {
  id: i32;
}

function main(): i32 {
  const own = new Node({ id: 5 });
  console.log(`${leftTotal()} ${rightTotal()} ${own.id}`);
  return 0;
}
