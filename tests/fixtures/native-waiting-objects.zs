// Objective-C objects that an async function or a generator holds while it
// waits: a borrowed parameter, and what a match arm binds. A function lent such
// an object is called by name, as a value, as a method, and through a trait,
// whether it waits or not. A loop that waits reads its item in the list.
import console from "std/console";
import { Map } from "std/collections";
import { Generator } from "std/iteration";
import { delay } from "std/time";
import Foundation from "Foundation/Foundation.h";

trait Adds {
  async function add(in item: Foundation.NSString): usize;
}

class Tally implements Adds {
  items: Foundation.NSMutableArray;

  async function add(in item: Foundation.NSString): usize {
    await delay(1);
    this.items.addObject(item);
    return this.items.count;
  }
}

class Length implements Adds {
  extra: usize;

  async function add(in item: Foundation.NSString): usize {
    return this.extra + item.length;
  }
}

async function size(in list: Foundation.NSArray): usize {
  const before = list.count;
  await delay(1);
  return before + list.count;
}

// Hands on what it was lent.
async function twice(in list: Foundation.NSArray, in label: String): usize {
  const once = await size(list);
  const again = await size(list);
  console.log(label);
  return once + again;
}

async function never(in list: Foundation.NSArray): usize {
  return list.count;
}

function now(in list: Foundation.NSArray): usize {
  return list.count;
}

async function ask(measure: async (in list: Foundation.NSArray) => usize, in list: Foundation.NSArray): usize {
  return await measure(list);
}

function askNow(in measure: (in list: Foundation.NSArray) => usize, in list: Foundation.NSArray): usize {
  return measure(list);
}

async function addTo(adds: Adds, in item: Foundation.NSString): usize {
  const once = await adds.add(item);
  return once + await adds.add(item);
}

function made(count: i32): Option<Foundation.NSMutableArray> {
  if (count == 0) return Option.none;
  const list = Foundation.NSMutableArray.array();
  let index: i32 = 0;
  while (index < count) {
    index = index + 1;
    list.addObject(Foundation.NSString.stringWithString("item"));
  }
  return Option.some(list);
}

function strict(count: i32): Foundation.NSMutableArray throws String {
  match (made(count)) {
    some(list) => return list;
    none => throw "nothing was made";
  }
}

async function matched(): void {
  let count: i32 = 0;
  while (count < 5) {
    count = count + 1;
    match (made(count)) {
      some(list) => {
        if (count == 1) continue;
        await delay(1);
        const line = `list of ${list.count}`;
        console.log(line);
        if (count == 3) break;
      }
      none => {}
    }
  }
}

async function attempted(count: i32): void {
  match (attempt strict(count)) {
    success(list) => {
      await delay(1);
      const line = `made ${list.count}`;
      console.log(line);
    }
    failure(reason) => {
      await delay(1);
      console.log(reason);
    }
  }
}

function counts(): Generator<usize> {
  match (made(2)) {
    some(list) => {
      yield list.count;
      list.removeAllObjects();
      yield list.count;
    }
    none => {}
  }
}

struct Tag {
  number: Foundation.NSNumber;
  name: String;
}

class Rows {
  numbers: Array<Foundation.NSNumber>;

  function grow(inout this, value: i32): void {
    this.numbers.push(Foundation.NSNumber.numberWithInt(value));
  }
}

function numbers(): Array<Foundation.NSNumber> {
  let all = Array<Foundation.NSNumber>();
  all.push(Foundation.NSNumber.numberWithInt(4));
  all.push(Foundation.NSNumber.numberWithInt(5));
  all.push(Foundation.NSNumber.numberWithInt(6));
  return all;
}

async function looped(): void {
  const some = numbers();
  for (const number of some) {
    await delay(1);
    if (number.intValue == 6) break;
    const numberLine = `number ${number.intValue}`;
    console.log(numberLine);
  }
  let tags = Array<Tag>();
  tags.push(Tag({ number: Foundation.NSNumber.numberWithInt(1), name: "a tag with a name on the heap" }));
  tags.push(Tag({ number: Foundation.NSNumber.numberWithInt(2), name: "short" }));
  for (const tag of tags) {
    await delay(1);
    const tagLine = `${tag.name} ${tag.number.intValue}`;
    console.log(tagLine);
  }
  for (const { number, name } of tags) {
    await delay(1);
    const partLine = `${number.intValue} ${name}`;
    console.log(partLine);
  }
  let named = Map<String, Foundation.NSNumber>();
  named.set("seven", Foundation.NSNumber.numberWithInt(7));
  for (const { key, value } of named) {
    await delay(1);
    const namedLine = `${key} ${value.intValue}`;
    console.log(namedLine);
  }
}

// The caller adds to the list while the generator is between two items.
function eachRow(rows: Rows): Generator<i32> {
  for (const number of rows.numbers) {
    yield number.intValue;
  }
}

async function main(): i32 {
  const list = Foundation.NSMutableArray.array();
  list.addObject(Foundation.NSString.stringWithString("one"));
  const label = "twice";
  const total = await twice(list, label);
  const tally = new Tally({ items: list });
  const item = Foundation.NSString.stringWithString("two");
  const added = await tally.add(item);
  const line = `${total} ${added}`;
  console.log(line);
  const waited = await ask(size, list);
  const direct = await ask(never, list);
  const closed = await ask(async (in items: Foundation.NSArray): usize => items.count + 40, list);
  const asked = askNow(now, list);
  const sizes = `${waited} ${direct} ${closed} ${asked}`;
  console.log(sizes);
  const tallied = await addTo(tally, item);
  const length = new Length({ extra: 10 });
  const measured = await length.add(item);
  const summed = await addTo(length, item);
  const sums = `${tallied} ${measured} ${summed}`;
  console.log(sums);
  await matched();
  await attempted(4);
  await attempted(0);
  for (const count of counts()) {
    const counted = `count ${count}`;
    console.log(counted);
  }
  for (const count of counts()) {
    if (count == 2) break;
  }
  await looped();
  let rows = new Rows({ numbers: numbers() });
  let rowTotal: i32 = 0;
  for (const value of eachRow(rows)) {
    if (value < 10) rows.grow(value + 10);
    rowTotal = rowTotal + value;
  }
  const rowLine = `rows ${rowTotal}`;
  console.log(rowLine);
  return 0;
}
