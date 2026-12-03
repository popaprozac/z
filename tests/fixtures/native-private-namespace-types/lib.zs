struct Hidden {
  value: i32;
  label: String;
  function doubled(): i32 { return this.value * 2; }
}
enum Mode { slow, fast }
trait Scored { function score(): i32; }
export struct Mark implements Scored {
  points: i32;
  function score(): i32 { return this.points + 1; }
}
export function make(value: i32): Hidden { return Hidden({ value, label: `h${value}` }); }
export function read(in hidden: Hidden): i32 { return hidden.value; }
export function mode(fast: boolean): Mode { if (fast) return Mode.fast; return Mode.slow; }
export function rank(mode: Mode): i32 { return match (mode) { slow => 1; fast => 2; }; }
export function best<T: Scored>(in left: T, in right: T): i32 {
  if (left.score() > right.score()) return left.score();
  return right.score();
}
export function wrap(value: i32): Option<Hidden> {
  if (value > 0) return Option.some(Hidden({ value, label: "w" }));
  return Option<Hidden>.none;
}
