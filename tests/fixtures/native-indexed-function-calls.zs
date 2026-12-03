// An element of an Array of function values, called where it stands
// (`items[0]()`). Stage 0 says "this expression is not callable".
import console from "std/console";

class Handlers {
  items: Array<(in value: i32) => void>;

  function run(): void {
    const one = 1;
    this.items[0](in one);
  }
}

struct Table {
  steps: Array<(value: i32) => i32>;
}

function main(): i32 {
  const handlers = new Handlers({
    items: Array<(in value: i32) => void>(move (in value: i32): void => console.log(`got ${value}`)),
  });
  handlers.run();
  let steps = Array<(value: i32) => i32>();
  steps.push((value: i32): i32 => value * 2);
  steps.push((value: i32): i32 => value * 3);
  const first = steps[0](5);
  console.log(first, steps[1](5) + steps[0](1));
  const table = Table({ steps: move steps });
  console.log(table.steps[1](7));
  const label = "pushed";
  let actions = Array<() => void>();
  actions.push(move (): void => console.log(label));
  actions[0]();
  return 0;
}
