import console from "std/console";
import { Runtime, Holder, measure } from "./a.zs";
import { Node } from "./b.zs";

// A generic body is lowered once per instance, after its module: it still
// names the module's own private types.
export function main(): i32 {
  let runtime = new Runtime();
  const first = runtime.runTracked<i32>(runtime.fresh(3), () => 5);
  const second = runtime.runTracked<String>(runtime.fresh(4), () => "ab");
  const node = new Node(6);
  const passed = runtime.tracked<i32>(6);
  const flag = runtime.tracked<boolean>(true);
  const text = runtime.tracked<String>("xyz");
  let holder = new Holder<i32>(9);
  const swapped = holder.swap<String>("q");
  const named = new Holder<String>("hold");
  console.log(`${first} ${second} ${passed} ${flag} ${text} ${runtime.seen()} ${node.size()}`);
  console.log(`${holder.weigh()} ${holder.peek()} ${swapped} ${named.weigh()} ${named.peek()} ${measure<f64>(1.5)} ${measure<i32>(1)}`);
  return 0;
}
