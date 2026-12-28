import console from "std/console";
import { Mutex } from "std/sync";
import { thread } from "std/thread";

// A callback that runs in place, inside a closure that is kept: it uses what
// that closure captured.

class Signal {
  id: i32;
  deinit { console.log(`released ${this.id}`); }
}

function idOf(signal: Signal): i32 { return signal.id; }

class Counter {
  box: Mutex<i32>;
  step: i32;
  function twice(): i32 {
    const add = (): i32 => {
      return this.box.withLock((inout value): i32 => { value = value + this.step; return value; });
    };
    add();
    return add();
  }
}

function shared(): void {
  const signal = new Signal({ id: 1 });
  const box = Mutex<i32>(1);
  const add = move (): i32 => {
    return box.withLock((inout value): i32 => { value = value + idOf(signal); return value; });
  };
  const handed = move (): i32 => {
    return box.withLock(move (inout value): i32 => { value = value + signal.id; return value; });
  };
  console.log(`shared ${add()} ${add()} ${handed()}`);
}

function expressions(): void {
  const signal = new Signal({ id: 2 });
  const box = Mutex<i32>(1);
  const short = move (step: i32): i32 => box.withLock((inout value): i32 => value + signal.id + step);
  const long = move (step: i32): i32 => box.withLock((inout value): i32 => {
    value = value + signal.id + step;
    return value;
  });
  console.log(`expressions ${short(10)} ${long(10)} ${long(20)}`);
}

function changes(): void {
  const box = Mutex<i32>(1);
  let total = 0;
  let last = new Signal({ id: 3 });
  const add = (id: i32): i32 => {
    return box.withLock((inout value): i32 => {
      total = total + value;
      last = new Signal({ id });
      value = value + 1;
      return value;
    });
  };
  add(4);
  add(5);
  console.log(`changes ${total} ${last.id}`);
}

function nested(): void {
  const signal = new Signal({ id: 6 });
  const outer = Mutex<i32>(1);
  const inner = Mutex<i32>(10);
  const both = move (): i32 => {
    return outer.withLock((inout left): i32 => {
      const read = (): i32 => signal.id;
      left = left + read() + inner.withLock((inout right): i32 => { right = right + signal.id; return right; });
      return left;
    });
  };
  console.log(`nested ${both()} ${both()}`);
}

function texts(): void {
  const text = `kept ${1}`;
  const box = Mutex<String>(`a${1}`);
  const add = move (): String throws String => {
    return try box.withLock((inout value): String throws String => {
      if (value.byteLength > 12) throw `no room for ${text}`;
      value = `${value} ${text}`;
      return copy value;
    });
  };
  match (attempt add()) { success(value) => { console.log(value); } failure(error) => { console.log(error); } }
  match (attempt add()) { success(value) => { console.log(value); } failure(error) => { console.log(error); } }
  match (attempt add()) { success(value) => { console.log(value); } failure(error) => { console.log(error); } }
}

async function workers(): void {
  const box = Mutex<i32>(1);
  const step = 4;
  const run = move (): i32 => {
    const worker = thread.spawn(move (): void => {
      box.withLock((inout value): void => { value = value + step; });
    });
    return box.withLock((inout value): i32 => value * 0);
  };
  console.log(`workers ${run()}`);
}

async function main(): i32 {
  shared();
  expressions();
  changes();
  nested();
  texts();
  const counter = new Counter({ box: Mutex<i32>(1), step: 5 });
  console.log(`receiver ${counter.twice()}`);
  await workers();
  return 0;
}
