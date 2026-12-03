// A private class Node built by name.
class Node {
  first: i32;
  second: i32;

  function sum(): i32 {
    return this.first + this.second;
  }
}

class Pair<T> {
  left: T;
  right: T;
}

struct Point {
  x: i32;
  y: i32 = 4;
}

export function leftTotal(): i32 {
  const reordered = new Node({ second: 2, first: 1 });
  const defaulted = new Node({ first: 10, second: 7 });
  const noted = new Node({ first: 100, second: 200 });
  const pair = new Pair<i32>({ right: 2000, left: 1000 });
  const point = Point({ x: 10000 });
  return reordered.sum() + defaulted.sum() + noted.sum() + pair.left + pair.right + point.x + point.y;
}
