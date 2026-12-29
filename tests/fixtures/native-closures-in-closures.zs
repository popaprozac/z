import console from "std/console";
import objc from "std/objc";
import Foundation from "Foundation/Foundation.h";
import { Mutex } from "std/sync";
import { thread } from "std/thread";

// A closure inside another closure: each one returns its own type, whatever the
// closure or the function around it returns or throws.

enum Trouble {
  small,
  big i32,
}

function name(n: i32): String { return `a name that is long enough to be owned ${n}`; }

function risky(n: i32): i32 throws String {
  if (n > 90) throw name(n);
  return n;
}

function trouble(n: i32): i32 throws Trouble {
  if (n > 90) throw Trouble.big(n);
  return n;
}

// Each inner closure owns a text when it returns, so its result is stored first.
function insideLock(): void {
  const outer = Mutex<i32>(1);
  const inner = Mutex<i32>(4);
  const got = outer.withLock((inout o): i32 => {
    const part = inner.withLock((inout n): f64 => {
      const kept = name(n);
      const value: f64 = 2.75;
      return value;
    });
    const half = (n: i32): f64 => {
      const kept = name(n);
      const value: f64 = 3.5;
      return value;
    };
    console.log(`lock ${part} ${half(1)}`);
    return o;
  });
  outer.withLock((inout o): void => {
    const text = inner.withLock((inout n): String => {
      n = n + 1;
      return name(n);
    });
    if (o > 9) return;
    o = o + 1;
    console.log(`nothing ${text}`);
  });
  console.log(`got ${got}`);
}

function insidePool(n: i32): void {
  const lock = Mutex<i32>(n);
  objc.pool((): void => {
    const early = lock.withLock((inout value): boolean => {
      const kept = name(value);
      return value > 50;
    });
    if (early) return;
    console.log(`pool ${early}`);
  });
  const tried = attempt objc.pool((): i32 throws String => {
    const inner = attempt lock.withLock((inout value): i64 throws String => {
      const kept = name(value);
      const checked = try risky(value);
      return i64(checked) * 5000000000;
    });
    match (inner) {
      success(value) => console.log(`inner ${value}`);
      failure(error) => throw `inner: ${error}`;
    }
    return try risky(n + 60);
  });
  match (tried) {
    success(value) => console.log(`tried ${value}`);
    failure(error) => console.log(`failed ${error}`);
  }
}

// The function throws a String, its pool something else.
function convert(n: i32): i32 throws String {
  const got = attempt objc.pool((): i32 throws Trouble => {
    const kept = name(n);
    const checked = try trouble(n);
    return checked + 1;
  });
  match (got) {
    success(value) => return value;
    failure(error) => match (error) {
      small => return 0;
      big(size) => throw `big ${size}`;
    }
  }
}

function object(n: i32): Foundation.NSMutableString throws String {
  return try objc.pool((): Foundation.NSMutableString throws String => {
    const checked = try risky(n);
    return Foundation.NSMutableString.stringWithString(name(checked));
  });
}

async function insideWorker(n: i32): void {
  const worker = thread.spawn(move (): i32 throws String => {
    const lock = Mutex<i32>(n);
    const text = lock.withLock((inout value): String => {
      value = value + 1;
      const made = name(value);
      return made;
    });
    if (text.byteLength == 0) return 0;
    return try risky(n);
  });
  match (attempt await worker) {
    success(value) => console.log(`worker ${value}`);
    failure(error) => console.log(`worker ${error}`);
  }
}

async function main(): i32 {
  insideLock();
  for (const n of [1, 40, 95]) {
    insidePool(n);
    match (attempt convert(n)) {
      success(value) => console.log(`converted ${value}`);
      failure(error) => console.log(`converted ${error}`);
    }
    match (attempt object(n)) {
      success(text) => console.log(`object ${text.length}`);
      failure(error) => console.log(`object ${error}`);
    }
    await insideWorker(n);
  }
  return 0;
}
