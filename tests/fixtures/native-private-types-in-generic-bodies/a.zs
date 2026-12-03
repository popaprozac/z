// Private Node, Kind, and Mark, each also exported by b.zs, used in the bodies
// of generic methods, a generic class, and a generic function.
class State {
  observer: Node;
  seen: i32;
}

export class Runtime {
  private state: State;
  private nodes: Array<Node>;

  constructor() {
    this.state = new State({ observer: Node.create(1), seen: 0 });
    this.nodes = Array<Node>();
  }

  function runTracked<T>(inout this, node: Node, body: () => T): T {
    const previous = this.state.observer;
    this.state.observer = node;
    this.state.seen = this.state.seen + node.weight + previous.weight;
    this.nodes.push(node);
    return body();
  }

  function tracked<T>(inout this, value: T): T {
    const node = Node.create(10);
    const kind = node.weight > 5 ? Kind.heavy : Kind.light;
    const mark = Mark({ depth: rank(kind) });
    this.state.seen = this.state.seen + mark.depth;
    let found = Option<Node>.none;
    for (const candidate of this.nodes) {
      if (candidate.weight == 3) found = Option.some(candidate);
    }
    match (found) {
      some(hit) => { this.state.seen = this.state.seen + hit.weight * 100; }
      none => {}
    }
    return value;
  }

  function seen(): i32 {
    return this.state.seen + i32(this.nodes.length) * 1000;
  }

  function fresh(weight: i32): Node {
    return Node.create(weight);
  }
}

export class Holder<T> {
  private node: Node;
  private value: T;

  constructor(value: T) {
    this.node = Node.create(7);
    this.value = value;
  }

  function weigh(): i32 {
    const other = new Node({ weight: 20 });
    return this.node.weight + other.weight + rank(Kind.heavy);
  }

  function swap<U>(inout this, next: U): U {
    this.node = Node.create(this.node.weight + 1);
    return next;
  }

  function peek(): i32 {
    return this.node.weight;
  }
}

export function measure<T>(value: T): i32 {
  const mark = Mark({ depth: 4 });
  const kind = Kind.light;
  return mark.depth + rank(kind);
}

function rank(kind: Kind): i32 {
  return match (kind) { heavy => 2; light => 1; };
}

class Node {
  weight: i32;

  static function create(weight: i32): Node {
    return new Node({ weight: weight });
  }
}

enum Kind { light, heavy }

struct Mark { depth: i32; }
