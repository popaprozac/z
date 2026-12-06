import console from "std/console";

struct Computed<T> {
  compute: () => T;
  function get(): T { return this.compute(); }
}

struct Mapper<A, B> {
  input: A;
  map: (value: A) => B;
  function run(): B { return this.map(copy this.input); }
}

function wrap<T>(run: () => T): Computed<T> { return Computed<T>({ compute: run }); }

function apply<A, B>(value: A, map: (value: A) => B): B { return map(value); }

// A closure's signature infers the type parameters its field or parameter
// type mentions: a literal field, a generic call argument, and both of a
// two-parameter literal's parameters.
function main(): i32 {
  const suffix = "!";
  const computed = Computed({ compute: move () => `closure${suffix}` });
  const counted = Computed({ compute: move (): i32 => 41 + 1 });
  const wrapped = wrap(move () => "wrapped");
  const mapper = Mapper({ input: 20, map: move (value: i32): String => `${value * 2}` });
  const applied = apply(5, move (value: i32): i64 => i64(value) * 3);
  console.log(`${computed.get()} ${counted.get()} ${wrapped.get()} ${mapper.run()} ${applied}`);
  return 0;
}
