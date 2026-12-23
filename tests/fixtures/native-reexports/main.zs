import console from "std/console";
import { Point, area, LIMIT, Tally, Color, Coordinates, colorCode, describe } from "./facade.zs";
import facade from "./facade.zs";
import { Point as ShapePoint, Counter } from "./shapes.zs";

// The original type: a re-exported Point is this same type.
function sum(in point: ShapePoint): i32 {
  return point.x + point.y;
}

function bumpTwice(inout counter: Counter): i32 {
  counter.bump();
  return counter.bump();
}

function main(): i32 {
  const point = Point({ x: 3, y: 4 });
  console.log(`area ${area(in point)} sum ${sum(in point)} limit ${LIMIT}`);
  let tally = new Tally({ count: 10 });
  console.log(`tally ${bumpTwice(inout tally)}`);
  let points: Coordinates = Array<Point>();
  points.push(Point({ x: 1, y: 2 }));
  console.log(`points ${points.length} code ${colorCode(Color.blue)} ${describe()}`);
  // The same names through a namespace import.
  const other: facade.Point = facade.Point({ x: 5, y: 6 });
  let counter = new facade.Tally({ count: 0 });
  console.log(`namespace ${facade.area(in other)} ${facade.LIMIT} ${counter.bump()} ${facade.colorCode(facade.Color.green)}`);
  return 0;
}
