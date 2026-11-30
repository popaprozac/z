import console from "std/console";
import { Generator } from "std/iteration";

// A generator may `yield` inside a match arm. The arm's payload stays in the
// generator's frame, so each `next()` continues the arm the last `yield`
// left, and an owned payload is released once: at the arm's end, when the
// arm is left early, or when the generator is dropped inside the arm.

struct Note {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

struct Point { x: i32; y: i32; }
struct Named { name: String; x: i32; }
struct ReadError { code: i32; }

enum Shape {
  circle i32,
  square i32,
  empty,
}

enum Color { red, green, blue }

enum Item {
  note Note,
  text String,
  stop Note,
  boxed Option<Note>,
  nothing,
}

enum Figure {
  dot Point,
  tag Named,
  plain,
}

function sizes(shape: Shape): Generator<i32> {
  match (shape) {
    circle(radius) => {
      yield radius;
      yield radius * 2;
    }
    square(side) => yield side;
    empty => {}
  }
  yield 0;
}

// An arm without a payload, and a wildcard arm.
function colors(color: Color): Generator<String> {
  match (color) {
    red => {
      yield "red";
      yield "still red";
    }
    _ => yield "other";
  }
}

// Arms and matches may reuse a payload name for different types.
function twice(first: Shape, second: Item): Generator<String> {
  match (first) {
    circle(value) => yield `circle ${value}`;
    square(value) => yield `square ${value}`;
    empty => yield "empty";
  }
  match (second) {
    text(value) => yield `text ${value}`;
    note(value) => yield `note ${value.label}`;
    _ => yield "other";
  }
}

function lookup(index: i32): Option<String> {
  if (index == 1) return Option.some("one");
  return Option<String>.none;
}

function parse(text: String): i32 throws String {
  if (text == "bad") throw "bad input";
  return 7;
}

function found(count: i32): Generator<String> {
  let index = 0;
  while (index < count) {
    match (lookup(index)) {
      some(name) => {
        yield `found ${name}`;
        yield `still ${name}`;
      }
      none => yield `missing ${index}`;
    }
    index = index + 1;
  }
  match (attempt parse("bad")) {
    success(value) => yield `parsed ${value}`;
    failure(message) => {
      yield `failed ${message}`;
      yield `twice ${message}`;
    }
  }
}

function consume(note: Note): void {
  console.log(`consumed ${note.label}`);
}

function item(index: i32): Item {
  if (index == 0) return Item.note(Note({ label: "a" }));
  if (index == 1) return Item.text("skip");
  if (index == 2) return Item.boxed(Option<Note>.some(Note({ label: "b" })));
  if (index == 3) return Item.boxed(Option<Note>.none);
  if (index == 4) return Item.nothing;
  if (index == 5) return Item.stop(Note({ label: "s" }));
  return Item.note(Note({ label: "never" }));
}

// Owned payloads: moved on one path only, taken by a nested match, and
// released by `continue` and `break`.
function walk(take: boolean): Generator<String> {
  let index = 0;
  while (index < 7) {
    const current = index;
    index = index + 1;
    match (item(current)) {
      note(held) => {
        yield `note ${held.label}`;
        if (take) consume(held);
        yield "after note";
      }
      text(words) => {
        if (words == "skip") continue;
        yield words;
      }
      boxed(inner) => {
        yield "boxed";
        match (inner) {
          some(note) => {
            yield `inner ${note.label}`;
            if (!take) consume(note);
          }
          none => yield "inner none";
        }
        yield "after boxed";
      }
      stop(last) => {
        yield `stopping ${last.label}`;
        break;
      }
      nothing => yield "nothing";
    }
  }
  yield "end";
}

// An object pattern's names read the payload in the frame. They may repeat
// across arms, and may be a local's name outside the match.
function fields(figure: Figure, other: Figure): Generator<String> {
  const x = "outer";
  match (figure) {
    dot({ x, y }) => {
      yield `dot ${x}`;
      yield `dot ${y}`;
    }
    tag({ name, x }) => {
      yield `tag ${name}`;
      yield `tag ${x}`;
    }
    plain => yield "plain";
  }
  yield copy x;
  match (other) {
    dot({ x, y }) => console.log(`quiet ${x} ${y}`);
    tag({ name, x }) => console.log(`quiet ${name} ${x}`);
    plain => console.log("quiet plain");
  }
  yield x;
}

// `return` in an arm gives the generator's completion value.
function finish(limit: i32): Generator<String, i32> {
  let index = 0;
  while (index < 7) {
    match (item(index)) {
      note(held) => {
        yield `note ${held.label}`;
        if (index >= limit) return index;
      }
      stop(last) => {
        yield `stop ${last.label}`;
        return 100;
      }
      _ => {}
    }
    index = index + 1;
  }
  return -1;
}

function check(value: i32): i32 throws ReadError {
  if (value < 0) throw ReadError({ code: value });
  return value * 2;
}

function strict(values: Array<i32>): Generator<i32> throws ReadError {
  for (const value of values) {
    match (attempt check(value)) {
      success(doubled) => {
        yield doubled;
        yield try check(doubled);
      }
      failure(error) => {
        yield error.code;
        throw ReadError({ code: error.code - 1 });
      }
    }
  }
}

function drain(stream: Generator<String>): void {
  for (const value of stream) {
    console.log(value);
  }
}

// Dropped while an arm is suspended: the arm's payload is still released.
function early(take: boolean, count: i32): void {
  let stream = walk(take);
  let taken = 0;
  while (taken < count) {
    match (stream.next()) {
      some(text) => console.log(`early ${text}`);
      none => console.log("early none");
    }
    taken = taken + 1;
  }
  console.log(`dropping after ${count}`);
}

function complete(limit: i32): void {
  let stream = finish(limit);
  let running = true;
  while (running) {
    match (stream.next()) {
      yielded(text) => console.log(`finish ${text}`);
      complete(code) => {
        console.log(`code ${code}`);
        running = false;
      }
    }
  }
}

function main(): i32 {
  for (const value of sizes(Shape.circle(3))) {
    console.log(`circle ${value}`);
  }
  for (const value of sizes(Shape.square(5))) {
    console.log(`square ${value}`);
  }
  for (const value of sizes(Shape.empty)) {
    console.log(`empty ${value}`);
  }
  drain(colors(Color.red));
  drain(colors(Color.blue));
  drain(twice(Shape.circle(1), Item.text("t")));
  drain(twice(Shape.empty, Item.note(Note({ label: "n" }))));
  drain(found(3));

  drain(walk(true));
  drain(walk(false));
  early(true, 1);
  early(false, 2);
  early(true, 4);
  early(false, 5);
  early(true, 8);

  drain(fields(Figure.dot(Point({ x: 1, y: 2 })), Figure.tag(Named({ name: "n", x: 9 }))));
  drain(fields(Figure.tag(Named({ name: "m", x: 7 })), Figure.dot(Point({ x: 5, y: 6 }))));
  drain(fields(Figure.plain, Figure.plain));

  complete(0);
  complete(9);

  const signed = Array<i32>(1, -3, 4);
  let checked = strict(signed);
  let checking = true;
  while (checking) {
    match (attempt checked.next()) {
      success(step) => match (step) {
        some(value) => console.log(`strict ${value}`);
        none => checking = false;
      }
      failure(error) => {
        console.log(`failed ${error.code}`);
        checking = false;
      }
    }
  }
  return 0;
}
