import console from "std/console";
import { Options as Base, Pair } from "./options.zs";

// A struct built through a transparent alias and lent straight to an `in`
// parameter is a temporary the call holds, as when built by its own name.
export type Options = Base;
type Local = Options;
type Ints = Pair<i32>;

function critical(in options: Options): boolean {
  return options.critical;
}

function size(in options: Local): usize {
  return options.message.byteLength;
}

function sum(in pair: Pair<i32>): i32 {
  return pair.left + pair.right;
}

function main(): i32 {
  const a = critical(Options({ message: "Hi", critical: true }));
  const b = size(Local({ message: `made ${a}` }));
  const c = sum(Ints({ left: 2, right: 3 }));
  const d = critical(Base({ message: "base" }));
  console.log(`${a} ${b} ${c} ${d}`);
  return 0;
}
