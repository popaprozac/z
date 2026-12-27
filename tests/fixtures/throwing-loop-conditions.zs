import console from "std/console";

struct Tag {
  at: usize;
  deinit { console.log(`released ${this.at}`); }
}

function tag(at: usize): Tag throws String {
  if (at == 5) throw "past the end";
  return Tag({ at });
}

function size(in tag: Tag): usize {
  return tag.at;
}

function before(at: usize, end: usize): boolean throws String {
  if (at == 5) throw "past the end";
  return at != end;
}

// A `while` asks its condition again before every pass.
function count(start: usize): usize throws String {
  let at = start;
  let passes: usize = 0;
  while (passes < 9 && try before(at, 3)) {
    at = at + 1;
    if (at == 1) continue;
    passes = passes + 1;
  }
  return passes;
}

function found(start: usize): usize throws String {
  let at = start;
  const none: usize = 100;
  const early: usize = 200;
  const result: usize = while (try before(at, 3)) {
    at = at + 1;
    if (at == 8) select early;
  } else { select none; };
  return result + at;
}

// What the condition makes is released before the pass it asked for.
function tagged(start: usize): usize throws String {
  let at = start;
  while (size(try tag(at)) != 3) {
    console.log(`pass ${at}`);
    at = at + 1;
  }
  return at;
}

// Leaving a loop from an `if` releases what the `if` asked about.
function left(start: usize): usize throws String {
  let at = start;
  while (at < 9) {
    at = at + 1;
    if (size(try tag(at)) == 1) continue;
    if (size(try tag(at + 10)) == 13) break;
  }
  const small: usize = 1;
  const large: usize = 2;
  const kind: usize = if (at < 9) {
    if (size(try tag(at + 20)) == 23) { select small; }
    select large;
  } else { select large; };
  return at * 10 + kind;
}

function show(in name: String, outcome: Result<usize, String>): void {
  match (outcome) {
    success(value) => console.log(`${name} ${value}`);
    failure(message) => console.log(`${name} ${message}`);
  }
}

function main(): i32 {
  show("count", attempt count(0));
  show("count", attempt count(4));
  show("found", attempt found(0));
  show("found", attempt found(4));
  show("tagged", attempt tagged(1));
  show("tagged", attempt tagged(4));
  show("left", attempt left(0));
  const nested = (end: usize): usize throws String => {
    let total: usize = 0;
    let outer: usize = 0;
    while (try before(outer, end)) {
      let inner: usize = 0;
      while (try before(inner, 2)) { inner = inner + 1; total = total + 1; }
      outer = outer + 1;
    }
    return total;
  };
  show("nested", attempt nested(3));
  return 0;
}
