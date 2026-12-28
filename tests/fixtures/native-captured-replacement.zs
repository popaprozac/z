import console from "std/console";
import { thread } from "std/thread";

// A closure that gives a captured variable another value releases the old one,
// whether it owns the variable or borrows it.
class Count {
  value: i32;
  deinit { console.log(`released ${this.value}`); }
}

function swapping(source: Count): () => i32 {
  let held = source;
  return move (): i32 => {
    held = new Count({ value: held.value + 1 });
    return held.value;
  };
}

function growing(): () => usize {
  let text = "a";
  let runs = 0;
  return move (): usize => {
    runs = runs + 1;
    text = `${text}${runs}`;
    return text.byteLength;
  };
}

function toggling(source: Option<Count>): (on: boolean) => i32 {
  let kept = source;
  return move (on: boolean): i32 => {
    if (on) kept = Option.some(new Count({ value: 20 }));
    else kept = Option.none;
    match (in kept) {
      some(count) => return count.value;
      none => return 0;
    }
  };
}

function chaining(first: () => i32): () => i32 {
  let next = first;
  return move (): i32 => {
    const now = next;
    next = move (): i32 => now() + 1;
    return next();
  };
}

function listing(): () => usize {
  let items = Array<Count>();
  return move (): usize => {
    items = Array<Count>(new Count({ value: 30 }), new Count({ value: 31 }));
    return items.length;
  };
}

function swaps(): void {
  const swap = swapping(new Count({ value: 3 }));
  console.log(`swap ${swap()} ${swap()}`);
}

function borrows(): void {
  let held = new Count({ value: 10 });
  const swap = (): void => { held = new Count({ value: held.value + 1 }); };
  swap();
  console.log(`held ${held.value}`);
}

function toggles(): void {
  const toggle = toggling(Option.none);
  console.log(`toggle ${toggle(true)} ${toggle(true)} ${toggle(false)} ${toggle(false)}`);
}

function lists(): void {
  const list = listing();
  console.log(`list ${list()} ${list()}`);
}

async function main(): i32 {
  swaps();
  borrows();
  toggles();
  lists();
  const grow = growing();
  console.log(`grow ${grow()} ${grow()}`);
  const start = new Count({ value: 40 });
  const chain = chaining(move (): i32 => start.value);
  console.log(`chain ${chain()} ${chain()}`);
  let text = "one";
  const worker = thread.spawn(move (): usize => {
    text = `${text} two`;
    return text.byteLength;
  });
  const length = await worker;
  console.log(`worker ${length}`);
  return 0;
}
