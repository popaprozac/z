import console from "std/console";
import { Ping, Pong, link, count } from "./lib.zs";

// Generic aggregates whose instances name each other: every instance is
// known before any field is lowered, whatever order they are met in.

// A cycle of three, through a struct held by value.
class Alpha<T> {
  beta: Option<Beta<T>>;
  item: T;
}

struct Beta<T> {
  gamma: Option<Gamma<T>>;
  label: String;
}

class Gamma<T> {
  alpha: Option<Alpha<T>>;
  items: Array<T>;

  deinit {
    console.log("drop gamma");
  }
}

// Two structs that reach each other through arrays.
struct Tree<T> {
  branches: Array<Branch<T>>;
  value: T;
}

struct Branch<T> {
  trees: Array<Tree<T>>;
  weight: i32;
}

function weigh(in tree: Tree<i32>): i32 {
  let sum = tree.value;
  for (const branch of tree.branches) {
    sum = sum + branch.weight;
    for (const inner of branch.trees) {
      sum = sum + weigh(inner);
    }
  }
  return sum;
}

function cycleOfThree(): i32 {
  const first = new Alpha<i32>({ beta: Option<Beta<i32>>.none, item: 1 });
  let items = Array<i32>();
  items.push(4);
  items.push(5);
  const gamma = new Gamma<i32>({ alpha: Option.some(first), items: move items });
  const last = new Alpha<i32>({
    beta: Option.some(Beta<i32>({ gamma: Option.some(gamma), label: "beta" })),
    item: 9,
  });
  let total = last.item;
  match (in last.beta) {
    some(held) => {
      match (in held.gamma) {
        some(inner) => {
          total = total + inner.items[0] + inner.items[1];
          match (in inner.alpha) {
            some(alpha) => total = total + alpha.item;
            none => {}
          }
        }
        none => {}
      }
      console.log(held.label);
    }
    none => {}
  }
  return total;
}

function main(): i32 {
  const text = link("outer");
  const lone = new Pong<i32>({ ping: Option<Ping<i32>>.none, count: 7 });
  const number = new Ping<i32>({ pong: Option.some(lone), item: 5 });
  let seen = 0;
  match (in number.pong) {
    some(pong) => seen = pong.count;
    none => {}
  }
  console.log(`${text.item} ${count(text)} ${number.item} ${seen}`);
  console.log(`${cycleOfThree()}`);
  let leaves = Array<Tree<i32>>();
  leaves.push(Tree<i32>({ branches: Array<Branch<i32>>(), value: 3 }));
  let branches = Array<Branch<i32>>();
  branches.push(Branch<i32>({ trees: move leaves, weight: 10 }));
  const tree = Tree<i32>({ branches: move branches, value: 1 });
  console.log(`${weigh(tree)}`);
  return 0;
}
