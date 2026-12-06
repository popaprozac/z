import console from "std/console";
import { Pair, Names, Wrap } from "./lib.zs";
// Fields read and written through an alias of a generic struct take the
// alias target's type arguments, across modules and through alias chains.
type Ints = Pair<i32>;
type MoreInts = Ints;
type Wrapped = Wrap<f64>;
struct Holder {
  names: Names;
  ints: MoreInts;
}
function sum(in pair: MoreInts): i32 {
  return pair.left + pair.right;
}
function joined(in names: Names): String {
  return `${names.left}-${names.right}`;
}
function total(in wrapped: Wrapped): f64 {
  return wrapped.inner.left + wrapped.inner.right + f64(wrapped.count);
}
function main(): i32 {
  let ints: Ints = Ints({ left: 2, right: 3 });
  ints.left = ints.left * 10;
  const holder = Holder({ names: Names({ left: "a", right: "b" }), ints: MoreInts({ left: 4, right: 5 }) });
  const length = holder.names.left.byteLength + holder.names.right.byteLength;
  const wrapped = Wrapped({ inner: Pair<f64>({ left: 1.5, right: 2.5 }), count: 2 });
  console.log(`${sum(ints)} ${joined(holder.names)} ${length} ${holder.ints.right - holder.ints.left} ${total(wrapped)}`);
  return 0;
}
