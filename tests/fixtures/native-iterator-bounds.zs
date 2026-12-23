import console from "std/console";
import { Generator, Iterator as Steps } from "std/iteration";

// `Iterator<T>` as a bound: a generic function takes any type that declares
// the trait, and a `Generator<T>`, and steps it with a loop or with `next`.

struct Countdown implements Steps<i32> {
  current: i32;

  function next(inout this): Option<i32> {
    if (this.current == 0) return Option.none;
    this.current = this.current - 1;
    return Option.some(this.current + 1);
  }
}

// Only the member that takes nothing answers the trait.
struct Skipper implements Steps<i32> {
  at: i32;

  overload function next(inout this, by: i32): Option<i32> {
    this.at = this.at + by;
    return Option.some(-1);
  }

  overload function next(inout this): Option<i32> {
    if (this.at >= 6) return Option.none;
    this.at = this.at + 2;
    return Option.some(this.at);
  }
}

class Ticket implements Steps<i32> {
  left: i32;

  function next(inout this): Option<i32> {
    if (this.left == 0) return Option.none;
    this.left = this.left - 1;
    return Option.some(10);
  }
}

struct Repeat<T> implements Steps<T> {
  value: T;
  left: i32;

  function next(inout this): Option<T> {
    if (this.left == 0) return Option.none;
    this.left = this.left - 1;
    return Option.some(copy this.value);
  }
}

function numbers(count: i32): Generator<i32> {
  let index = 0;
  while (index < count) {
    index = index + 1;
    yield index;
  }
}

function words(): Generator<String> {
  yield "one";
  yield "two";
}

function sum<I: Steps<i32>>(inout source: I): i32 {
  let total = 0;
  for (const value of inout source) {
    total = total + value;
  }
  return total;
}

function first<I: Steps<i32>>(inout source: I): i32 {
  return match (source.next()) {
    some(value) => value;
    none => -1;
  };
}

// Takes the iterator, and stops before it is spent.
function upTo<I: Steps<i32>>(source: I, limit: i32): i32 {
  let steps = move source;
  let total = 0;
  for (const value of inout steps) {
    if (total + value > limit) break;
    total = total + value;
  }
  return total;
}

// The elements own storage; each pass releases its own.
function join<I: Steps<String>>(inout source: I): String {
  let text = "";
  for (const word of inout source) {
    text = `${text}[${word}]`;
  }
  return text;
}

function count<T, I: Steps<T>>(inout source: I, sample: T): i32 {
  let total = 0;
  for (const _value of inout source) {
    total = total + 1;
  }
  return total;
}

struct Doubled<I: Steps<i32>> implements Steps<i32> {
  source: I;

  function next(inout this): Option<i32> {
    return match (this.source.next()) {
      some(value) => Option.some(value * 2);
      none => Option.none;
    };
  }
}

function main(): i32 {
  let countdown = Countdown({ current: 4 });
  let skipper = Skipper({ at: 0 });
  let ticket = new Ticket({ left: 3 });
  let repeat = Repeat<i32>({ value: 7, left: 3 });
  let generated = numbers(4);
  console.log(`first ${first(inout countdown)} ${first(inout skipper)} ${first(inout ticket)} ${first(inout repeat)} ${first(inout generated)}`);
  console.log(`sum ${sum(inout countdown)} ${sum(inout skipper)} ${sum(inout ticket)} ${sum(inout repeat)} ${sum(inout generated)}`);
  console.log(`spent ${sum(inout countdown)} ${sum(inout generated)} ${first(inout generated)}`);

  console.log(`up to ${upTo(Countdown({ current: 5 }), 9)} ${upTo(numbers(9), 9)} ${upTo(new Ticket({ left: 9 }), 25)}`);

  let named = Repeat<String>({ value: "again", left: 2 });
  let spoken = words();
  console.log(`join ${join(inout named)} ${join(inout spoken)}`);

  let counted = Repeat<String>({ value: "x", left: 5 });
  console.log(`count ${count(inout counted, "")}`);

  let doubled = Doubled<Countdown>({ source: Countdown({ current: 3 }) });
  let wrapped = Doubled<Generator<i32>>({ source: numbers(3) });
  console.log(`doubled ${sum(inout doubled)} ${sum(inout wrapped)}`);

  // Outside a generic body: a class, and a generic type that owns storage.
  const kept = new Ticket({ left: 2 });
  let total = 0;
  for (const value of inout kept) {
    total = total + value;
  }
  let echoes = Repeat<String>({ value: "echo", left: 2 });
  for (const echo of inout echoes) {
    console.log(`${echo} ${total}`);
  }
  return 0;
}
