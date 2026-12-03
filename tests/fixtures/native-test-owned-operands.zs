import console from "std/console";
import { expect } from "std/test";

// A String that a call or a template makes for an expectation: the
// statement holds it and destroys it after comparing, pass or fail.

function label(seed: i32): String {
  console.log(`made ${seed}`);
  return `label-${seed}`;
}

test "a call result against a literal" {
  expect(label(3)).toEqual("label-3");
}

test "a local against a call result" {
  const got = label(8);
  expect(got).toEqual(label(8));
}

test "a template against a call result" {
  const seed: i32 = 4;
  expect(`label-${seed}`).toEqual(label(4));
}

test "two call results that differ" {
  expect(label(1)).toEqual(label(2));
}

test "the runner continues" {
  expect(label(5)).toEqual(`label-${5}`);
}

// An operand that lends a temporary of its own to a call.
struct Point {
  x: i32;
  y: i32;
}

function total(in point: Point): i32 {
  return point.x + point.y;
}

function size(in text: String): usize {
  return text.byteLength;
}

test "an operand that lends a literal" {
  expect(total(Point({ x: 1, y: 2 }))).toEqual(3);
}

test "an operand that lends a template" {
  const seed: i32 = 12;
  expect(size(`n${seed}`)).toEqual(3);
}

function main(): i32 {
  return 0;
}
