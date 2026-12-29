import counter from "native-cpp-throws.hpp";
import console from "std/console";

// A result that carries nothing, and an Option that holds nothing: C++ literals
// that leave a field out.
function check(value: i32): void throws String {
  if (value > 2) throw `${value} is too much`;
}

function even(value: i32): Option<i32> {
  return value % 2 == 0 ? Option.some(value) : Option<i32>.none;
}

function main(): i32 {
  const values = Array<i32>(1, 2);
  for (const value of values) {
    const next: i32 = counter.meter.next(value);
    match (attempt check(next)) {
      success => { console.log(`${next} is fine`); }
      failure(reason) => { console.log(reason); }
    }
    match (even(next)) {
      some(half) => { console.log(`${half} is even`); }
      none => { console.log(`${next} is odd`); }
    }
  }
  return 0;
}
