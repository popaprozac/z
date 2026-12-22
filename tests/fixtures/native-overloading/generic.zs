// Overload sets called from generic code. A call's member is chosen once,
// when the generic body is checked with its type parameters opaque, and every
// instance of the body calls that member.

export struct Signal<T> { value: T; }

export trait Shape { function area(): i32; }
export struct Square implements Shape {
  side: i32;
  function area(): i32 { return this.side * this.side; }
}

export overload function read<T>(s: Signal<T>): T { return s.value; }
export overload function read<T>(value: T): T { return value; }

// An opaque T is not a Signal: read<T>(value: T), for every T.
export function show<T>(x: T): T { return read(x); }

overload function label<T>(s: Signal<T>): String { return "signal"; }
overload function label<T>(value: T): String { return "value"; }
overload function label(value: i32): String { return "i32"; }

// Every instance calls label<T>(value: T); a concrete argument still chooses
// as it does outside generic code.
export function tag<T>(x: T): String { return `${label(x)} ${label(3)}`; }

// T's bounds decide: a T bounded by Shape picks the Shape-bounded member.
overload function measure<T>(x: T): String { return "any"; }
overload function measure<T: Shape>(x: T): String { return `shape ${x.area()}`; }
export function measured<T: Shape>(x: T): String { return measure(x); }
export function unbounded<T>(x: T): String { return measure(x); }

// Methods of a generic type, one of them generic itself, and a closure.
export struct Holder<T> {
  value: T;
  function describe(): String { return label(this.value); }
  function against<U>(other: U): String { return `${label(this.value)}/${label(other)}`; }
}
export function viaClosure<T>(x: T): String {
  const describe = (value: T): String => label(value);
  return describe(x);
}

// A generic member calling its own set: its recursion stays in the generic
// member, though an i32 argument chooses depth(x: i32, n: i32) elsewhere.
overload function depth<T>(x: T, n: i32): i32 { return n <= 0 ? 0 : 1 + depth(x, n - 1); }
overload function depth(x: i32, n: i32): i32 { return 100; }
export function deep<T>(x: T): i32 { return depth(x, 3); }
export function shallow(x: i32): i32 { return depth(x, 3); }
