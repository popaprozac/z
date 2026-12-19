import { Holder } from "./cells.zs";

// Generic functions whose instances are lowered here for a caller's type
// this module cannot name.
export function hold<T>(values: Array<T>, same: (in previous: T, in next: T) => boolean): Holder<T> {
  const first = values.length > 0 ? Option.some(copy values[0]) : Option<T>.none;
  return Holder<T>({ values: values, first: first, same: same });
}

export function count<T>(in values: Array<T>): usize {
  return values.length;
}
