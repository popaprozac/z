// What an async function or a generator still reads after it waited: a value a
// lookup found, what a closure lent to a call reads, and a stored closure that
// reads nothing around it or owns what it reads.
import console from "std/console";
import { Map } from "std/collections";
import { Generator } from "std/iteration";
import { thread } from "std/thread";
import { delay } from "std/time";

struct Row {
  name: String;
  count: i32;
}

class Shelf {
  titles: Map<String, String>;
  sizes: Map<String, i32>;
}

function names(): Map<String, String> {
  let found = Map<String, String>();
  found.set("a", "a text long enough to be owned");
  return found;
}

function apply(in change: (value: i32) => i32): i32 {
  return change(4);
}

function describe(in write: (value: i32) => String): String {
  return write(4);
}

async function foundText(): void {
  const texts = names();
  match (texts.get("a")) {
    some(text) => {
      await delay(1);
      console.log(text);
    }
    none => {}
  }
  match (texts.get("b")) {
    some(other) => console.log(other);
    none => {
      await delay(1);
      console.log("none");
    }
  }
}

async function foundRow(in rows: Map<i32, Row>, in sizes: Map<String, i64>): void {
  match (rows.get(1)) {
    some(row) => {
      match (sizes.get("wide")) {
        some(size) => {
          await delay(1);
          const line = `${row.name} ${row.count} ${size}`;
          console.log(line);
        }
        none => {}
      }
    }
    none => {}
  }
}

// The shelf has other holders, so only what was copied outlives the wait.
async function onShelf(shelf: Shelf): void {
  match (shelf.titles.get("a")) {
    some(title) => {
      const kept = copy title;
      await delay(1);
      console.log(kept);
    }
    none => {}
  }
  match (shelf.sizes.get("a")) {
    some(size) => {
      await delay(1);
      const line = `size ${size}`;
      console.log(line);
    }
    none => {}
  }
}

async function untilSecond(): void {
  const texts = names();
  let turn: i32 = 0;
  while (turn < 5) {
    turn = turn + 1;
    match (texts.get("a")) {
      some(text) => {
        await delay(1);
        if (turn == 1) continue;
        const line = `${turn} ${text}`;
        console.log(line);
        if (turn == 2) break;
      }
      none => {}
    }
  }
}

function letters(): Generator<i32> {
  const texts = names();
  match (texts.get("a")) {
    some(text) => {
      yield 1;
      console.log(text);
      yield 2;
    }
    none => {}
  }
}

async function lentClosures(): void {
  const factor: i32 = 2;
  const label = "a label long enough to be owned";
  let total: i32 = 0;
  let turn: i32 = 0;
  while (turn < 2) {
    turn = turn + 1;
    const product = apply((value: i32): i32 => value * factor + turn);
    await delay(1);
    const counted = apply((value: i32): i32 => {
      total = total + value;
      return total;
    });
    const text = describe((value: i32): String => `${label} ${value}`);
    await delay(1);
    const line = `${product} ${counted} ${total} ${text}`;
    console.log(line);
  }
}

async function storedClosures(): void {
  const label = "a label long enough to be owned".copyBytes(0, 7);
  const double = (value: i32): i32 => value * 2;
  const length = move (): usize => label.byteLength;
  await delay(1);
  const line = `${double(4)} ${length()}`;
  console.log(line);
}

async function lentInWorkers(): void {
  const factor: i32 = 3;
  const first = thread.spawn(move (): i32 => apply((value: i32): i32 => value * factor));
  const second = thread.spawn(move (): i32 => {
    const inner: i32 = 5;
    return apply((value: i32): i32 => value * inner);
  });
  const third = thread.spawn(async move (): i32 => {
    const inner: i32 = 7;
    const product = apply((value: i32): i32 => value * inner);
    await delay(1);
    return product;
  });
  const line = `${await first} ${await second} ${await third}`;
  console.log(line);
}

async function main(): i32 {
  await foundText();
  let rows = Map<i32, Row>();
  rows.set(1, Row({ name: "a row with a long enough name", count: 3 }));
  let sizes = Map<String, i64>();
  sizes.set("wide", 80);
  await foundRow(rows, sizes);
  let widths = Map<String, i32>();
  widths.set("a", 12);
  await onShelf(new Shelf({ titles: names(), sizes: move widths }));
  await untilSecond();
  for (const letter of letters()) {
    const line = `letter ${letter}`;
    console.log(line);
  }
  await lentClosures();
  await storedClosures();
  await lentInWorkers();
  return 0;
}
