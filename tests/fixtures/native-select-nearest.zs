import console from "std/console";

// `select` gives its value to the nearest enclosing value construct and
// leaves it, from wherever it sits in that construct's own statements: a
// guard in an `if` value's branch, a loop's `else` block, a plain loop
// inside a loop value, or a guard in a match arm's block or an `unsafe` block.
// What the construct declared so far is released on the way out. Stage 0
// rejects each of these, so the output is recorded.

class Marker {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

struct Cell { ok: boolean; id: i32; }

// Guard clauses in a branch: each `select` gives the `if` its value.
function role(active: boolean, admin: boolean, owner: boolean): String {
  const label = if (active) {
    const marker = new Marker({ label: "active" });
    if (admin) {
      const inner = new Marker({ label: "admin" });
      select "admin";
    }
    if (owner) { select `owner of ${marker.label}`; }
    select "member";
  } else {
    select "guest";
  };
  return label;
}

// The same as a returned value.
function grade(points: i32): i32 {
  return if (points > 50) {
    if (points > 90) { select 3; }
    if (points > 70) { select 2; }
    select 1;
  } else {
    select 0;
  };
}

// Inside a loop value, a branch's `select` answers the `if`, not the loop.
function weights(in values: Array<i32>): i32 {
  const found = for (const value of values) {
    const marker = new Marker({ label: `pass ${value}` });
    const weight = if (value > 2) {
      if (value == 4) { select -1; }
      select value * 10;
    } else {
      select value;
    };
    if (weight < 0) { select value; }
  } else {
    select 0;
  };
  return found;
}

// A nested search: the `select` answers the loop value from the inner loop.
function firstOk(in rows: Array<Array<Cell>>): i32 {
  const found = for (const row of rows) {
    const marker = new Marker({ label: "row" });
    for (const cell of row) {
      const inner = new Marker({ label: `cell ${cell.id}` });
      if (cell.ok) { select cell.id; }
    }
  } else {
    const spare = new Marker({ label: "spare" });
    if (rows.length == 0) { select -2; }
    select -1;
  };
  return found;
}

// A branch may leave the loop around the `if` instead of giving a value, and
// a branch's last statement may hold the selects.
function sumUntil(in values: Array<i32>): i32 {
  let total = 0;
  for (const value of values) {
    const marker = new Marker({ label: `step ${value}` });
    const step = if (value == 3) {
      continue;
    } else if (value == 8) {
      break;
    } else {
      if (value > 2) {
        select value * 100;
      } else {
        select value;
      }
    };
    total = total + step;
  }
  return total;
}

struct Job { id: i32; marker: Marker; }

enum Work {
  run Job,
  wait i32,
  idle,
}

enum Note {
  text String,
  held Marker,
  count i32,
  none,
}

enum Kind { one, two, three }
enum Failure { broken }

function job(id: i32): Work {
  return Work.run({ id, marker: new Marker({ label: `job ${id}` }) });
}

function checked(value: i32): i32 throws Failure {
  if (value < 0) { throw Failure.broken; }
  return value * 2;
}

// Guard clauses in a match arm: each `select` gives the arm its value and
// leaves the arm's block. The arm then releases its payload as it always does.
function priority(work: Work): String {
  const label = match (work) {
    run({ id }) => {
      const marker = new Marker({ label: `checking ${id}` });
      if (id > 90) {
        const inner = new Marker({ label: "urgent" });
        select "urgent";
      }
      if (id > 50) { select `soon ${id}`; }
      select "later";
    }
    wait(ticks) => {
      if (ticks == 0) { select "ready"; }
      select "waiting";
    }
    idle => "idle";
  };
  return label;
}

// The same as a returned value.
function cost(work: Work): i32 {
  return match (work) {
    run({ id }) => {
      const marker = new Marker({ label: `costing ${id}` });
      if (id > 90) { select 3; }
      select 1;
    }
    wait(ticks) => {
      if (ticks > 5) { select ticks; }
      select 0;
    }
    idle => -1;
  };
}

// An owned payload: an early `select` leaves it to the arm, which releases
// it; the last `select` may still move it out. A wildcard arm releases the
// whole subject.
function title(note: Note, short: boolean): String {
  const result = match (note) {
    text(body) => {
      if (short) { select "short"; }
      select move body;
    }
    held(marker) => {
      if (short) { select `held ${marker.label}`; }
      select "held";
    }
    _ => {
      const marker = new Marker({ label: "untitled" });
      if (short) { select "none"; }
      select "nothing";
    }
  };
  return result;
}

// A borrowed match: the subject keeps its payload.
function peek(in note: Note): i32 {
  const size = match (in note) {
    text(body) => {
      if (body.byteLength > 3) { select 100; }
      select i32(body.byteLength);
    }
    count(n) => {
      if (n > 1) { select n; }
      select 1;
    }
    _ => 0;
  };
  return size;
}

// An arm's last statement may hold the selects, and a loop in an arm is left
// by the arm's `select`.
function scan(kind: Kind, in values: Array<i32>): i32 {
  const found = match (kind) {
    one => {
      for (const value of values) {
        const marker = new Marker({ label: `scan ${value}` });
        if (value > 2) { select value; }
      }
      select -1;
    }
    two => {
      if (values.length > 2) {
        select 20;
      } else {
        select 2;
      }
    }
    three => 3;
  };
  return found;
}

// Inside a loop value, an arm's `select` answers the arm, not the loop.
function firstHeavy(in kinds: Array<Kind>): i32 {
  const found = for (const kind of kinds) {
    const marker = new Marker({ label: "weighing" });
    const weight = match (kind) {
      one => {
        if (kinds.length > 9) { select 100; }
        select 1;
      }
      two => 2;
      three => {
        if (kinds.length > 1) { select 30; }
        select 3;
      }
    };
    if (weight > 9) { select weight; }
  } else {
    select 0;
  };
  return found;
}

// Inside a plain loop, an arm may leave the loop, continue it, or give a
// value.
function total(in kinds: Array<Kind>): i32 {
  let sum = 0;
  for (const kind of kinds) {
    const marker = new Marker({ label: "turn" });
    const step = match (kind) {
      one => {
        if (sum > 100) { break; }
        if (sum > 5) { select 50; }
        select 1;
      }
      two => {
        if (sum == 1) { continue; }
        select 10;
      }
      three => 100;
    };
    sum = sum + step;
  }
  return sum;
}

// A match value inside an expression: its arms select the same way.
function twice(kind: Kind, big: boolean): i32 {
  return 2 * match (kind) {
    one => {
      if (big) { select 100; }
      select 1;
    }
    two => 2;
    three => 3;
  };
}

// An arm that ends by leaving the function still gives a value early, and
// one whose last statement only leaves gives none.
function early(work: Work): i32 throws Failure {
  const value = match (work) {
    run({ id }) => {
      const marker = new Marker({ label: `early ${id}` });
      if (id > 0) { select id; }
      return -5;
    }
    wait(ticks) => {
      if (ticks > 0) { return ticks; } else { throw Failure.broken; }
    }
    idle => 0;
  };
  return value + 1000;
}

// A `try` in an early `select` propagates as any `try` does.
function doubled(kind: Kind, value: i32): i32 throws Failure {
  const result = match (kind) {
    one => {
      const marker = new Marker({ label: "doubling" });
      if (value != 0) { select try checked(value); }
      select 0;
    }
    two => 2;
    three => 3;
  };
  return result + 1;
}

// A `match` statement inside an arm's block is not a value: its arms'
// selects answer the arm. The arms of a nested match value answer that match.
function nested(kind: Kind, inner: Kind): i32 {
  const result = match (kind) {
    one => {
      match (inner) {
        one => { select 11; }
        two => { select 12; }
        three => {}
      }
      const step = match (inner) {
        three => {
          if (kind == Kind.one) { select 5; }
          select 6;
        }
        _ => 0;
      };
      select 13 + step;
    }
    two => 2;
    three => 3;
  };
  return result;
}

function either<T>(kind: Kind, first: T, second: T): T {
  const picked = match (kind) {
    one => {
      if (kind == Kind.one) { select first; }
      select second;
    }
    _ => second;
  };
  return picked;
}

function show(in name: String, in outcome: Result<i32, Failure>): void {
  match (in outcome) {
    success(value) => console.log(`${name} ${value}`);
    failure(_) => console.log(`${name} failed`);
  }
}

function arms(): void {
  const urgent = priority(job(95));
  const soon = priority(job(60));
  const later = priority(job(5));
  const ready = priority(Work.wait(0));
  const waiting = priority(Work.wait(4));
  const idle = priority(Work.idle);
  console.log(`${urgent} | ${soon} | ${later} | ${ready} | ${waiting} | ${idle}`);
  const dear = cost(job(95));
  const cheap = cost(job(5));
  const slow = cost(Work.wait(9));
  const quick = cost(Work.wait(1));
  const free = cost(Work.idle);
  console.log(`cost ${dear} ${cheap} ${slow} ${quick} ${free}`);

  const short = title(Note.text("a long body"), true);
  const whole = title(Note.text("a long body"), false);
  const named = title(Note.held(new Marker({ label: "first" })), true);
  const held = title(Note.held(new Marker({ label: "second" })), false);
  const none = title(Note.count(3), true);
  const nothing = title(Note.none, false);
  console.log(`${short} | ${whole} | ${named} | ${held} | ${none} | ${nothing}`);
  const long = Note.text("long text");
  const brief = Note.text("ab");
  const many = Note.count(7);
  const longSize = peek(long);
  const briefSize = peek(brief);
  const manySize = peek(many);
  console.log(`peek ${longSize} ${briefSize} ${manySize}`);

  let values = Array<i32>();
  values.push(1);
  values.push(3);
  values.push(4);
  const scanned = scan(Kind.one, values);
  const counted = scan(Kind.two, values);
  const fixed = scan(Kind.three, values);
  console.log(`scan ${scanned} ${counted} ${fixed}`);
  let kinds = Array<Kind>();
  kinds.push(Kind.one);
  kinds.push(Kind.two);
  kinds.push(Kind.two);
  kinds.push(Kind.one);
  kinds.push(Kind.three);
  kinds.push(Kind.one);
  kinds.push(Kind.two);
  const heavy = firstHeavy(kinds);
  console.log(`firstHeavy ${heavy}`);
  const sum = total(kinds);
  console.log(`total ${sum}`);
  const big = twice(Kind.one, true);
  const small = twice(Kind.one, false);
  const other = twice(Kind.two, true);
  console.log(`twice ${big} ${small} ${other}`);

  const kept = attempt early(job(7));
  const left = attempt early(job(0));
  const waited = attempt early(Work.wait(3));
  const broke = attempt early(Work.wait(0));
  show("early", kept);
  show("early", left);
  show("early", waited);
  show("early", broke);
  const ok = attempt doubled(Kind.one, 4);
  const zero = attempt doubled(Kind.one, 0);
  const failed = attempt doubled(Kind.one, -1);
  show("doubled", ok);
  show("doubled", zero);
  show("doubled", failed);

  const inOne = nested(Kind.one, Kind.one);
  const inTwo = nested(Kind.one, Kind.two);
  const inThree = nested(Kind.one, Kind.three);
  console.log(`nested ${inOne} ${inTwo} ${inThree}`);
  const number = either<i32>(Kind.one, 1, 2);
  const firstText = either<String>(Kind.one, "first", "second");
  const secondText = either<String>(Kind.two, "first", "second");
  console.log(`either ${number} ${firstText} ${secondText}`);
}

// An `unsafe` block that runs statements is a value block too: a guard gives
// the value early, and another may leave the function.
function pick(in values: Array<i32>, index: usize): i32 {
  const picked = unsafe {
    const marker = new Marker({ label: `picking ${index}` });
    if (index >= values.length) { return -1; }
    if (index == 0) { select 100; }
    const value = values.uncheckedAt(index);
    select value * 2;
  };
  return picked + 1;
}

// The same as a returned value, and with a value that owns storage.
function middle(in values: Array<i32>): i32 {
  return unsafe {
    const marker = new Marker({ label: "middle" });
    if (values.length < 3) { select 0; }
    select values.uncheckedAt(values.length / 2);
  };
}

function first(in values: Array<i32>): String {
  const text = unsafe {
    const value = values.uncheckedAt(0);
    if (value > 9) { select "large"; }
    select `first ${value}`;
  };
  return text;
}

function unsafeBlocks(): void {
  let values = Array<i32>();
  values.push(4);
  values.push(7);
  values.push(9);
  const outside = pick(values, 5);
  const zero = pick(values, 0);
  const two = pick(values, 2);
  console.log(`pick ${outside} ${zero} ${two}`);
  const mid = middle(values);
  let pair = Array<i32>();
  pair.push(40);
  pair.push(41);
  const none = middle(pair);
  console.log(`middle ${mid} ${none}`);
  const small = first(values);
  const large = first(pair);
  console.log(`${small} | ${large}`);
}

function main(): i32 {
  const admin = role(true, true, false);
  const owner = role(true, false, true);
  const member = role(true, false, false);
  const guest = role(false, true, true);
  console.log(`${admin} | ${owner} | ${member} | ${guest}`);
  console.log(`grade ${grade(95)} ${grade(80)} ${grade(60)} ${grade(10)}`);

  let values = Array<i32>();
  values.push(1);
  values.push(3);
  values.push(4);
  values.push(8);
  const weighed = weights(values);
  console.log(`weights ${weighed}`);
  const summed = sumUntil(values);
  console.log(`sumUntil ${summed}`);

  let rows = Array<Array<Cell>>();
  let first = Array<Cell>();
  first.push(Cell({ ok: false, id: 1 }));
  first.push(Cell({ ok: false, id: 2 }));
  let second = Array<Cell>();
  second.push(Cell({ ok: false, id: 3 }));
  second.push(Cell({ ok: true, id: 4 }));
  second.push(Cell({ ok: true, id: 5 }));
  rows.push(move first);
  rows.push(move second);
  const ok = firstOk(rows);
  console.log(`firstOk ${ok}`);
  const none = Array<Array<Cell>>();
  const empty = firstOk(none);
  console.log(`firstOk ${empty}`);
  arms();
  unsafeBlocks();
  return 0;
}
