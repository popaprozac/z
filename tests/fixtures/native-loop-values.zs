import console from "std/console";

// `for ... else` and `while ... else` where a value goes. A `select` stores
// the loop's value and leaves the loop, past the `else`; the `else` block
// runs only when the loop ends by itself, including after zero passes.
// Whatever the body declared is released on the way out.

class Marker {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

struct Entry { name: String; count: i32; }

enum Lookup { found i32, missing }

function firstEven(in values: Array<i32>): Option<i32> {
  const found: Option<i32> = for (const value of values) {
    if (value % 2 == 0) {
      select Option.some(value);
    }
  } else {
    select Option.none;
  };
  return found;
}

// An owned value: the selected String moves into the binding.
function firstLong(in names: Array<String>): String {
  const picked = for (const name of names) {
    const marker = new Marker({ label: `pass ${name}` });
    if (name.byteLength < 4) continue;
    const decorated = `<${name}>`;
    select decorated;
  } else {
    const fallback = new Marker({ label: "fallback" });
    select "none";
  };
  return picked;
}

// `while`, a mutable binding, and a body that changes outer state.
function countdown(start: i32): i32 {
  let remaining = start;
  let reached = while (remaining > 0) {
    remaining = remaining - 3;
    if (remaining == 1) {
      select remaining * 100;
    }
  } else {
    select remaining;
  };
  reached = reached + 1;
  return reached;
}

// A `select` in the arm of a `match` statement leaves the loop.
function firstFound(in lookups: Array<Lookup>): i32 {
  const value = for (const lookup of lookups) {
    match (lookup) {
      found(number) => {
        if (number > 10) {
          select number;
        }
      }
      missing => {}
    }
  } else {
    select -1;
  };
  return value;
}

// An object pattern, and `return` from inside the loop.
function totalUntil(in entries: Array<Entry>, in stop: String): i32 {
  let total = 0;
  const stopped = for (const { name, count } of entries) {
    if (count < 0) return -1;
    total = total + count;
    if (name == stop) {
      select true;
    }
  } else {
    select false;
  };
  return stopped ? total : 0;
}

// The `else` block runs its own statements before its value.
function describe(in values: Array<i32>, strict: boolean): String {
  const text = for (const value of values) {
    if (value > 100) {
      select `big ${value}`;
    }
  } else {
    const count = values.length;
    const counted = `none of ${count}`;
    select strict ? counted : "none";
  };
  return text;
}

enum Failure { negative }

function checked(value: i32): i32 throws Failure {
  if (value < 0) throw Failure.negative;
  return value * 2;
}

// A selected value may propagate a failure, and may hold one inside it. An
// `else` block may return or throw instead of giving a value; the loop's
// type is then the one its `select` statements give.
function firstAbove(in values: Array<i32>, floor: i32): i32 throws Failure {
  const found = for (const value of values) {
    if (value > floor) {
      select value;
    }
  } else {
    throw Failure.negative;
  };
  return found + 1000;
}

function firstChecked(in values: Array<i32>, floor: i32): i32 throws Failure {
  const doubled = for (const value of values) {
    if (value > floor) {
      select try checked(value - 4);
    }
  } else {
    return -1;
  };
  const padded = for (const value of values) {
    if (value == floor) {
      select 100 + (try checked(value));
    }
  } else {
    select 1 + (try checked(floor));
  };
  return doubled + padded;
}

// Inside another loop, the `else` block may leave or continue that loop. It
// releases what the outer pass declared, and what it declared itself.
function scan(in rows: Array<i32>, in values: Array<i32>): i32 {
  let total = 0;
  for (const row of rows) {
    const held = new Marker({ label: `row ${row}` });
    const text = `row text ${row}`;
    const found = for (const value of values) {
      if (value == row) {
        select value;
      }
    } else {
      const spare = new Marker({ label: `spare ${row}` });
      if (row == 2) continue;
      if (row == 6) break;
      select 0;
    };
    console.log(`${text} found ${found}`);
    total = total + found;
  }
  return total;
}

function main(): i32 {
  let values = Array<i32>();
  values.push(1);
  values.push(3);
  values.push(4);
  values.push(8);
  const even = match (firstEven(values)) {
    some(value) => value;
    none => 0;
  };
  const empty = Array<i32>();
  const absent = match (firstEven(empty)) {
    some(value) => value;
    none => -1;
  };
  console.log(`even ${even} ${absent}`);

  let names = Array<String>();
  names.push("al");
  names.push("bea");
  names.push("carol");
  names.push("dmitri");
  const long = firstLong(names);
  console.log(`long ${long}`);
  let short = Array<String>();
  short.push("x");
  const fallback = firstLong(short);
  console.log(`long ${fallback}`);

  console.log(`countdown ${countdown(7)} ${countdown(6)}`);

  let lookups = Array<Lookup>();
  lookups.push(Lookup.missing);
  lookups.push(Lookup.found(4));
  lookups.push(Lookup.found(40));
  lookups.push(Lookup.found(50));
  console.log(`found ${firstFound(lookups)}`);

  let entries = Array<Entry>();
  entries.push(Entry({ name: "a", count: 2 }));
  entries.push(Entry({ name: "b", count: 5 }));
  entries.push(Entry({ name: "c", count: 9 }));
  console.log(`total ${totalUntil(entries, "b")} ${totalUntil(entries, "z")}`);
  entries.push(Entry({ name: "d", count: -1 }));
  console.log(`total ${totalUntil(entries, "z")}`);

  let rows = Array<i32>();
  rows.push(1);
  rows.push(2);
  rows.push(5);
  rows.push(6);
  rows.push(4);
  const scanned = scan(rows, values);
  console.log(`scan ${scanned}`);

  for (const floor of rows) {
    const outcome = attempt firstChecked(values, floor);
    match (outcome) {
      success(value) => console.log(`checked ${floor}: ${value}`);
      failure(_) => console.log(`checked ${floor}: failed`);
    }
  }
  const above = attempt firstAbove(values, 3);
  const beyond = attempt firstAbove(values, 30);
  match (above) {
    success(value) => console.log(`above ${value}`);
    failure(_) => console.log("above failed");
  }
  match (beyond) {
    success(value) => console.log(`beyond ${value}`);
    failure(_) => console.log("beyond failed");
  }
  values.push(-9);
  const late = attempt firstChecked(values, 9);
  match (late) {
    success(value) => console.log(`checked late: ${value}`);
    failure(_) => console.log("checked late: failed");
  }
  values.pop();

  const described = describe(values, true);
  const loose = describe(values, false);
  values.push(500);
  const big = describe(values, true);
  console.log(`${described}, ${loose}, ${big}`);
  return 0;
}
