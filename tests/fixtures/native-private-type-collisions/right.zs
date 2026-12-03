// Another private class Node, another Pair, another Point: different fields.
class Node {
  label: String;
  weight: i32;
}

class Pair<T> {
  only: T;
}

struct Point {
  z: i32;
}

export function rightTotal(): i32 {
  const node = new Node({ weight: 3, label: "abc" });
  const pair = new Pair<i32>({ only: 30 });
  const point = Point({ z: 300 });
  return node.weight + i32(node.label.byteLength) + pair.only + point.z;
}
