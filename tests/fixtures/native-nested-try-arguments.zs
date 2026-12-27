// A `try` in the arguments of a call whose own `try` is the whole statement.
import console from "std/console";
import { delay } from "std/time";

class Trace {
  name: String;
  deinit { console.log(`drop ${this.name}`); }
}

struct Item {
  trace: Trace;
  size: i32;
}

function make(name: String, size: i32): Item throws i32 {
  if (size < 0) throw size;
  return Item({ trace: new Trace({ name }), size });
}

function measure(in item: Item): i32 throws i32 {
  if (item.size == 0) throw 100;
  return item.size;
}

function grow(in item: Item): Item throws i32 {
  return try make(`${item.trace.name}+`, item.size + 1);
}

function keep(item: Item): i32 throws i32 {
  return item.size * 10;
}

function sum(first: i32, second: i32, third: i32): i32 throws i32 {
  return first + second + third;
}

function step(value: i32): i32 {
  console.log(`step ${value}`);
  return value;
}

class Shelf {
  extra: i32;

  function put(in item: Item): i32 throws i32 {
    return item.size + this.extra;
  }
}

function inLocal(size: i32): i32 throws i32 {
  const result = try measure(try make("local", size));
  console.log(`measured ${result}`);
  return result;
}

function inReturn(size: i32): i32 throws i32 {
  return try measure(try make("return", size));
}

function inStatement(size: i32): i32 throws i32 {
  try measure(try make("statement", size));
  return 1;
}

function inAssignment(size: i32): i32 throws i32 {
  let result = 0;
  result = try keep(try make("assignment", size));
  return result;
}

function deeper(size: i32): i32 throws i32 {
  return try measure(try grow(try make("deeper", size)));
}

function onMethod(size: i32): i32 throws i32 {
  const shelf = new Shelf({ extra: 5 });
  return try shelf.put(try make("method", size));
}

function inOrder(size: i32): i32 throws i32 {
  return try sum(step(1), try measure(try make("order", size)), step(2));
}

function inField(size: i32): i32 throws i32 {
  const shelf = new Shelf({ extra: 0 });
  shelf.extra = try measure(try make("field", size));
  return shelf.extra + 20;
}

function inClosure(size: i32): i32 throws i32 {
  const run = (): i32 throws i32 => try measure(try make("closure", size));
  return try run();
}

async function load(size: i32): Item throws i32 {
  await delay(1);
  return try make("loaded", size);
}

async function store(item: Item): i32 throws i32 {
  await delay(1);
  if (item.size == 0) throw 200;
  return item.size + 30;
}

async function lendLoaded(size: i32): i32 throws i32 {
  return try measure(try await load(size));
}

async function awaitMade(size: i32): i32 throws i32 {
  const result = try await store(try make("stored", size));
  return result;
}

function show(name: String, run: (size: i32) => i32 throws i32): void {
  const sizes = Array<i32>(3, 0, -1);
  for (const size of sizes) {
    match (attempt run(size)) {
      success(value) => console.log(`${name} ${value}`);
      failure(status) => console.log(`${name} failed ${status}`);
    }
  }
}

async function showAsync(): void {
  const sizes = Array<i32>(3, 0, -1);
  for (const size of sizes) {
    match (attempt await lendLoaded(size)) {
      success(value) => console.log(`lent ${value}`);
      failure(status) => console.log(`lent failed ${status}`);
    }
    match (attempt await awaitMade(size)) {
      success(value) => console.log(`stored ${value}`);
      failure(status) => console.log(`stored failed ${status}`);
    }
  }
}

async function main(): i32 {
  show("local", inLocal);
  show("return", inReturn);
  show("statement", inStatement);
  show("assignment", inAssignment);
  show("deeper", deeper);
  show("method", onMethod);
  show("order", inOrder);
  show("field", inField);
  show("closure", inClosure);
  await showAsync();
  return 0;
}
