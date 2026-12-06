export struct Pair<T> {
  left: T;
  right: T;
}
export type Names = Pair<String>;
export struct Wrap<T> {
  inner: Pair<T>;
  count: i32;
}
