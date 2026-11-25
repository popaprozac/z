import console from "std/console";

// `select` gives its value to the nearest enclosing value construct and
// leaves it, from wherever it sits in that construct's own statements: a
// guard in an `if` value's branch, a loop's `else` block, or a plain loop
// inside a loop value. What the construct declared so far is released on
// the way out. Stage 0 rejects each of these, so the output is recorded.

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
  return 0;
}
