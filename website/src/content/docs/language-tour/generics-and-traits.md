---
title: Generics and traits
description: Write one function for many types, and keep different types together behind one trait.
sidebar:
  order: 11
---

Z uses TypeScript-shaped angle brackets for generic declarations and calls:

```z
struct Pair<T> {
  first: T;
  second: T;
}

function identity<T>(value: T): T {
  return value;
}

const numbers = Pair({ first: 20, second: 22 });
const value = identity(numbers.first);
```

The call site infers `T` as `i32`. Explicit type arguments remain available
when inference has insufficient evidence or the author wants to make the demand
visible:

```z
const value = identity<i32>(numbers.first);
```

## Generic methods

A method may introduce type parameters independently of its owner:

```z
struct Slot {
  occupied: boolean;

  function choose<T>(primary: T, fallback: T): T {
    if (this.occupied) return primary;
    return fallback;
  }
}

struct Utility {
  static function preserve<T>(value: T): T {
    return value;
  }
}

const inferred = slot.choose(20, 22);
const explicit = Utility.preserve<i32>(42);
```

The owner's type parameters and a method's own type parameters are separate
contracts. Check [implementation status](/reference/status/) before depending
on advanced two-level static specialization in pre-alpha code.

## Result context can guide inference

When arguments do not mention a type parameter, the destination may supply it:

```z
function absent<T>(): Option<T> {
  return Option<T>.none;
}

const local: Option<i64> = absent();

function load(): Option<i32> {
  return absent();
}
```

An unannotated `const local = absent();` remains ambiguous. Z uses real context;
it does not invent a default generic argument.

## Traits are nominal contracts

```z
trait Measured {
  function measure(): i32;
}

struct Reading implements Measured {
  amount: i32;

  function measure(): i32 {
    return this.amount;
  }
}

function measured<T: Measured>(in value: T): i32 {
  return value.measure();
}
```

`Reading` conforms because it explicitly says `implements Measured` and
satisfies the required method. A structurally similar type does not conform
accidentally.

Traits can be generic too:

```z
trait Source<T> {
  function next(inout this): Option<T>;
}

function inspect<T: Source<i32>>(inout source: T): i32 {
  return match (source.next()) {
    some(value) => value;
    none => 0;
  };
}
```

## Multiple constraints use intersections

Require more than one nominal behavior with `&`:

```z
function describe<T: Measured & Named>(in value: T): String {
  return `${value.name()}: ${value.measure()}`;
}
```

`&` means the concrete type must implement both contracts. `|` is reserved for
union-like type composition and is not the spelling for multiple constraints.

## One type or many

A generic with a trait bound works on one type at a time. The compiler writes a
copy of the function for each type you call it with, and calls that type's
method directly.

To keep different types together, use the trait's name as a type:

```z
import console from "std/console";

trait Shape {
  function area(): f64;
}

struct Square implements Shape {
  side: f64;
  function area(): f64 { return this.side * this.side; }
}

struct Rectangle implements Shape {
  width: f64;
  height: f64;
  function area(): f64 { return this.width * this.height; }
}

function total(in shapes: Array<Shape>): f64 {
  let sum = 0.0;
  for (const shape of shapes) {
    sum = sum + shape.area();
  }
  return sum;
}

function main(): i32 {
  let shapes = Array<Shape>();
  shapes.push(Square({ side: 2 }));
  shapes.push(Rectangle({ width: 3, height: 5 }));
  console.log(`${total(shapes)}`); // 19
  return 0;
}
```

A trait value owns what it holds. It moves, and dropping it runs the held value's
cleanup. It can't be copied or sent to another thread.

Ask which type it holds with `instanceof`. In the true branch the name has that
type, and a `let` can change it in place:

```z
let picked: Shape = Square({ side: 3 });
if (picked instanceof Square) {
  picked.side = 4;
}
```

## Type aliases

A type alias gives an existing type a clearer name without changing its
representation or assignability:

```z
export type Operation = (left: i32, right: i32) => i32;
type Values = Array<i32>;
```

Aliases add no conversion, wrapper, allocation, or nominal identity. Alias
chains are valid; recursive alias cycles are compile-time errors. A new nominal
type should be a `struct`, `class`, or `enum`, not an alias.

:::note[Cost model]
Generics are monomorphized for their concrete native demands. Static trait
constraints select direct calls without allocating a trait object or consulting
a vtable. This can increase generated code size when many concrete
specializations are required. A trait value puts a struct in a box of its own,
and each call through it goes through one pointer. A class or an Objective-C
object is shared instead, without a box.
:::

Runnable examples:
[generics](https://github.com/popaprozac/z/blob/main/examples/language/types/generics.zs)
and [generic constraints](https://github.com/popaprozac/z/blob/main/examples/language/types/generic-constraints.zs).

Next: [Strings, text, and JSON](/language-tour/strings-text-and-json/).
