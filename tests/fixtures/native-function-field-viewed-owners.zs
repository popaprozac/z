import console from "std/console";

// A function field called through an owner that is viewed: the result of a
// view-returning method, and the payload `?.` borrows.

function double(value: i32): i32 { return value * 2; }
function negate(value: i32): i32 { return 0 - value; }

struct Runner {
  name: String;
  run: (value: i32) => i32;
}

struct Owner {
  runner: Runner;
  function part(): view Runner { return this.runner; }
}

function build(seed: i32): Runner {
  return Runner({ name: `runner-${seed}`, run: seed % 2 == 0 ? double : negate });
}

function maybe(seed: i32): Option<Runner> {
  if (seed < 0) return Option.none;
  return Option.some(build(seed));
}

function show(in value: Option<i32>): String {
  return match (value) {
    some(number) => `${number}`;
    none => "none";
  };
}

function main(): i32 {
  const owner = Owner({ runner: build(2) });
  const viewed = owner.part().run(4);
  const nested = owner.runner.run(5);

  const made = maybe(3)?.run(4);
  const absent = maybe(-1)?.run(4);
  const stored = maybe(6);
  const viaStored = stored?.run(7);
  const madeText = show(made);
  const absentText = show(absent);
  const storedText = show(viaStored);
  console.log(`${viewed} ${nested} ${madeText} ${absentText} ${storedText}`);
  return 0;
}
