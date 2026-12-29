import console from "std/console";
import { Map, Set } from "std/collections";
import { Hashable, Hasher } from "std/hash";

// `hasher.add` takes any value, one made for the call included, and a number
// found in a Map is lent, kept and converted like any other number.

function label(at: usize): String { return `a label too long to store inline ${at}`; }
function twice(in value: i32): i32 { return value * 2; }

readonly struct Name implements Hashable {
  text: String;

  function equals(in other: Name): boolean { return this.text == other.text; }
  function hash(inout hasher: Hasher): void { hasher.add(this.text); }
}

enum Side { left, right }

readonly struct Corner implements Hashable {
  x: i32;

  function equals(in other: Corner): boolean { return this.x == other.x; }
  function hash(inout hasher: Hasher): void { hasher.add(this.x); }
}

readonly struct Spot implements Hashable {
  x: i32;
  title: String;

  function equals(in other: Spot): boolean { return this.x == other.x && this.title == other.title; }

  function hash(inout hasher: Hasher): void {
    hasher.add(`${this.x}:${this.title}`);
    hasher.add(label(usize(this.x)));
    hasher.add(this.title.copyBytes(0, 1));
    hasher.add(Name({ text: label(2) }));
    hasher.add(twice(this.x));
    hasher.add(this.title.byteAt(0));
    hasher.add(this.x > 0 ? Side.left : Side.right);
    hasher.add(Corner({ x: this.x }));
    hasher.add(7);
    const seen = view this.title;
    hasher.add(seen);
  }
}

trait Scale { function scaled(in value: i32): i32; }

struct Ruler implements Scale {
  by: i32;

  function scaled(in value: i32): i32 { return value * this.by; }
}

function hashed(): void {
  let seen = Set<Spot>();
  seen.add(Spot({ x: 1, title: "one" }));
  console.log(seen.has(Spot({ x: 1, title: "one" })), seen.has(Spot({ x: 2, title: "one" })),
    seen.has(Spot({ x: 1, title: "two" })));
}

function found(): void {
  let counts = Map<String, i32>();
  counts.set(label(1), 21);
  let shares = Map<i32, f64>();
  shares.set(3, 0.5);
  let flags = Map<i32, boolean>();
  flags.set(3, true);
  const ruler = Ruler({ by: 3 });
  const scale: Scale = Ruler({ by: 4 });
  match (counts.get(label(1))) {
    some(count) => {
      console.log(count, twice(count), twice(in count), count + 1);
      console.log(ruler.scaled(count), scale.scaled(count), `${count}`);
    }
    none => console.log("none");
  }
  match (shares.get(3)) {
    some(share) => console.log(share);
    none => console.log("none");
  }
  match (flags.get(3)) {
    some(flag) => console.log(flag);
    none => console.log("none");
  }
  match (counts.get(label(9))) {
    some(count) => console.log(count);
    none => console.log("none");
  }
}

// A `move` closure keeps the number: it outlives the Map's entry.
function adder(in counts: Map<String, i32>): (by: i32) => i32 {
  match (counts.get("count")) {
    some(count) => return move (by: i32): i32 => count + by;
    none => return move (by: i32): i32 => by;
  }
}

function kept(): void {
  let counts = Map<String, i32>();
  counts.set("count", 5);
  const add = adder(counts);
  counts.delete("count");
  console.log(add(1));
  counts.set("count", 6);
  match (counts.get("count")) {
    some(count) => {
      const lent = (): i32 => twice(count) + count;
      const nested = move (): i32 => {
        const inner = (): i32 => twice(count);
        return inner() + count;
      };
      const shown = (): void => { console.log(count); };
      console.log(lent(), nested(), i64(count) * 3000000000);
      shown();
    }
    none => console.log("none");
  }
}

function main(): i32 {
  hashed();
  found();
  kept();
  return 0;
}
