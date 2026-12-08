import console from "std/console";

class Label {
  text: () => String;
  function draw(): String {
    const read = this.text;
    return read();
  }
}

function drawWith(view: (item: () => String) => Label): String {
  const label = view((): String => "item");
  return label.draw();
}

function nameWith(view: (name: String) => Label): String {
  const label = view("owned");
  return label.draw();
}

function nest(view: (count: i32) => () => () => i32): i32 {
  const outer = view(3);
  const inner = outer();
  return inner();
}

function main(): i32 {
  // A block closure inside an expression-bodied closure captures that
  // closure's parameter: a function value, an owned String, and a value two
  // block closures deep.
  const a = drawWith((item: () => String): Label => new Label({
    text: move (): String => {
      const current = item();
      return `read ${current}`;
    },
  }));
  const b = nameWith((name: String): Label => new Label({
    text: move (): String => {
      return `moved ${name}`;
    },
  }));
  const c = nest((count: i32): () => () => i32 => move (): () => i32 => {
    return move (): i32 => {
      return count + 1;
    };
  });
  console.log(`${a} ${b} ${c}`);
  return 0;
}
