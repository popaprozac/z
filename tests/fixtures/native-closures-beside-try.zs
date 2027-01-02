import console from "std/console";

// A closure with statements or a `try` of its own, in an expression where
// something else runs ahead: another `try`, a `match`, or a branch.
struct Late { code: i32; }

function read(): i32 throws Late { return 4; }
function fail(): i32 throws Late { throw Late({ code: 7 }); }
function double(value: i32): i32 { return value * 2; }

function plain(body: () => i32): i32 { return body(); }
function checked(body: () => i32 throws Late): i32 throws Late { return try body(); }
function lent(in body: () => i32 throws Late): i32 throws Late { return try body(); }

function operands(): i32 throws Late {
  const base = 5;
  const label = `abc`;
  const first = 1 + try checked(() => try read());
  const second = double(try checked((): i32 => { const value = try read(); return value; }));
  const third = plain((): i32 => { return 6; }) + try read();
  const fourth = base + try lent(() => base + try read());
  const fifth = 1 + try checked(move (): i32 throws Late => { console.log(label); return try read(); });
  const text = `${try checked(() => try read())} and ${plain((): i32 => { return 3; })}`;
  console.log(text);
  console.log(`${first} ${second} ${third} ${fourth} ${fifth}`);
  return first;
}

function branches(pick: boolean, found: Option<i32>): i32 throws Late {
  const chosen = 1 + (pick ? try checked(() => try read()) : plain((): i32 => { return 6; }));
  const matched = match (found) {
    some(value) => value + try checked(() => try read());
    none => {
      const rest = 1 + try checked((): i32 => { return 1; });
      select rest;
    }
  };
  const counted = plain((): i32 => { return 10; }) + match (found) { some(value) => value; none => 0; };
  return chosen + matched + counted;
}

function nested(): i32 throws Late {
  const inner = 1 + try checked(() => plain((): i32 => { return 3; }) + try read());
  const deeper = 1 + try checked(() => 1 + try checked(() => try read()));
  return inner + deeper;
}

function stops(): i32 throws Late {
  return 1 + try checked(() => try fail());
}

function say(name: String, in result: Result<i32, Late>): void {
  const text = match (in result) { success(value) => `${name} ${value}`; failure(late) => `${name} late ${late.code}`; };
  console.log(text);
}

function main(): i32 {
  const a = attempt operands();
  say("operands", a);
  const b = attempt branches(true, Option.some(2));
  say("taken", b);
  const c = attempt branches(false, Option.none);
  say("left", c);
  const d = attempt nested();
  say("nested", d);
  const e = attempt stops();
  say("stops", e);
  return 0;
}
