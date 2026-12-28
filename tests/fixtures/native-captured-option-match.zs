import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

// A closure that can run again keeps what it captured: a `match` by value on a
// captured Option takes a reference of its own.
class Count {
  value: i32;
  deinit { console.log(`released ${this.value}`); }
}

function reader(source: Option<() => i32>): () => i32 {
  return move (): i32 => {
    match (source) {
      some(read) => return read();
      none => return 0;
    }
  };
}

function holder(source: Option<Count>): () => i32 {
  return move (): i32 => match (source) { some(count) => count.value; none => 0 - 1; };
}

// The arm may keep the payload, or move it on.
function giver(source: Option<Count>): () => Option<Count> {
  return move (): Option<Count> => {
    match (source) {
      some(count) => return Option.some(count);
      none => return Option.none;
    }
  };
}

function taken(count: Count): i32 { return count.value; }

function mover(source: Option<Count>): () => i32 {
  return move (): i32 => {
    match (source) {
      some(count) => { return taken(move count); }
      none => { return 0; }
    }
  };
}

function looping(source: Option<Count>): () => i32 {
  return move (): i32 => {
    let total = 0;
    let turn = 0;
    while (turn < 3) {
      match (source) {
        some(count) => { total = total + count.value; }
        none => {}
      }
      turn = turn + 1;
    }
    return total;
  };
}

function nested(source: Option<Count>): () => i32 {
  return move (): i32 => {
    const inner = move (): i32 => match (source) { some(count) => count.value * 2; none => 0; };
    return inner() + inner();
  };
}

// The closure's copy can be given another value.
function draining(source: Option<Count>): () => i32 {
  let left = source;
  return move (): i32 => {
    let seen = 0;
    match (left) {
      some(count) => { seen = count.value; }
      none => {}
    }
    left = Option.none;
    return seen;
  };
}

function calls(): void {
  const count = new Count({ value: 7 });
  const shown = count;
  const read = reader(Option.some(move (): i32 => shown.value));
  console.log(`read ${read()} ${read()} ${read()}`);
  const hold = holder(Option.some(count));
  console.log(`hold ${hold()} ${hold()} ${hold()}`);
}

function keeps(): void {
  const give = giver(Option.some(new Count({ value: 8 })));
  const first = give();
  const second = give();
  match (in first) { some(count) => console.log(`gave ${count.value}`); none => {} }
  match (in second) { some(count) => console.log(`gave ${count.value}`); none => {} }
  const twice = nested(Option.some(new Count({ value: 9 })));
  console.log(`nested ${twice()} ${twice()}`);
}

function drains(): void {
  const drain = draining(Option.some(new Count({ value: 10 })));
  console.log(`drained ${drain()} ${drain()}`);
}

function moves(): void {
  const on = mover(Option.some(new Count({ value: 12 })));
  console.log(`moved ${on()} ${on()}`);
  const loop = looping(Option.some(new Count({ value: 13 })));
  console.log(`looped ${loop()} ${loop()}`);
}

// The arm holds its reference across the wait.
async function waits(): i32 {
  const source = Option.some(new Count({ value: 14 }));
  const wait = async move (): i32 => {
    match (source) {
      some(count) => { await delay(1); return count.value; }
      none => { return 0; }
    }
  };
  const first = await wait();
  const second = await wait();
  return first + second;
}

async function main(): i32 {
  calls();
  keeps();
  drains();
  moves();
  const waited = await waits();
  console.log(`waited ${waited}`);
  const empty = holder(Option.none);
  console.log(`empty ${empty()} ${empty()}`);
  const work: Option<@thread(any) () => i32> = Option.some(move (): i32 => 11);
  const worker = thread.spawn(move (): i32 => {
    match (work) {
      some(run) => return run();
      none => return 0;
    }
  });
  const found = await worker;
  console.log(`worker ${found}`);
  return 0;
}
