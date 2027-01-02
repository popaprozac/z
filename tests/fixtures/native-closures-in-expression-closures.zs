import { TaskScope } from "std/async";
import { Map } from "std/collections";
import console from "std/console";
import { Mutex } from "std/sync";
import { thread } from "std/thread";
import { delay } from "std/time";

// A worker, a closure lent a value (`withLock`, `update`), and an async closure
// may be one expression that holds another closure or a `match`. What only the
// inner one reads is captured too. Each runs as `{ return <body>; }` would.
readonly class Box {
  value: i32;
  name: String;
  constructor(value: i32, name: String) {
    this.value = value;
    this.name = name;
  }
}

readonly class Total {
  lock: Mutex<i32>;
  constructor() {
    this.lock = Mutex<i32>(1);
  }
}

class Closing {
  box: Box;
  constructor(box: Box) {
    this.box = box;
  }
  deinit {
    const box = this.box;
    const total = new Total();
    const sum = total.lock.withLock((inout held: i32): i32 => held + called((): i32 => box.value));
    console.log(`closing ${sum}`);
  }
}

function called(in work: () => i32): i32 {
  return work();
}

function told(in work: () => String): String {
  return work();
}

function half(value: i32): i32 throws String {
  if (value > 100) throw "too big";
  return value / 2;
}

async function later(value: i32): i32 {
  await delay(1);
  return value;
}

async function workers(box: Box, total: Total): void {
  const block = thread.spawn(move (): i32 => called((): i32 => {
    const inner = box.value;
    return inner * 2;
  }));
  const blockValue = await block;
  const text = thread.spawn(move (): String => told((): String => {
    const inner = copy box.name;
    return `${inner}!`;
  }));
  const textValue = await text;
  const matched = thread.spawn(move (): i32 => match (Option.some(box.value)) {
    some(value) => value + 1;
    none => 0;
  });
  const matchedValue = await matched;
  const locked = thread.spawn(move (): void => total.lock.withLock((inout held: i32): void => {
    held = held + box.value;
  }));
  await locked;
  const both = thread.spawn(move (): i32 => total.lock.withLock(
    (inout held: i32): i32 => held + called((): i32 => { return box.value; })) + box.value);
  const bothValue = await both;
  const waiting = thread.spawn(async move (): i32 => await later(called((): i32 => { return box.value + 5; })));
  const waitingValue = await waiting;
  console.log(`workers ${blockValue} ${textValue} ${matchedValue} ${bothValue} ${waitingValue}`);
}

function lent(box: Box, total: Total): void {
  const sum = total.lock.withLock((inout held: i32): i32 => held + called((): i32 => {
    const inner = box.value;
    return inner;
  }));
  const matched = total.lock.withLock((inout held: i32): i32 => held + match (Option.some(box.value)) {
    some(value) => value;
    none => 0;
  });
  const tried = attempt total.lock.withLock((inout held: i32): i32 throws String => held + try half(box.value));
  const triedText = match (move tried) {
    success(value) => `${value}`;
    failure(error) => error;
  };
  let counts = Map<String, i32>();
  counts.update("a", 1, (inout count: i32): void => {
    count = count + 1;
  });
  counts.update("a", 1, (inout count: i32): void => add(inout count, (): i32 => { return box.value; }));
  const count = match (counts.get("a")) {
    some(value) => value;
    none => 0;
  };
  console.log(`lent ${sum} ${matched} ${triedText} ${count}`);
}

function add(inout count: i32, in work: () => i32): void {
  count = count + work();
}

async function asynchronous(box: Box): void {
  const read = async move (): i32 => called((): i32 => box.value + 1);
  const first = await read();
  const second = await read();
  const choose = async move (chosen: Option<i32>): String => match (chosen) {
    some(value) => `${value} ${box.name}`;
    none => "nothing";
  };
  const some = await choose(Option.some(3));
  const none = await choose(Option<i32>.none);
  console.log(`async ${first + second} ${some} ${none}`);
  let tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => console.log(called((): i32 => { return box.value; })));
  await tasks.close();
}

async function main(): i32 {
  const box = new Box(4, "four");
  const total = new Total();
  await workers(box, total);
  lent(box, total);
  await asynchronous(box);
  const closing = new Closing(box);
  console.log(closing.box.name);
  return 0;
}
