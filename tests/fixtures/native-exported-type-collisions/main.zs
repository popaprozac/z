import console from "std/console";
import { Node, Point, Item, Box, leftSum, leftNodes, widthOf } from "./left.zs";
import { Node as Tagged, Point as Deep, Item as Counter, Box as Twin, rightSum, maybe, countOf } from "./right.zs";
import { Point as Level, rank } from "./third.zs";
import left from "./left.zs";

struct Pair {
  a: Point;
  b: Deep;
}

// Each module's type keeps its own shape when another module exports a type
// of the same name.
function main(): i32 {
  const nodes = leftNodes();
  let total = 0;
  for (const node of nodes) {
    total = total + node.twice();
  }
  const tagged = new Tagged({ label: "w", weight: 7 });
  const described = tagged.describe();
  const pair = Pair({ a: Point({ x: 5 }), b: Deep({ z: 4 }) });
  let points = Array<Deep>();
  points.push(Deep({}));
  points.push(Deep({ flat: Point({ x: 10, y: 20 }) }));
  const second = points[1];
  let found: f64 = 0;
  match (maybe(true)) {
    some(point) => { found = rightSum(in point); }
    none => {}
  }
  const qualified = left.Point({ y: 8 });
  console.log(`${total} ${described} ${leftSum(in pair.a)} ${rightSum(in pair.b)} ${points.length} ${rightSum(in second)} ${found} ${leftSum(in qualified)} ${rank(Level.high)}`);

  const group = Item.group({ width: 6 });
  const text = Item.text("abcd");
  const counted = Counter.count(8);
  const none = Counter.empty;
  const box = Box<i32>({ value: 3 });
  const twin = Twin<i32>({ first: 4, second: 5 });
  const names = Box<String>({ value: "z" });
  const pairs = Twin<f64>({ first: 1.5, second: 2.5 });
  console.log(`${widthOf(in group)} ${widthOf(in text)} ${countOf(in counted)} ${countOf(in none)} ${box.value} ${twin.first + twin.second} ${names.value} ${pairs.first + pairs.second}`);
  return 0;
}
