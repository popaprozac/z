// Objective-C objects captured by `Mutex.withLock` and `objc.pool` callbacks:
// a narrowed local, a plain local, and an `in` parameter of the enclosing
// function. The last number counts the tracked objects alive.
import native from "native-objc-closure-captures.h";
import objc from "std/objc";
import console from "std/console";
import { Mutex } from "std/sync";

function named(length: i32): native.ZNamed {
  const value = native.ZNamed.alloc().init();
  value.length = length;
  return value;
}

function narrowedLocal(in source: native.ZShape): i32 {
  if (source instanceof native.ZNamed) {
    const value: native.ZNamed = source;
    const total = Mutex<i32>(2);
    return total.withLock((in state): i32 => state + i32(value.length));
  }
  return -1;
}

function lockedParameter(in value: native.ZNamed): i32 {
  const total = Mutex<i32>(1);
  return total.withLock((in state): i32 => state + i32(value.length));
}

function pooledParameter(in value: native.ZNamed): i32 {
  return objc.pool((): i32 => {
    return i32(value.length);
  });
}

function main(): i32 {
  native.z_capture_watch();
  const five = named(5);
  const plain = native.ZShape.alloc().init();
  console.log(narrowedLocal(five), narrowedLocal(plain), lockedParameter(five), pooledParameter(five));
  const value = named(3);
  let other = named(4);
  const total = Mutex<i32>(10);
  const first = total.withLock((inout state): i32 => {
    state = state + i32(value.length);
    return state;
  });
  other = named(6);
  const second = total.withLock((in state): i32 => state + i32(value.length) + i32(other.length));
  console.log(first, second, native.z_capture_count());
  return 0;
}
