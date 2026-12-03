// Enums for the importer to name through a namespace import.

export enum Level { low, mid, high }

export enum Shape {
  circle i32,
  empty,
}

export function rank(level: Level): i32 {
  match (level) {
    low => return 1;
    mid => return 2;
    high => return 3;
  }
}

export function area(in shape: Shape): i32 {
  match (in shape) {
    circle(radius) => return radius * radius * 3;
    empty => return 0;
  }
}
