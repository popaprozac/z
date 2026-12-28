// An object or function given to an optional field by its bare value is
// referenced once, so it's released with the struct that holds it.
import console from "std/console";

class Node {
  name: String;
  deinit { console.log(`released ${this.name}`); }
}
struct NotReady { why: String; }
struct Pair { left: Node; right: Node; }
struct Holder {
  node?: Node;
  pair?: Pair;
  nodes?: Array<Node>;
  work?: () => i32;
  risky?: () => i32 throws NotReady;
}

function make(name: String): Node { return new Node({ name }); }
function fromOwned(node: Node): Holder { return Holder({ node }); }
function fromBorrowed(in node: Node): Holder { return Holder({ node }); }
function fromOption(node: Option<Node>): Holder { return Holder({ node }); }
function fromField(in other: Holder): Holder { return Holder({ node: other.node }); }

function main(): i32 {
  { const holder = fromOwned(make("owned")); console.log("holds owned"); }
  { const node = make("borrowed"); const holder = fromBorrowed(node); console.log("holds borrowed"); }
  { const node = make("local"); const holder = Holder({ node }); console.log("holds local"); }
  { const holder = Holder({ node: make("made") }); console.log("holds made"); }
  { const node = make("copied"); const holder = Holder({ node: copy node }); console.log("holds copied"); }
  { const holder = fromOption(Option.some(make("option"))); console.log("holds option"); }
  { const first = fromOwned(make("shared")); const second = fromField(first); console.log("holds shared"); }
  {
    const pair = Pair({ left: make("left"), right: make("right") });
    const holder = Holder({ pair });
    console.log("holds a pair");
  }
  {
    const nodes = Array<Node>(make("first"), make("second"));
    const holder = Holder({ nodes });
    console.log("holds an array");
  }
  {
    const node = make("work");
    const work = move (): i32 => i32(node.name.byteLength);
    const holder = Holder({ work });
    match (in holder.work) { some(run) => { console.log(`work ${run()}`); } none => {} }
  }
  {
    const node = make("risky");
    const risky = move (): i32 throws NotReady => i32(node.name.byteLength);
    const holder = Holder({ risky });
    console.log("holds risky");
  }
  return 0;
}
