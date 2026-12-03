export function identity<U>(value: U): U {
  return value;
}

export function relay<V>(value: V): V {
  return identity(value);
}

export function count<U>(in values: Array<U>): usize {
  return values.length;
}

export class Counter {
  seen: i32;

  function keep<U>(inout this, value: U): U {
    this.seen = this.seen + 1;
    return value;
  }
}

export struct Holder<T> {
  held: T;

  function swap<U>(other: U): U {
    return other;
  }
}
