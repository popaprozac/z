// A generic aggregate whose fields name its type argument inside other
// types: an Array, an Option, and a function type.
export struct Holder<T> {
  values: Array<T>;
  first: Option<T>;
  same: (in previous: T, in next: T) => boolean;
}
