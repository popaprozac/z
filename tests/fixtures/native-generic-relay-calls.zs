import console from "std/console";

class Holder<T> {
  value: T;
}

function identity<T>(value: T): T {
  return value;
}

function hold<T>(value: T): Holder<T> {
  return new Holder<T>({ value: value });
}

// The caller's type parameter is named differently from the callee's.
function relay<U>(value: U): U {
  return identity(value);
}

function relayExplicit<U>(value: U): U {
  return identity<U>(value);
}

function relayHold<U>(value: U): Holder<U> {
  return hold(value);
}

class Factory {
  made: i32;

  function build<V>(inout this, value: V): Holder<V> {
    this.made = this.made + 1;
    return hold(value);
  }

  static function pass<W>(value: W): W {
    return relay(value);
  }
}

function main(): i32 {
  const a = relay(2.5);
  const b = relayExplicit("text");
  const c = relayHold(7);
  let factory = new Factory({ made: 0 });
  const d = factory.build("built");
  const e = Factory.pass(9);
  console.log(`${a} ${b} ${c.value} ${d.value} ${e} ${factory.made}`);
  return 0;
}
