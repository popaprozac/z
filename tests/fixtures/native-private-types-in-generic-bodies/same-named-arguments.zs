import console from "std/console";
import { Runtime, Holder, measure } from "./a.zs";
import { Node, Kind, Mark } from "./b.zs";

// The type arguments are b.zs's Node, Kind, and Mark; the generic bodies in
// a.zs go on using a.zs's private types of the same names.
export function main(): i32 {
  let runtime = new Runtime();
  const node = new Node(6);
  const passed = runtime.tracked<Node>(node);
  const kind = runtime.tracked<Kind>(Kind.large);
  const mark = runtime.tracked<Mark>(Mark({ label: "xyz" }));
  let holder = new Holder<Node>(new Node(9));
  const swapped = holder.swap<Mark>(Mark({ label: "q" }));
  console.log(`${passed.size()} ${kind == Kind.large} ${mark.label} ${runtime.seen()}`);
  console.log(`${holder.weigh()} ${holder.peek()} ${swapped.label} ${measure<Node>(node)}`);
  return 0;
}
