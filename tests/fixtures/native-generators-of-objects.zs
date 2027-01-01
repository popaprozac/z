import console from "std/console";
import { AsyncGenerator, Generator, Iterator } from "std/iteration";
import { delay } from "std/time";
import AppKit from "AppKit/AppKit.h";
import Foundation from "Foundation/Foundation.h";

// A generator gives Objective-C objects as it gives any other value, and each
// one goes with its last reference.
function word(length: i32): Foundation.NSMutableString {
  const made = Foundation.NSMutableString.alloc().init();
  let count = 0;
  while (count < length) {
    made.appendString("a");
    count = count + 1;
  }
  return made;
}

struct Entry {
  word: Foundation.NSMutableString;
  name: String;
}

function words(): Generator<Foundation.NSMutableString> {
  yield word(1);
  yield word(2);
}

function counted(): Generator<i32, Foundation.NSMutableString> {
  yield 1;
  return word(3);
}

async function laterWords(): AsyncGenerator<Foundation.NSMutableString> {
  yield word(4);
  await delay(1);
  yield word(5);
}

async function laterCounted(): AsyncGenerator<i32, Foundation.NSMutableString> {
  yield 1;
  await delay(1);
  return word(6);
}

async function failing(): AsyncGenerator<Foundation.NSMutableString, void, String> throws String {
  yield word(7);
  await delay(1);
  throw "no more words";
}

async function entries(): AsyncGenerator<Entry> {
  yield Entry({ word: word(8), name: `entry ${1}` });
  await delay(1);
  yield Entry({ word: word(9), name: `entry ${2}` });
}

struct Growing implements Iterator<Foundation.NSMutableString> {
  length: i32;

  function next(inout this): Option<Foundation.NSMutableString> {
    this.length = this.length + 1;
    if (this.length > 11) return Option.none;
    return Option.some(word(this.length));
  }
}

function readNow(): void {
  for (const item of words()) {
    console.log(`now ${item.length}`);
  }
  let source = words();
  match (source.next()) {
    some(item) => console.log(`first ${item.length}`);
    none => console.log("nothing");
  }
  let steps = counted();
  let waiting = true;
  while (waiting) {
    match (steps.next()) {
      yielded(number) => console.log(`counted ${number}`);
      complete(item) => {
        console.log(`complete ${item.length}`);
        waiting = false;
      }
    }
  }
  let growing = Growing({ length: 9 });
  for (const item of inout growing) {
    console.log(`growing ${item.length}`);
  }
}

async function readFailing(): void throws String {
  try for await (const item of failing()) {
    console.log(`before the failure ${item.length}`);
  }
}

async function readLater(): void {
  for await (const item of laterWords()) {
    await delay(1);
    console.log(`later ${item.length}`);
  }
  for await (const item of laterWords()) {
    console.log(`only ${item.length}`);
    break;
  }
  let source = laterWords();
  const first = await source.next();
  match (first) {
    some(item) => console.log(`next ${item.length}`);
    none => console.log("nothing");
  }
  let steps = laterCounted();
  const number = await steps.next();
  const last = await steps.next();
  match (last) {
    yielded(more) => console.log(`counted ${more}`);
    complete(item) => console.log(`complete ${item.length}`);
  }
  for await (const entry of entries()) {
    console.log(`${entry.name}: ${entry.word.length}`);
  }
}

// A responder goes with its last holder, so it can say when that is.
@thread(main)
class Card extends AppKit.NSResponder {
  private number: i32;

  constructor(number: i32) {
    super.init();
    this.number = number;
  }

  deinit {
    console.log(`released card ${this.number}`);
  }

  function shown(): i32 {
    return this.number;
  }
}

@thread(main)
function cards(): Generator<Card, Card> {
  const kept = new Card(1);
  yield new Card(2);
  yield new Card(3);
  return new Card(kept.shown() + 3);
}

@thread(main)
function readCards(count: i32): void {
  let source = cards();
  let step = 0;
  while (step < count) {
    step = step + 1;
    match (source.next()) {
      yielded(card) => console.log(`card ${card.shown()}`);
      complete(card) => console.log(`ended with card ${card.shown()}`);
    }
  }
  console.log(`read ${count}`);
}

async function main(): i32 {
  readNow();
  await readLater();
  readCards(1);
  readCards(3);
  match (attempt await readFailing()) {
    success => console.log("no failure");
    failure(reason) => console.log(reason);
  }
  return 0;
}
