import console from "std/console";

// A `return` in a closure written in a constructor leaves the closure, not the
// constructor: a block-bodied closure stored in a field, one with an early
// return, and one the constructor calls itself.
class Button {
  onPress: (value: i32) => i32;
  clamp: (value: i32) => i32;
  start: i32;

  constructor(offset: i32, limit: i32) {
    this.onPress = move (value: i32): i32 => {
      const shifted = value + offset;
      return shifted;
    };
    this.clamp = move (value: i32): i32 => {
      if (value > limit) return limit;
      return value;
    };
    const first = (value: i32): i32 => {
      return value * 2;
    };
    this.start = first(offset);
  }
}

function main(): i32 {
  const button = new Button(2, 10);
  console.log(`pressed ${button.onPress(40)}`);
  console.log(`clamped ${button.clamp(40)} ${button.clamp(7)}`);
  console.log(`start ${button.start}`);
  return 0;
}
