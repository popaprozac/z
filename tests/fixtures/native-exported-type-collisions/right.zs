// The same four names with other shapes. Point here holds left.zs's Point,
// imported under an alias.
import { Point as Flat } from "./left.zs";

export class Node {
  label: String;
  weight: i32;

  function describe(): String {
    return `${this.label}:${this.weight}`;
  }
}

export struct Point {
  flat: Flat = Flat({});
  z: f64 = 2;
}

export enum Item { empty, count i32 }

export struct Box<T> {
  first: T;
  second: T;
}

export function rightSum(in point: Point): f64 {
  return f64(point.flat.x + point.flat.y) + point.z;
}

export function maybe(flag: boolean): Option<Point> {
  if (flag) return Option.some(Point({ z: 9 }));
  return Option<Point>.none;
}

export function countOf(in item: Item): i32 {
  match (in item) {
    count(value) => { return value; }
    empty => { return 0; }
  }
}
