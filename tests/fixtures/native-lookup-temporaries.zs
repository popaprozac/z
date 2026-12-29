// A String or a key made for a built-in method that only reads it: a
// TextBuffer copies its bytes, and a Map or a Set compares it with the keys it
// has. Each is held for its statement and destroyed after it. What `add` and
// `set` are given moves in instead.
import console from "std/console";
import { Map, Set } from "std/collections";
import { Hashable, Hasher } from "std/hash";
import { TextBuffer } from "std/text";

readonly struct Point implements Hashable {
  name: String;

  function equals(in other: Point): boolean { return this.name == other.name; }
  function hash(inout hasher: Hasher): void { hasher.add(this.name); }
}

function made(count: usize): String {
  return `ab${count}`;
}

function point(count: usize): Point {
  return Point({ name: made(count) });
}

function main(): i32 {
  const local = made(1);
  const long = local.byteLength > 2;
  let buffer = TextBuffer();
  buffer.append(made(2));
  buffer.append(`-${local}-`);
  buffer.append(local.copyBytes(0, 1));
  buffer.append(copy local);
  buffer.append(long ? made(3) : made(4));
  buffer.append(long ? "lit" : made(5));
  buffer.append(local);
  buffer.appendBytes(made(67), 1, 4);
  const text = buffer.finish();

  let names = Map<String, i32>();
  names.set(made(1), 1);
  names.set(made(1), 2);
  let seen = Set<String>();
  seen.add(made(2));
  seen.add(made(2));
  let found: i32 = 0;
  if (names.has(made(1))) found = found + 1;
  if (names.has(`${local}!`)) found = found + 10;
  if (!names.has("ab9") && names.has(local)) found = found + 100;
  let count: usize = 0;
  while (!seen.has(made(count))) { count = count + 1; }
  const value = names.get(made(1));
  const number: i32 = match (in value) { some(stored) => stored; none => 0; };
  const deleted = names.delete(made(1));
  console.log(`${text} ${found} ${count} ${number} ${deleted} ${names.length}`);

  let points = Set<Point>();
  points.add(point(1));
  let marks = Map<Point, i32>();
  marks.set(point(2), 7);
  const stored = point(1);
  const both = points.has(point(1)) && marks.has(point(2));
  const literal = points.has(Point({ name: `ab${1}` }));
  const chosen = points.has(long ? point(3) : point(4));
  const kept = points.has(stored);
  const gone = marks.delete(point(2));
  const taken = points.delete(copy stored);
  console.log(`${both} ${literal} ${chosen} ${kept} ${gone} ${taken} ${stored.name}`);
  return 0;
}
