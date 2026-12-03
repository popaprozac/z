// A third exporter of Point, as an enum, and a private Node.
export enum Point { low, high }

class Node {
  id: i32;
}

export function rank(point: Point): i32 {
  const node = new Node({ id: 30 });
  return point == Point.high ? node.id : 0;
}
