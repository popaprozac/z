// Exports Node, Point, Item, and Box; right.zs exports types of the same names.
export class Node {
  value: i32;

  function twice(): i32 {
    return this.value * 2;
  }
}

export struct Point {
  x: i32 = 1;
  y: i32 = 2;
}

export struct Size {
  width: i32 = 0;
}

export enum Item { nothing, group Size, text String }

export struct Box<T> {
  value: T;
}

export function leftSum(in point: Point): i32 {
  return point.x + point.y;
}

export function leftNodes(): Array<Node> {
  let nodes = Array<Node>();
  nodes.push(new Node({ value: 3 }));
  nodes.push(new Node({ value: 4 }));
  return nodes;
}

export function widthOf(in item: Item): i32 {
  match (in item) {
    group(size) => { return size.width; }
    text(value) => { return i32(value.byteLength); }
    nothing => { return -1; }
  }
}
