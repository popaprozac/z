// Closures over Objective-C bindings. One that `instanceof` narrowed is read
// as the proved class through the capture, and a captured `let` the closure
// assigns is a strong slot. The counts are the tracked objects alive; the
// header aborts at exit if any is left.
import native from "native-objc-closure-captures.h";
import objc from "std/objc";
import console from "std/console";

function named(length: i32): native.ZNamed {
  const value = native.ZNamed.alloc().init();
  value.length = length;
  return value;
}

function expression(in value: native.ZShape): i32 {
  if (value instanceof native.ZNamed) {
    const measure = (): i32 => i32(value.length);
    return measure();
  }
  return -1;
}

function block(in value: native.ZShape): i32 {
  if (value instanceof native.ZNamed) {
    const measure = (): i32 => {
      const length = i32(value.length);
      return length + 1;
    };
    return measure();
  }
  return -1;
}

function local(in source: native.ZShape): i32 {
  const value: native.ZShape = source;
  if (!(value instanceof native.ZNamed)) return -1;
  const measure = (): i32 => i32(value.length) + 2;
  return measure();
}

function inside(in value: native.ZShape): i32 {
  const measure = (): i32 => value instanceof native.ZNamed ? i32(value.length) + 3 : -1;
  return measure();
}

function moved(value: native.ZShape): i32 {
  if (value instanceof native.ZNamed) {
    const measure = move (): i32 => i32(value.length) + 4;
    return measure();
  }
  return -1;
}

function nested(in value: native.ZShape): i32 {
  if (value instanceof native.ZNamed) {
    const outer = (): i32 => {
      const inner = (): i32 => i32(value.length) + 5;
      return inner();
    };
    return outer();
  }
  return -1;
}

function parameter(in source: native.ZShape): i32 {
  const outer = (value: native.ZShape): i32 => {
    if (value instanceof native.ZNamed) {
      const inner = (): i32 => i32(value.length) + 6;
      return inner();
    }
    return -1;
  };
  return outer(source);
}

function pooled(in source: native.ZShape): i32 {
  const value: native.ZShape = source;
  if (value instanceof native.ZNamed) {
    return objc.pool((): i32 => {
      return i32(value.length) + 7;
    });
  }
  return -1;
}

function replaced(in first: native.ZNamed, in second: native.ZNamed): i32 {
  let current: native.ZNamed = first;
  const replace = (): void => {
    current = second;
  };
  replace();
  return i32(current.length);
}

function narrowedAssign(in first: native.ZShape, in second: native.ZNamed): i32 {
  let current: native.ZShape = first;
  if (current instanceof native.ZNamed) {
    const before = i32(current.length);
    const replace = (): void => {
      current = second;
    };
    replace();
    return before * 10 + i32(second.length);
  }
  return -1;
}

function nullable(in next: native.ZNamed): i32 {
  let current: native.ZNamed | null = null;
  const set = (): void => {
    current = next;
  };
  set();
  if (current != null) return i32(current.length);
  return -1;
}

function erased(in first: native.ZNamed, in second: native.ZNamed): i32 {
  let current: objc.Object = first;
  const replace = (): void => {
    current = second;
  };
  replace();
  if (current instanceof native.ZNamed) return i32(current.length);
  return -1;
}

function run(in operation: () => void): void {
  operation();
  operation();
}

function renewed(): i32 {
  let current = named(1);
  let calls: i32 = 0;
  run((): void => {
    calls = calls + 1;
    current = named(calls + 7);
  });
  return i32(current.length) * 10 + native.z_capture_count();
}

function main(): i32 {
  native.z_capture_watch();
  const five = named(5);
  const seven = named(7);
  const plain = native.ZShape.alloc().init();
  console.log(expression(five), block(five), local(five), inside(five), moved(five), nested(five), parameter(five), pooled(five));
  console.log(expression(plain), block(plain), local(plain), inside(plain), moved(plain), nested(plain), parameter(plain), pooled(plain));
  console.log(replaced(five, seven), narrowedAssign(five, seven), narrowedAssign(plain, seven), nullable(five), erased(five, seven));
  console.log(renewed(), native.z_capture_count());
  return 0;
}
