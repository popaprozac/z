import console from "std/console";
import { Map, Set } from "std/collections";

struct Point { x: i32; y: i32; }

// A constructor body may use any helper an ordinary function may: array
// iteration and push, maps, sets, a formatted struct, a closure, and a class
// declared later in the file. The generated constructor bodies follow those
// helpers; a constructor is called through its prototype before that.
class Inventory {
  private names: Array<String>;
  private counts: Map<String, i32>;
  private seen: Set<i32>;
  private total: i32;
  private origin: Point;
  private parts: Array<Part>;
  private summary: String;

  constructor(in values: Array<i32>, in labels: Array<String>) {
    this.names = Array<String>();
    this.counts = Map<String, i32>();
    this.seen = Set<i32>();
    this.parts = Array<Part>();
    this.total = 0;
    this.origin = Point({ x: 1, y: 2 });
    this.summary = "";
    const scale = (value: i32): i32 => value * 10;
    for (const value of values) {
      this.total = this.total + scale(value);
      this.seen.add(value);
      this.parts.push(new Part(value));
    }
    for (const label of labels) {
      this.names.push(copy label);
      this.counts.set(copy label, i32(label.byteLength));
    }
    this.summary = `at ${this.origin} with ${this.names.length} names`;
  }

  function report(): void {
    console.log(`total ${this.total}, ${this.seen.length} seen, ${this.parts.length} parts, ${this.summary}`);
    for (const name of this.names) {
      const count = this.counts.get(name);
      const amount = match (in count) {
        some(value) => value;
        none => -1;
      };
      console.log(`${name}: ${amount}`);
    }
    let weight = 0;
    for (const part of this.parts) {
      weight = weight + part.weight();
    }
    console.log(`weight ${weight}`);
  }
}

class Part {
  private size: i32;
  private tags: Array<i32>;

  constructor(size: i32) {
    this.size = size;
    this.tags = Array<i32>();
    let tag = 0;
    while (tag < size) {
      this.tags.push(tag);
      tag = tag + 1;
    }
  }

  function weight(): i32 {
    return this.size + i32(this.tags.length);
  }
}

function main(): i32 {
  let values = Array<i32>();
  values.push(2);
  values.push(4);
  values.push(4);
  let labels = Array<String>();
  labels.push("bolt");
  labels.push("washer");
  const inventory = new Inventory(values, labels);
  inventory.report();
  return 0;
}
