---
title: Collections and views
description: Choose inline arrays, growable buffers, borrowed slices, maps, sets, and frozen storage deliberately.
sidebar:
  order: 8
---

Z separates owned collection storage from borrowed access:

| Shape | Storage and purpose |
| --- | --- |
| `T[N]` | Inline fixed-size owned array |
| `Array<T>` | Growable contiguous owned buffer |
| `Slice<T>` | Non-escaping pointer/length view over contiguous storage |
| `Map<K, V>` | Owned hash map from `std/collections` |
| `Set<T>` | Owned hash set from `std/collections` |
| `readonly Array/Map/Set` | Frozen owned storage with no structural mutation API |
| `view T` | Read-only projection of one value tied to an owner |

`Array<T>` is intrinsic and requires no import. `Map` and `Set` are standard
library types.

## Fixed and growable arrays

An array literal constructs fixed inline storage:

```z
let values: i32[4] = [10, 20, 30, 40];
values[2] = 42;
```

A dynamic array owns a growable buffer:

```z
const empty = Array<String>();
const names = Array<String>("lexer", "parser", "emitter");
const oneNumber = Array<i32>(42);
```

The one-argument form contains one element; it does not mean “reserve this much
capacity.” Arguments enter the array in source order under the same ownership
rules as `push`.

Reserve storage explicitly when the eventual size is known:

```z
let bytes = Array<u8>.withCapacity(1024); // empty; room for at least 1,024 bytes
bytes.push(65);
bytes.reserveCapacity(4096); // length stays 1
```

Both operations take a `usize` **minimum total element capacity**. To make room
for `extra` more elements, use `bytes.reserveCapacity(bytes.length + extra)`.
They never shrink, initialize extra elements, or relax checked indexing.
Sufficient capacity requires no allocation; `withCapacity(0)` remains
unallocated. Growth preserves existing values and their cleanup obligations.
`reserveCapacity` needs exclusive mutable storage, so live element views,
slices, and iteration borrows still prevent it. Allocation-size overflow and
allocation failure trap just as they do during normal `push` growth.

This avoids intermediate growth allocations, not allocations made by the
elements themselves. Ordinary `push` already grows the buffer geometrically.

Copy a run of elements onto the end in one step with `append`:

```z
let output = Array<u8>.withCapacity(64);
output.append(header); // header: u8[N], Array<u8>, or Slice<u8>
```

`append` takes anything that converts to `Slice<T>`. Its element type must be
cleanup-free (numbers, booleans, and plain value structs, enums, and fixed
arrays of them); push elements that own storage one at a time with an explicit
copy. Appending an array to itself is a compile-time error, because the call
borrows the source while it may grow the receiver.

Store one value many times with `appendRepeated`:

```z
let buckets = Array<u32>.withCapacity(size);
buckets.appendRepeated(0, size);
```

It takes the value and a `usize` count, has the same cleanup-free element rule
as `append`, and only ever adds elements.

Move a run of elements within one array with `copyWithin(target, start, end)`:

```z
// Close the gap at `index`, then forget the last element.
items.copyWithin(index, index + 1, items.length);
```

The ranges may overlap. It has the same cleanup-free element rule, never grows
or shortens the array, and traps when `[start, end)` or the run moved to
`target` would pass the end; unlike JavaScript it does not clamp positions.

Indexing is always checked. Where a program has already proven an index in
bounds, `uncheckedAt` and `uncheckedSet` inside `unsafe` skip the check in
release builds; see [unsafe native calls](/interop/unsafe-native-calls/).

`values.clear()` destroys every live element immediately in reverse order and
sets `length` to zero. The backing allocation and `capacity` remain available
for later `push` calls. Clearing requires mutable `let` storage and is rejected
while an element view or `for...of` borrow is live.

Use `pop()` when you want ownership of the last element:

```z
let history = Array<String>("Draft", "Published");
const previous = history.pop(); // Option<String>
match (previous) {
  some(title) => console.log(title);
  none => console.log("No previous revision");
}
```

`pop()` returns `none` when empty. Its container work is O(1): it retains capacity
without allocating or resizing the buffer and transfers rather than clones
the element. Native C++ move/destructor operations can have their own cost.
The returned owner handles
cleanup, independently of later changes to the array. As with `clear`, it
requires mutable storage and rejects live array views or iteration borrows.
An element containing an arena view still depends on that arena after removal.

Both shapes expose `.length` and checked indexing. A growable array may allocate
when it expands. Moving the whole array transfers its buffer; an indexed owned
element is borrowed rather than moved out, because extraction would leave a
hole in the containing owner.

An element view created before a loop remains borrowed when a later iteration
will read it again. Do not grow, replace, or clear its array inside that loop.
A view created within an iteration may finish at its last use before a `push`:
the next iteration acquires a fresh view. Once the loop has finished and the
view has no later uses, the owner becomes mutable again. These lifetime checks
happen at compile time; they do not add runtime borrow tracking.

A direct view of one array field does not freeze an independently owned sibling
array. In a mutable method, for example:

```z
const program = view this.code;
let ip: usize = 0;
while (ip < program.length) {
  this.registers[0] = this.registers[0] + program[ip];
  ip = ip + 1;
}
```

The method still needs `inout this`. `registers.push`, `registers.pop`, and
`registers.clear` also remain available, while writes to `code` are blocked
until the view's last use. Indexed elements of one array are not proved
disjoint, nested shared class identity remains conservative, and deeper views
through an indexed owner still loan the whole named owner. Bounds checks are
unchanged.

## Slices borrow contiguous storage

`Slice<T>` is a non-owning descriptor accepted by functions without copying the
elements:

```z
function sum(values: Slice<i32>): i32 {
  let total = 0;
  for (const value of values) {
    total = total + value;
  }
  return total;
}

const fixed = [10, 20, 12];
const dynamic = Array<i32>(20, 22);
const first = sum(fixed);
const second = sum(dynamic);
```

Slice parameters are already borrowed, so they do not add a redundant `in`.
`inout values: Slice<T>` grants mutable access to the borrowed elements while
still preventing the slice from escaping its backing owner.

Borrow part of an array with `slice(start, end)`, directly as a Slice
argument:

```z
const middle = sum(dynamic.slice(1, 2));
```

The range `[start, end)` is checked (it traps unless
`start <= end <= length`) and lasts only for that call, so it cannot be bound,
returned, or stored.

Rest destructuring can create a local slice without allocation:

```z
let values = Array<i32>(10, 20, 30);
const [first, ...remaining] = view values;
inspect(remaining);
values.push(40); // valid after remaining's last use
```

The compiler rejects reallocation, movement, or destruction of `values` while
`remaining` is live.

## Work on several numbers at once

A `Vector` from `std/simd` holds several numbers that one processor instruction
works on together. It suits a loop that does the same thing to every element of
a large array:

```z
import { Vector } from "std/simd";

function dot(left: Slice<f32>, right: Slice<f32>): f32 {
  let total = Vector<f32, 4>.zero;
  let i: usize = 0;
  while (i + 4 <= left.length) {
    total = total + Vector<f32, 4>.load(left, i) * Vector<f32, 4>.load(right, i);
    i = i + 4;
  }
  let sum = total.sum();
  while (i < left.length) {
    sum = sum + left[i] * right[i];
    i = i + 1;
  }
  return sum;
}
```

The first loop takes four numbers at a time, and the second takes what is left.
`load` checks once that all four are inside the slice.

There are four types, 16 bytes each: `Vector<f32, 4>`, `Vector<f64, 2>`,
`Vector<i32, 4>`, and `Vector<u8, 16>`. The same program uses NEON on arm64 and
SSE2 on x64.

A comparison gives a mask, and `select` picks from two vectors with it:

```z
function clamp(inout samples: Slice<f32>, most: f32): void {
  const limit = Vector<f32, 4>.fill(most);
  let i: usize = 0;
  while (i + 4 <= samples.length) {
    const block = Vector<f32, 4>.load(samples, i);
    const tooLoud = block > limit;
    tooLoud.select(limit, block).store(inout samples, i);
    i = i + 4;
  }
}
```

`mask.any()` and `mask.all()` answer for the whole vector. Integer arithmetic is
checked as everywhere else; `wrappingAdd`, `wrappingSubtract`, and
`wrappingMultiply` are the forms without the check.

You can't read one number of a vector, combine two masks, or print a vector yet.

## Maps make lookup ownership visible

```z
import { Map } from "std/collections";

struct User {
  id: i32;
  name: String;
}

let users = Map<String, User>();
users.set("ada", User({ id: 1, name: "Ada" }));

const found = users.get("ada");
const id = match (in found) {
  some(user) => user.id;
  none => 0;
};
```

For value types, `get` returns `Option<view V>` so lookup does not copy or
remove the stored value. Structural mutation is rejected until that view's last
use. For ARC classes and Objective-C identities, `get` returns an independently
retained shared reference instead.

Map operations distinguish transfer from destruction:

| Operation | Result |
| --- | --- |
| `set(key, value)` | Inserts or replaces; destroys the replaced value |
| `get(key)` | Borrows or retains according to the stored value shape |
| `update(key, start, change)` | Changes the stored value in place; adds `start` first when the key is new |
| `remove(key)` | Transfers the stored value through `Option<V>` |
| `delete(key)` | Destroys the stored key/value and returns `boolean` |
| `clear()` | Destroys every entry |

Use `remove` when the caller needs ownership of what was stored. Use `delete`
when only removal matters.

`update` changes an entry with one lookup instead of a `get` and a `set`:

```z
let counts = Map<String, i32>();
for (const word of words) {
  counts.update(word, 0, (inout n): void => { n = n + 1; });
}
```

The closure is lent the value and runs once, before `update` returns, and
`update` gives what the closure returns. The key is copied only when it is new.
The closure can't use the map it is updating.

## Sets use the same vocabulary

```z
import { Set } from "std/collections";

let visited = Set<String>();
const inserted = visited.add("settings");
const present = visited.has("settings");
const removed = visited.remove("settings");
const deleted = visited.delete("obsolete");
visited.clear();
```

`add` reports whether insertion occurred. An equal existing value remains in
the set, and an incoming owned duplicate is destroyed. `remove` transfers the
stored value; `delete` destroys it directly.

## Iteration is borrowed

```z
for (const { key, value } of users) {
  console.log(`${key}: ${value.name}`);
}

for (const path of visited) {
  console.log(path);
}
```

A map produces typed `Map.Entry<K, V>` values with borrowed `.key` and `.value`
fields. A set borrows its stored `T`. Iteration does not permit moving elements
out or structurally mutating the collection before the loop ends. Hash
iteration order is unspecified.

Custom synchronous iteration uses the nominal `Iterator<T>` trait and an
`inout this` cursor. Generators build on the same `for...of` surface and will be
covered separately.

## Freeze before publication

Completed mutable storage can surrender structural mutation without copying:

```z
let routes = Map<String, Handler>();
routes.set("open", openHandler);

const handlers: readonly Map<String, Handler> = routes.freeze();
// routes has moved; handlers keeps lookup, iteration, length, and cleanup.
```

`freeze()` consumes the mutable owner and transfers its existing allocation.
There is no element copy, retain pass, or implicit thaw.

:::note[Cost model]
Fixed arrays are inline. `Array<T>` may allocate and move elements when it
grows. `append` performs one capacity check, at most one growth, and one block
copy; `appendRepeated` the same check and growth, then one store per element; `copyWithin` three comparisons and one block move, never allocating. `slice(start, end)` is one bounds check and a two-word descriptor. `Slice<T>` and local rest views are two-word borrowed descriptors. Maps
and sets own hash buckets; lookup is expected constant time but may compare or
hash user values. Safe indexing remains bounds-checked.
:::

Runnable examples:
[arrays](https://github.com/popaprozac/z/tree/main/examples/language/collections),
[maps](https://github.com/popaprozac/z/blob/main/examples/language/collections/map.zs),
and [sets](https://github.com/popaprozac/z/blob/main/examples/language/collections/set.zs).

Next: [Modules and exports](/language-tour/modules-and-exports/).
