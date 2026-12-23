import console from "std/console";

// `attempt` and `try` on calls through a function value whose type throws,
// held in each place a callee can be: a local, a parameter, a field, `this`,
// an element, and a closure. A local given a function that cannot fail keeps
// its declared `throws` type, so calls through it are throwing calls too.
type Coder = (code: i32) => String throws String;

function strict(code: i32): String throws String {
  if (code > 5) throw `too big ${code}`;
  return `strict ${code}`;
}

function lenient(code: i32): String {
  return `lenient ${code}`;
}

async function fetched(code: i32): String throws String {
  if (code > 5) throw `fetch ${code}`;
  return `fetched ${code}`;
}

struct Holder {
  run: Coder;
}

class Runner {
  run: Coder;

  constructor(run: Coder) {
    this.run = run;
  }

  function attempted(code: i32): Result<String, String> {
    return attempt this.run(code);
  }
}

function report(in label: String, outcome: Result<String, String>): void {
  match (outcome) {
    success(value) => console.log(`${label} ${value}`);
    failure(error) => console.log(`${label} failed ${error}`);
  }
}

function viaParameter(run: Coder, code: i32): Result<String, String> {
  return attempt run(code);
}

function propagated(run: Coder, code: i32): String throws String {
  const value = try run(code);
  return `propagated ${value}`;
}

async function awaited(run: async (code: i32) => String throws String, code: i32): String throws String {
  const value = try await run(code);
  return `awaited ${value}`;
}

async function main(): i32 {
  const named: Coder = strict;
  report("local", attempt named(1));
  report("local", attempt named(6));
  const widened: (code: i32) => String throws String = lenient;
  report("widened", attempt widened(2));
  let reassigned: Coder = widened;
  reassigned = strict;
  report("assigned", attempt reassigned(7));
  report("parameter", viaParameter(strict, 3));
  report("parameter", viaParameter(lenient, 8));
  const holder = Holder({ run: strict });
  report("field", attempt holder.run(4));
  report("field", attempt holder.run(9));
  const runner = new Runner(strict);
  report("this", runner.attempted(5));
  report("this", runner.attempted(10));
  const list = Array<Coder>(strict, lenient);
  report("element", attempt list[0](11));
  report("element", attempt list[1](12));
  const closure: Coder = (code: i32): String => {
    if (code > 5) throw `closure ${code}`;
    return `closure ${code}`;
  };
  report("closure", attempt closure(1));
  report("closure", attempt closure(13));
  const captured = move (code: i32): String throws String => try widened(code);
  report("captured", attempt captured(14));
  report("try", attempt propagated(strict, 2));
  report("try", attempt propagated(strict, 15));
  report("try widened", attempt propagated(widened, 16));
  const later: async (code: i32) => String throws String = fetched;
  report("async", attempt await later(3));
  report("async", attempt await later(17));
  report("async try", attempt await awaited(later, 4));
  report("async try", attempt await awaited(fetched, 18));
  return 0;
}
