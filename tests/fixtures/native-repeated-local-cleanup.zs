import console from "std/console";

// Sibling scopes and closures may each declare one name. Moving one of those
// locals away leaves the others to be released where their own scope ends.
class Held {
  readonly value: i32;

  constructor(value: i32) {
    this.value = value;
  }

  deinit {
    console.log(`released ${this.value}`);
  }
}

struct Box {
  held: Held;
  label: String;
}

struct Pair {
  left: Box;
  right: Box;
}

function box(value: i32): Box {
  return Box({ held: new Held(value), label: `box ${value}` });
}

function take(value: Box): void {
  console.log(`took ${value.label}`);
}

function call(work: (value: i32) => void, value: i32): void {
  work(value);
}

function blocks(): void {
  {
    const kept = box(1);
    console.log(kept.label);
  }
  {
    const kept = box(2);
    take(move kept);
  }
}

function patterns(): void {
  {
    const { left, right } = Pair({ left: box(3), right: box(4) });
    console.log(`${left.label} ${right.label}`);
  }
  {
    const { left, right } = Pair({ left: box(5), right: box(6) });
    take(move left);
    console.log(right.label);
  }
}

function closures(): void {
  const kept = box(7);
  call((value) => {
    const kept = box(value);
    take(move kept);
  }, 8);
  console.log(kept.label);
}

function main(): i32 {
  blocks();
  patterns();
  closures();
  return 0;
}
