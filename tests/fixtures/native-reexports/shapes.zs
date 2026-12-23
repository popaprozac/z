// The original declarations that facade.zs re-exports.
export struct Point {
  x: i32;
  y: i32;
}

export class Counter {
  count: i32;

  function bump(inout this): i32 {
    this.count = this.count + 1;
    return this.count;
  }
}

export enum Color { red, green, blue }

export type Coordinates = Array<Point>;

export const LIMIT: i32 = 7;

export function area(in point: Point): i32 {
  return point.x * point.y;
}

export function colorCode(color: Color): i32 {
  return match (color) {
    red => 1;
    green => 2;
    blue => 3;
  };
}
