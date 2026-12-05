import { Source } from "./source.zs";

async function pause(): i32 { return 0; }

export class Disk implements Source {
  count: i32;
  constructor(count: i32) { this.count = count; }
  async function fetch(in prefix: String, key: i32): String {
    const zero = await pause();
    return `${prefix}-disk-${key + zero}`;
  }
  async function check(key: i32): i32 throws String {
    if (key < 0) throw "negative";
    return key * 2;
  }
  async function bump(inout this, by: i32): i32 {
    this.count = this.count + by;
    return this.count;
  }
  function label(): String { return "disk"; }
}

// Its methods never suspend; dispatch still starts each in a frame.
export class Boxed<T> implements Source {
  item: T;
  constructor(item: T) { this.item = item; }
  async function fetch(in prefix: String, key: i32): String { return `${prefix}-boxed-${key}`; }
  async function check(key: i32): i32 throws String { return key + 1; }
  async function bump(inout this, by: i32): i32 { return by; }
  function label(): String { return "boxed"; }
}
