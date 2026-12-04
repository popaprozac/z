// A struct with optional fields of generic instances (a class and a struct)
// that a caller in another module leaves out.
export class Cell<T> {
  value: T;
}
export struct Pair<T> {
  left: T;
  right: T;
}
export struct Opts {
  name: String = "";
  flag?: Cell<boolean>;
  zoomed?: Cell<boolean>;
  label?: Cell<String>;
  pair?: Pair<i32>;
}
export function describe(in opts: Opts): String {
  const flag = match (opts.flag) {
    some(cell) => cell.value ? "on" : "off";
    none => "unset";
  };
  const label = match (opts.label) {
    some(cell) => copy cell.value;
    none => "none";
  };
  const pair = match (opts.pair) {
    some(value) => value.left + value.right;
    none => -1;
  };
  return `${opts.name} ${flag} ${label} ${pair}`;
}
