import console from "std/console";

// Overloads that differ only in whether the closure they take can fail.

struct Late { code: i32; }

overload function measure<T>(in name: String, in body: () => T): T {
  console.log(`${name}: plain`);
  return body();
}
overload function measure<T, E>(in name: String, in body: () => T throws E): T throws E {
  console.log(`${name}: throws`);
  return try body();
}

overload function ask(in body: () => i32): i32 { return body(); }
overload function ask(in body: () => i32 throws Late): i32 throws Late { return 100 + try body(); }

class Clock {
  ticks: i32;

  constructor() { this.ticks = 10; }

  overload function time(body: () => i32): i32 { return this.ticks + body(); }
  overload function time(body: () => i32 throws Late): i32 throws Late { return this.ticks + 100 + try body(); }
}

function calm(): i32 { return 1; }
function read(code: i32): i32 throws Late {
  if (code > 5) throw Late({ code });
  return code;
}

// The type its result must have settles `T`, and leaves `E` open.
function returned(): i32 { return measure("returned", () => 3); }

function run(): void throws Late {
  const found = measure("bound", () => 3);
  const typed: i32 = measure("typed", () => 4);
  const marked = try measure("marked", (): i32 throws Late => try read(5));
  console.log(`${found} ${typed} ${returned()} ${marked}`);

  // A closure's own `throw` or `try` says that it can fail.
  const a = ask(calm);
  const b = ask(() => 2);
  const c = try ask(() => try read(3));
  const d = try ask(() => {
    if (a > 5) throw Late({ code: a });
    return 4;
  });
  // What fails inside another closure, or under `attempt`, stays there.
  const e = ask(() => {
    const inner = (): i32 throws Late => try read(9);
    return match (attempt inner()) {
      success(value) => value;
      failure(late) => late.code;
    };
  });
  // One in a match arm is the closure's own.
  const f = try ask(() => match (attempt read(9)) {
    success(value) => value;
    failure(late) => try read(late.code - 4);
  });
  console.log(`${a} ${b} ${c} ${d} ${e} ${f}`);

  const clock = new Clock();
  const g = clock.time(() => 5);
  const h = try clock.time(() => try read(5));
  console.log(`${g} ${h}`);

  const late = try ask(() => try read(7));
  console.log(`not reached ${late}`);
}

function main(): i32 {
  match (attempt run()) {
    success => console.log("done");
    failure(late) => console.log(`late ${late.code}`);
  }
  return 0;
}
