// A generic trait whose requirement takes a closure, named only at one
// instance in a signature.
export trait Chooser<T> {
  function choose(done: (answer: T) => void): void;
}

export struct Count {
  value: i32;
}

export function measure(in chooser: Chooser<i64>): i32 {
  return 1;
}
