// A class that holds an Option of itself, an enum whose payload is the
// class holding it, and a struct held by the class it holds: each is a
// pointer in the layout, not a value inside its own definition.
import console from "std/console";

class Node {
  next: Option<Node>;
  value: i32;

  deinit {
    console.log(`drop ${this.value}`);
  }
}

class Parent {
  child: Option<Child>;
  name: String;
}

class Child {
  parent: Weak<Parent>;
  value: i32;
}

enum Link { to Stop, end, }

class Stop {
  link: Link;
  value: i32;
}

struct Wrapper { holder: Holder; count: i32; }

class Holder {
  wrapped: Option<Wrapper>;
  value: i32;
}

function sum(in head: Node): i32 {
  let total = head.value;
  match (in head.next) {
    some(node) => total = total + sum(node);
    none => {}
  }
  return total;
}

function build(count: i32): Node {
  let head = new Node({ next: Option<Node>.none, value: count });
  let index = count - 1;
  while (index > 0) {
    head = new Node({ next: Option.some(head), value: index });
    index = index - 1;
  }
  return head;
}

function main(): i32 {
  const list = build(4);
  console.log(`${sum(list)}`);
  list.next = Option<Node>.none;
  console.log(`${sum(list)}`);

  const parent = new Parent({ child: Option<Child>.none, name: "root" });
  parent.child = Option.some(new Child({ parent: weak parent, value: 7 }));
  let seen = 0;
  match (in parent.child) {
    some(found) => seen = found.value;
    none => {}
  }
  const first = new Stop({ link: Link.to(new Stop({ link: Link.end, value: 5 })), value: 4 });
  let reached = first.value;
  match (in first.link) {
    to(next) => reached = reached + next.value;
    end => {}
  }
  const inner = new Holder({ wrapped: Option<Wrapper>.none, value: 3 });
  const outer = new Holder({ wrapped: Option.some(Wrapper({ holder: inner, count: 2 })), value: 1 });
  let held = outer.value;
  match (in outer.wrapped) {
    some(wrapper) => held = held + wrapper.holder.value + wrapper.count;
    none => {}
  }
  console.log(`${parent.name} ${seen} ${reached} ${held}`);
  return 0;
}
