import console from "std/console";

class Scheduler {
  ticks: i32;

  static function manual(): Scheduler {
    return new Scheduler({ ticks: 0 });
  }

  static function every(ticks: i32): Scheduler {
    return new Scheduler({ ticks: ticks });
  }
}

function seed(): i32 {
  return 2;
}

struct Limits {
  low: i32 = 1;
  high: i32 = Limits.ceiling();

  static function ceiling(): i32 {
    return 10;
  }
}

// A default may call a static method, build a class, or build another struct.
struct Options {
  scheduler: Scheduler = Scheduler.manual();
  fast: Scheduler = Scheduler.every(5);
  limits: Limits = Limits();
  fresh: Scheduler = new Scheduler({ ticks: 3 });
}

// The same in a generic struct, beside a default that depends on T.
struct Bag<T> {
  items: Array<T> = Array<T>();
  count: i32 = seed() + 1;
  scheduler: Scheduler = Scheduler.manual();
}

function fill<U>(value: U): Bag<U> {
  let bag = Bag<U>({});
  bag.items.push(value);
  return bag;
}

function main(): i32 {
  const options = Options();
  console.log(`${options.scheduler.ticks} ${options.fast.ticks} ${options.limits.low} ${options.limits.high} ${options.fresh.ticks}`);
  const numbers = fill(3);
  const texts = Bag<String>({ count: 9 });
  console.log(`${numbers.items.length} ${numbers.count} ${numbers.scheduler.ticks} ${texts.items.length} ${texts.count}`);
  return 0;
}
