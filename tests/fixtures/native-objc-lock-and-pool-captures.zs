// Objective-C objects captured by `Mutex.withLock` and `objc.pool` callbacks:
// a narrowed local, a plain local, and an `in` parameter of the enclosing
// function. The last number counts the tracked objects alive. Then `this`
// captured by `objc.pool` callbacks: a struct's and a class's receiver.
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

struct Pooled {
  size: i32;

  function doubled(): i32 {
    return objc.pool((): i32 => {
      return this.size * 2;
    });
  }
}

class PooledLabel {
  text: String;

  function shout(): String {
    return objc.pool((): String => {
      return `${this.text}!`;
    });
  }
}

// The inner closure's own `size` is not the one the pool's body captures.
function nestedName(): i32 {
  const size = 4;
  return objc.pool((): i32 => {
    const inner = (): i32 => {
      const size = 9;
      return size;
    };
    return size + inner();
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
  const pooled = Pooled({ size: 3 });
  const label = new PooledLabel({ text: "c" });
  const shouted = label.shout();
  console.log(pooled.doubled(), shouted, nestedName());
  return 0;
}
