// A trait another module implements and holds as values.
export struct Frame {
  log: String;
}

export trait View {
  function measure(width: f64): f64;
  function render(inout frame: Frame): void;
}

export function totalWidth(in children: Array<View>, width: f64): f64 {
  let total = 0.0;
  for (const child of children) { total = total + child.measure(width); }
  return total;
}

// A generic trait: each instance, such as `Source<i32>`, is its own value type.
export trait Source<T> {
  function next(inout this): Option<T>;
}

export struct Repeat<T> implements Source<T> {
  value: T;
  left: i32;
  function next(inout this): Option<T> {
    if (this.left == 0) return Option<T>.none;
    this.left = this.left - 1;
    return Option.some(copy this.value);
  }
}

export function drain(inout source: Source<i32>): i32 {
  let total = 0;
  let going = true;
  while (going) {
    match (source.next()) {
      some(value) => total = total + value;
      none => going = false;
    }
  }
  return total;
}
