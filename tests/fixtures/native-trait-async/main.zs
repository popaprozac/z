import console from "std/console";
import { Source } from "./source.zs";
import { Boxed, Disk } from "./impls.zs";

async function pause(): i32 { return 0; }

// A consuming requirement: the struct leaves its box for the frame.
trait Job {
  async function run(move this, step: i32): String;
}

struct Note implements Job {
  text: String;
  async function run(move this, step: i32): String {
    const zero = await pause();
    return `${this.text}:${step + zero}`;
  }
}

trait Store<T> {
  async function get(key: i32): T;
}

class Numbers implements Store<i32> {
  base: i32;
  constructor(base: i32) { this.base = base; }
  async function get(key: i32): i32 {
    const zero = await pause();
    return this.base + key + zero;
  }
}

async function tail(in source: Source, key: i32): String {
  const prefix = "t";
  return await source.fetch(prefix, key);
}

async function safe(in source: Source, key: i32): i32 {
  const outcome = attempt await source.check(key);
  return match (outcome) {
    success(value) => value;
    failure(_) => -1;
  };
}

// A trait value the frame owns across its awaits.
async function own(job: Job, first: i32): String {
  const zero = await pause();
  const one = await pause();
  return await job.run(first + zero + one);
}

// No spawn here: main stays a blocking entry that drives each await itself.
async function main(): i32 {
  let sources = Array<Source>();
  sources.push(new Disk(1));
  sources.push(new Boxed<i32>(4));
  for (const source of sources) {
    const fetched = await tail(source, 2);
    const checked = await safe(source, 3);
    const bad = await safe(source, -1);
    const label = source.label();
    console.log(`${label} ${fetched} ${checked} ${bad}`);
  }
  let disk: Source = new Disk(10);
  const bumped = await disk.bump(5);
  const again = await disk.bump(1);
  console.log(`${bumped} ${again}`);
  const kept: Job = Note({ text: "kept" });
  const owned = await own(Note({ text: "owned" }), 1);
  const ran = await kept.run(2);
  const numbers: Store<i32> = new Numbers(10);
  const got = await numbers.get(5);
  console.log(`${owned} ${ran} ${got}`);
  return 0;
}
