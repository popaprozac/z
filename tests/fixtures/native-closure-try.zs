import console from "std/console";

struct Failure {
  code: i32;
}

function half(value: i32): i32 throws Failure {
  if (value % 2 != 0) throw Failure({ code: value });
  return value / 2;
}

function name(value: i32): String throws Failure {
  if (value < 0) throw Failure({ code: value });
  return `n${value}`;
}

function measure(in text: String): i32 throws Failure {
  if (text.byteLength > 4) throw Failure({ code: i32(text.byteLength) });
  return i32(text.byteLength);
}

function keep(text: String): i32 throws Failure {
  if (text.byteLength > 3) throw Failure({ code: i32(text.byteLength) });
  return i32(text.byteLength);
}

function describe(value: i32): String {
  return `d${value}`;
}

function apply(in run: (value: i32) => i32 throws Failure, value: i32): String {
  return match (attempt run(value)) {
    success(result) => `ok ${result}`;
    failure(error) => `fail ${error.code}`;
  };
}

function count(outcome: Result<i32, Failure>): String {
  return match (outcome) {
    success(value) => `ok ${value}`;
    failure(error) => `fail ${error.code}`;
  };
}

function report(outcome: Result<String, Failure>): String {
  return match (outcome) {
    success(text) => text;
    failure(error) => `fail ${error.code}`;
  };
}

// An expression-bodied closure propagates with `try` as its block form
// `{ return <body>; }` does: at the root, twice in one expression, inside a
// call argument or a conditional arm, with a String result, consuming its
// by-value parameter, and with borrowed or moved captures.
function main(): i32 {
  const prefix = `pre`;
  const owned = `owned`;
  const root: (text: String) => i32 throws Failure = (text: String): i32 throws Failure => try measure(in text);
  const both: (left: i32, right: i32) => i32 throws Failure = (left: i32, right: i32): i32 throws Failure => try half(left) + try half(right);
  const inner: (value: i32) => String throws Failure = (value: i32): String throws Failure => describe(try half(value));
  const moved: (value: i32) => i32 throws Failure = move (value: i32): i32 throws Failure => try half(value) + i32(owned.byteLength);
  const named: (value: i32) => String throws Failure = (value: i32): String throws Failure => try name(value);
  const consume: (text: String) => i32 throws Failure = (text: String): i32 throws Failure => try keep(text);
  const choose: (value: i32) => i32 throws Failure = (value: i32): i32 throws Failure => value > 0 ? try half(value) : 0;
  const a = count(attempt root(`abc`));
  const b = count(attempt root(`abcdef`));
  const c = count(attempt both(4, 6));
  const d = count(attempt both(4, 7));
  console.log(`${a} ${b} ${c} ${d}`);
  const e = report(attempt inner(8));
  const f = report(attempt inner(9));
  const g = report(attempt named(5));
  const h = report(attempt named(-1));
  console.log(`${e} ${f} ${g} ${h}`);
  const i = apply((value: i32): i32 throws Failure => try half(value) + i32(prefix.byteLength), 10);
  const j = apply((value: i32): i32 throws Failure => try half(value) + i32(prefix.byteLength), 11);
  const k = apply(moved, 12);
  const l = apply(moved, 13);
  const m = apply((value: i32): i32 throws Failure => try half(value) * 3, 14);
  console.log(`${i} ${j} ${k} ${l} ${m}`);
  const n = count(attempt consume(`ab`));
  const o = count(attempt consume(`abcdef`));
  const p = count(attempt choose(4));
  const q = count(attempt choose(5));
  const r = count(attempt choose(-1));
  console.log(`${n} ${o} ${p} ${q} ${r}`);
  return 0;
}
