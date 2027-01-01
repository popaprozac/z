import console from "std/console";
import { TextBuffer as as } from "std/text";
import { Map as of } from "std/collections";

// `from`, `of` and `as` are ordinary names outside imports and loops.
struct Change {
  from: i32;
  to: i32;

  static function of(from: i32, to: i32): Change { return Change({ from, to }); }

  function as(): i32 { return this.to - this.from; }
}

enum Side { from, of, as i32 }

function span(in change: Change): i32 {
  const { from, to } = change;
  return to - from;
}

class Route {
  from: String;

  constructor(from: String) { this.from = from; }
}

function side(value: Side): i32 {
  return match (value) {
    from => 1;
    of => 2;
    as(of) => of;
  };
}

function main(): i32 {
  const change = Change.of(3, 10);
  console.log(`${change.from} ${change.to} ${change.as()} ${span(change)}`);
  let total: i32 = 0;
  for (const of of [1, 2, 3]) { total = total + of; }
  for (const from of [change]) { total = total + from.from; }
  for (const { from } of [Change.of(4, 5)]) { total = total + from; }
  console.log(`${total} ${side(Side.from)} ${side(Side.of)} ${side(Side.as(7))}`);
  const route = new Route("home");
  console.log(route.from);
  let text = as();
  text.append("named");
  let counts = of<String, i32>();
  counts.set("a", 1);
  console.log(`${text.finish()} ${counts.length}`);
  return 0;
}
