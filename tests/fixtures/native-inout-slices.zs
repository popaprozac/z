import console from "std/console";

// An array lent through `inout` to a Slice parameter: the callee writes the
// array's own elements. Fixed arrays and Arrays lend the same way, a Slice
// parameter passes on as it is, and a method takes one like a function.

struct Point { x: i32; y: i32; }

function fill(inout values: Slice<i32>, value: i32): void {
  let index: usize = 0;
  while (index < values.length) {
    values[index] = value + i32(index);
    index = index + 1;
  }
}

function double(inout values: Slice<i32>): void {
  let index: usize = 0;
  while (index < values.length) {
    values[index] = values[index] * 2;
    index = index + 1;
  }
}

// Passes its own Slice on.
function refill(inout values: Slice<i32>, value: i32): void {
  fill(inout values, value);
  double(inout values);
}

function shift(inout points: Slice<Point>, by: i32): void {
  let index: usize = 0;
  while (index < points.length) {
    points[index].x = points[index].x + by;
    index = index + 1;
  }
}

function rename(inout names: Slice<String>): void {
  let index: usize = 0;
  while (index < names.length) {
    names[index] = `name ${index} with storage`;
    index = index + 1;
  }
}

function sum(values: Slice<i32>): i32 {
  let index: usize = 0;
  let total = 0;
  while (index < values.length) {
    total = total + values[index];
    index = index + 1;
  }
  return total;
}

struct Scaler {
  factor: i32;

  function apply(inout values: Slice<i32>): void {
    let index: usize = 0;
    while (index < values.length) {
      values[index] = values[index] * this.factor;
      index = index + 1;
    }
  }
}

function main(): i32 {
  let fixed = [1, 2, 3, 4];
  fill(inout fixed, 7);
  console.log(`fixed ${fixed[0]} ${fixed[3]} ${sum(fixed)}`);

  let grown = Array<i32>();
  grown.push(1);
  grown.push(2);
  grown.push(3);
  refill(inout grown, 10);
  console.log(`grown ${grown[0]} ${grown[2]} ${sum(grown)}`);

  const scaler = Scaler({ factor: 3 });
  scaler.apply(inout grown);
  console.log(`scaled ${grown[0]} ${grown[2]}`);

  let points = Array<Point>();
  points.push(Point({ x: 1, y: 2 }));
  points.push(Point({ x: 5, y: 6 }));
  shift(inout points, 100);
  console.log(`points ${points[0].x},${points[0].y} ${points[1].x},${points[1].y}`);

  let names = Array<String>();
  names.push("first name that owns storage");
  names.push("second");
  rename(inout names);
  console.log(`${names[0]} | ${names[1]}`);
  return 0;
}
