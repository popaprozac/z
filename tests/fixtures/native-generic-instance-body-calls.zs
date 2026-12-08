import console from "std/console";

class Holder<T> {
  value: T;
}

function hold<T>(value: T): Holder<T> {
  return new Holder<T>({ value: value });
}

function tally<T>(in holder: Holder<T>): i32 {
  return 1;
}

class Factory {
  made: i32;

  function build<V>(inout this, value: V): Holder<V> {
    this.made = this.made + 1;
    return hold(value);
  }

  static function pass<W>(value: W): W {
    return value;
  }
}

// A generic class's constructor, ordinary methods, and deinit call generic
// functions and methods with the class's own type parameter. Only these
// bodies name the instances (hold, build, pass, and tally of i64).
class Shelf<T> {
  kept: Holder<T>;

  constructor(value: T) {
    this.kept = hold(value);
  }

  function restock(factory: Factory, value: T): Holder<T> {
    return factory.build<T>(value);
  }

  function echo(value: T): T {
    return Factory.pass<T>(value);
  }

  deinit {
    const kept = this.kept;
    console.log(`released ${tally(in kept)}`);
  }
}

function main(): i32 {
  let factory = new Factory({ made: 0 });
  const shelf = new Shelf<i64>(5);
  const restocked = shelf.restock(factory, 6);
  console.log(`${shelf.kept.value} ${restocked.value} ${shelf.echo(7)} ${factory.made}`);
  return 0;
}
