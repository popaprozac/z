import console from "std/console";

class Box<T> {
  items: Array<T>;
}

// The expected result settles the callee's T before its arguments settle S:
// the inferred order is not the declared one.
function inner<S, T>(box: Box<T>, value: S, work: (value: S) => T): T {
  return work(value);
}

// The caller's type parameters have the callee's names.
function outer<S, T>(value: S, work: (value: S) => T): T {
  const box = new Box<T>({ items: Array<T>() });
  return inner(box, value, work);
}

// Other names, in the other order: the caller's B is the callee's T.
function swapped<B, A>(value: A, work: (value: A) => B): B {
  const box = new Box<B>({ items: Array<B>() });
  return inner(box, value, work);
}

// Four levels, with type arguments written out at one of them.
function top<S, T>(value: S, work: (value: S) => T): T {
  return middle<S, T>(value, work);
}

function middle<T, S>(value: T, work: (value: T) => S): S {
  return outer(value, work);
}

class Maker {
  uses: i32;

  function inner<S, T>(box: Box<T>, value: S, work: (value: S) => T): T {
    return work(value);
  }

  function outer<S, T>(value: S, work: (value: S) => T): T {
    const box = new Box<T>({ items: Array<T>() });
    return this.inner(box, value, work);
  }

  static function make<S, T>(value: S, work: (value: S) => T): T {
    return swapped(value, work);
  }
}

// A generic class's method: the owner's argument, then the method's own.
class Pipe<T> {
  seed: T;

  function apply<S, R>(box: Box<T>, value: S, work: (value: S) => R): R {
    return work(value);
  }

  function run<S, R>(value: S, work: (value: S) => R): R {
    const box = new Box<T>({ items: Array<T>() });
    return this.apply(box, value, work);
  }

  static function start<S, R>(seed: T, value: S, work: (value: S) => R): R {
    const pipe = new Pipe<T>({ seed });
    return pipe.run(value, work);
  }
}

function launch<S, R>(value: S, work: (value: S) => R): R {
  return Pipe.start(i64(1), value, work);
}

function main(): i32 {
  const text = outer(i32(3), (n: i32): String => `got ${n}`);
  const flipped = swapped("ab", (s: String): i64 => i64(s.byteLength) * 10);
  const deep = top(true, (b: boolean): String => `deep ${b}`);
  // Outside generic code too: the declared type settles T first.
  const typed: i64 = outer(i32(7), (n: i32): i64 => i64(n) + 1);
  let maker = new Maker({ uses: 0 });
  const method = maker.outer(i32(4), (n: i32): String => `method ${n}`);
  const made = Maker.make(i32(5), (n: i32): String => `static ${n}`);
  const pipe = new Pipe<String>({ seed: "s" });
  const piped = pipe.run(i32(6), (n: i32): boolean => n > 5);
  const started = launch(i32(8), (n: i32): String => `started ${n}`);
  console.log(`${text} ${flipped} ${deep} ${typed} ${method} ${made} ${piped} ${started}`);
  return 0;
}
