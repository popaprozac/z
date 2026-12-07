// objc.bind installs one adapter for a controller that implements both
// protocols and holds it, the owner, and the controller until the binding
// is released; the owner's weak properties then read nil.
import native from "native-objc-bind.h";
import console from "std/console";
import objc from "std/objc";

class Counter implements native.ZBindSource, native.ZBindDelegate {
  rows: i32;
  seen: i32;
  function count(): i32 as "count" { return this.rows; }
  function changed(inout this, value: i32): void as "changed:" { this.seen = value; }
}

function boundTotal(in owner: native.ZBindOwner, counter: Counter): i32 {
  const binding = objc.bind(owner, { source: counter, delegate: counter });
  owner.announce(7);
  return owner.total();
}

function main(): i32 {
  const owner = native.ZBindOwner.alloc().init();
  const counter = new Counter({ rows: 3, seen: 0 });
  const during = boundTotal(owner, counter);
  console.log(during, counter.seen, owner.total(), owner.bound());
  return 0;
}
