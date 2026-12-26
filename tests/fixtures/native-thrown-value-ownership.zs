import console from "std/console";
import { Generator } from "std/iteration";

// What `throw` and `yield` give up leaves its owner once, as a returned value
// does: a conditional gives up only the arm it selects, and a stored
// reference is shared with its owner.
class Node {
  readonly name: String;
  constructor(name: String) { this.name = name; }
  deinit { console.log(`released ${this.name}`); }
}

struct Failure { reason: String; node: Node; }
struct Holder { node: Node; }

function text(name: String): String { return `text ${name}`; }

function throwText(pick: i32): i32 throws String {
  const first = text("first");
  const second = text("second");
  throw pick == 0 ? first : (pick == 1 ? second : `neither ${first}`);
}

function throwParameter(keep: boolean, given: String): i32 throws String {
  throw (keep ? given : "literal");
}

function throwAgain(keep: boolean): i32 throws String {
  return match (attempt throwText(0)) {
    success(value) => value;
    failure(message) => throw keep ? message : `again ${message}`;
  };
}

function throwNode(keep: boolean): i32 throws Node {
  const kept = new Node("kept");
  const other = new Node("other");
  throw keep ? kept : other;
}

function throwField(in holder: Holder): i32 throws Node {
  throw holder.node;
}

function throwFailure(keep: boolean): i32 throws Failure {
  const failure = Failure({ reason: text("reason"), node: new Node("inside") });
  throw keep ? failure : Failure({ reason: text("fresh"), node: new Node("fresh") });
}

function throwGeneric<T>(keep: boolean, first: T, second: T): i32 throws T {
  throw keep ? first : second;
}

async function throwLater(keep: boolean): i32 throws String {
  const later = text("later");
  throw keep ? later : `much ${later}`;
}

function texts(keep: boolean): Generator<String> {
  const own = text("own");
  yield keep ? own : `not ${own}`;
}

function fieldNode(holder: Holder): Generator<Node> {
  yield holder.node;
}

function pickedNode(keep: boolean): Generator<Node> {
  const made = new Node("made");
  const spare = new Node("spare");
  yield keep ? made : spare;
}

function show(in name: String, outcome: Result<i32, String>): void {
  match (outcome) {
    success(value) => console.log(`${name}: ${value}`);
    failure(message) => console.log(`${name}: ${message}`);
  }
}

function showNode(in name: String, outcome: Result<i32, Node>): void {
  match (outcome) {
    success(value) => console.log(`${name}: ${value}`);
    failure(node) => console.log(`${name}: ${node.name}`);
  }
}

function showYielded(): void {
  for (const value of texts(true)) { console.log(`yielded ${value}`); }
  for (const value of texts(false)) { console.log(`yielded ${value}`); }
  for (const node of fieldNode(Holder({ node: new Node("lent") }))) { console.log(`yielded ${node.name}`); }
  for (const node of pickedNode(true)) { console.log(`yielded ${node.name}`); }
  for (const node of pickedNode(false)) { console.log(`yielded ${node.name}`); }
}

async function main(): i32 {
  show("first", attempt throwText(0));
  show("second", attempt throwText(1));
  show("neither", attempt throwText(2));
  show("parameter", attempt throwParameter(true, text("given")));
  show("literal", attempt throwParameter(false, text("given")));
  show("again kept", attempt throwAgain(true));
  show("again new", attempt throwAgain(false));
  show("generic", attempt throwGeneric(false, text("one"), text("two")));
  showNode("node kept", attempt throwNode(true));
  showNode("node other", attempt throwNode(false));

  const holder = Holder({ node: new Node("held") });
  showNode("field", attempt throwField(holder));
  console.log(`still ${holder.node.name}`);

  match (attempt throwFailure(true)) {
    success(value) => console.log(`struct: ${value}`);
    failure(failure) => console.log(`struct: ${failure.reason}, ${failure.node.name}`);
  }
  match (attempt throwFailure(false)) {
    success(value) => console.log(`struct: ${value}`);
    failure(failure) => console.log(`struct: ${failure.reason}, ${failure.node.name}`);
  }

  show("async kept", attempt await throwLater(true));
  show("async new", attempt await throwLater(false));

  showYielded();
  console.log("done");
  return 0;
}
