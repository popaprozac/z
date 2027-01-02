import { TaskScope } from "std/async";
import console from "std/console";
import { Mutex } from "std/sync";
import { thread } from "std/thread";

// Threads share an object of a generic class when its declaration and its type
// arguments allow it, as they do one of an ordinary class.
readonly class Box<T> {
  value: T;
  constructor(value: T) {
    this.value = value;
  }
}

type Count = Box<i32>;

readonly class Steps<T> {
  first: i32;
  constructor(first: i32) {
    this.first = first;
  }
  @thread(main)
  function next(): i32 {
    return this.first + 1;
  }
  async function doubled(): i32 {
    const worker = thread.spawn(move (): i32 => this.first * 2);
    return await worker;
  }
  async function run(): i32 {
    return await this.next();
  }
}

readonly class Shared<T> {
  lock: Mutex<T>;
  constructor(value: T) {
    this.lock = Mutex<T>(value);
  }
}

readonly class Held<T> {
  value: T;
  constructor(value: T) {
    this.value = value;
  }
  @thread(any)
  deinit {
    console.log("released");
  }
}

readonly class Link<T> {
  value: T;
  next: Option<Link<T>>;
  constructor(value: T, next: Option<Link<T>>) {
    this.value = value;
    this.next = move next;
  }
}

struct Pair {
  box: Box<i32>;
  more: i32;
}

function kept(work: @thread(any) () => i32): i32 {
  return work();
}

@thread(main)
function shown(box: Box<i32>): i32 {
  return box.value + 1;
}

async function main(): i32 {
  const number = new Box<i32>(3);
  const plain = thread.spawn(move (): i32 => number.value * 2);
  const doubled = await plain;
  console.log(`plain ${doubled} ${number.value}`);

  const text = new Box<String>("lamp");
  const said = thread.spawn(move (): String => `${text.value}!`);
  const loud = await said;
  console.log(`text ${loud} ${text.value}`);

  const nested = new Box<Box<i32>>(number);
  const deep = thread.spawn(move (): i32 => nested.value.value + 1);
  const inner = await deep;
  console.log(`nested ${inner}`);

  const count: Count = new Box<i32>(7);
  const named = thread.spawn(move (): i32 => count.value);
  const aliased = await named;
  console.log(`alias ${aliased}`);

  const pair = Pair({ box: number, more: 1 });
  const field = thread.spawn(move (): i32 => pair.box.value + pair.more);
  const added = await field;
  console.log(`field ${added}`);

  const last = new Link<i32>(2, Option<Link<i32>>.none);
  const first = new Link<i32>(1, Option.some(last));
  const linked = thread.spawn(move (): i32 => {
    const found = match (in first.next) {
      some(link) => link.value;
      none => 0;
    };
    return found;
  });
  const following = await linked;
  console.log(`link ${following}`);

  const box = new Box<i32>(1);
  const main = thread.spawn(async move (): i32 => await shown(box));
  const there = await main;
  console.log(`main ${there}`);
  const steps = new Steps<String>(3);
  const both = await steps.doubled();
  console.log(`this ${both}`);
  const stepper = thread.spawn(async move (): i32 => await steps.run());
  const stepped = await stepper;
  console.log(`method ${stepped}`);
  console.log(`any ${kept(@thread(any) move (): i32 => box.value)}`);
  let tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => {
    console.log(`scope ${box.value}`);
  });
  await tasks.close();

  // Two workers share one text at a time, and one lock.
  const many = new Box<String>("many");
  const total = new Shared<usize>(0);
  let round: i32 = 0;
  while (round < 100) {
    const one = thread.spawn(move (): void => {
      const more = many.value.byteLength;
      total.lock.withLock((inout sum: usize): void => {
        sum = sum + more;
      });
    });
    const two = thread.spawn(move (): void => {
      const more = many.value.byteLength;
      total.lock.withLock((inout sum: usize): void => {
        sum = sum + more;
      });
    });
    await one;
    await two;
    round = round + 1;
  }
  const sum = total.lock.withLock((inout sum: usize): usize => sum);
  console.log(`many ${sum}`);

  const made = thread.spawn((): Box<i32> => new Box<i32>(8));
  const sent = await made;
  console.log(`result ${sent.value}`);
  {
    const held = new Held<i32>(5);
    const worker = thread.spawn(move (): i32 => held.value);
    const read = await worker;
    console.log(`held ${read}`);
  }
  console.log("done");
  return 0;
}
