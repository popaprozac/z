import { TaskScope } from "std/async";
import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

// An async function keeps an object of a generic class as it keeps one of an
// ordinary class, and a generic struct when it can keep every field.
class Box<T> {
  value: T;
  name: String;
  constructor(value: T, name: String) {
    this.value = value;
    this.name = name;
  }
  function put(inout this, value: T): void {
    this.value = value;
  }
  async function later(): i32 {
    await delay(1);
    return 7;
  }
  deinit {
    console.log(`gone ${this.name}`);
  }
}

readonly class Shared<T> {
  value: T;
  constructor(value: T) {
    this.value = value;
  }
}

type Count = Box<i32>;

struct Pair<T> {
  first: T;
  second: T;
}

struct Tree<T> {
  value: T;
  under: Array<Tree<T>>;
}

async function made(value: i32): Box<i32> {
  await delay(1);
  return new Box<i32>(value, "made");
}

async function shown(box: Box<i32>, pair: Pair<String>): String {
  await delay(1);
  return `${box.value} ${pair.second}`;
}

async function kept(): void {
  let box: Count = new Box<i32>(3, "kept");
  const same = box;
  await delay(1);
  box.put(5);
  const pair = Pair<String>({ first: "a", second: "b" });
  const text = await shown(same, pair);
  const seven = await box.later();
  console.log(`kept ${text} ${seven}`);
  const other = await made(6);
  await delay(1);
  console.log(`result ${other.value}`);
}

async function held(): void {
  let all = Array<Box<i32>>(new Box<i32>(1, "first"));
  await delay(1);
  all.push(new Box<i32>(2, "second"));
  const some = Option.some(new Box<String>("text", "some"));
  const leaf = Tree<i32>({ value: 2, under: Array<Tree<i32>>() });
  const top = Tree<i32>({ value: 1, under: Array<Tree<i32>>(leaf) });
  await delay(1);
  let sum: i32 = 0;
  for (const one of all) {
    sum = sum + one.value;
  }
  const found: usize = match (in some) {
    some(box) => box.value.byteLength;
    none => 0;
  };
  console.log(`held ${sum} ${found} ${top.value + top.under[0].value}`);
}

async function replaced(): void {
  let box = new Box<i32>(1, "old");
  await delay(1);
  box = new Box<i32>(2, "new");
  await delay(1);
  console.log(`replaced ${box.value}`);
}

async function slow(): void {
  const box = new Box<i32>(1, "slow");
  await delay(60000);
  console.log(`late ${box.value}`);
}

async function shared(): void {
  const box = new Shared<String>("four");
  const worker = thread.spawn(move (): usize => box.value.byteLength);
  console.log(`worker ${await worker} ${box.value}`);
  let tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => {
    await delay(1);
    console.log(`scope ${box.value}`);
  });
  await delay(20);
  await tasks.close();
}

async function main(): i32 {
  await kept();
  await held();
  await replaced();
  const job = task slow();
  await delay(1);
  await job.cancel();
  console.log("cancelled");
  await shared();
  return 0;
}
