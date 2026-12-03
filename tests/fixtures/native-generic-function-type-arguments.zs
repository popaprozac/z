import console from "std/console";

class Holder<T> {
  value: T;
  equals: (in previous: T, in next: T) => boolean;
}

function makeWith<T>(value: T, equals: (in previous: T, in next: T) => boolean): Holder<T> {
  return new Holder<T>({ value: value, equals: equals });
}

// A closure typed over T, passed on as an argument.
function make<T>(value: T): Holder<T> {
  return makeWith(value, (in previous: T, in next: T): boolean => false);
}

class Factory {
  made: i32;

  // The same from a generic method.
  function build<T>(inout this, value: T): Holder<T> {
    this.made = this.made + 1;
    return makeWith(value, (in previous: T, in next: T): boolean => true);
  }
}

function same<T>(in holder: Holder<T>, in left: T, in right: T): boolean {
  const equals = holder.equals;
  return equals(left, right);
}

function main(): i32 {
  const number = make<i32>(1);
  const text = make("text");
  let factory = new Factory({ made: 0 });
  const built = factory.build(2.5);
  const one = 1;
  const two = 2;
  const low = 1.0;
  const high = 2.0;
  const numberSame = same(number, one, two);
  const builtSame = same(built, low, high);
  console.log(`${number.value} ${text.value} ${built.value} ${factory.made} ${numberSame} ${builtSame}`);
  return 0;
}
