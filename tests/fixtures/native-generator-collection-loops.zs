import console from "std/console";
import { Map, Set } from "std/collections";
import { Generator } from "std/iteration";

// A generator may `yield` inside a `for` over a collection it holds. The
// loop's position and its binding stay in the generator's frame, so each
// `next()` continues the pass the last `yield` left.

struct Note {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

struct Row {
  name: String;
  count: i32;
}

function numbers(items: Array<i32>): Generator<i32> {
  for (const item of items) {
    yield item;
  }
}

// `continue` and `break` leave a pass like they do in any loop.
function words(items: Array<String>): Generator<String> {
  for (const item of items) {
    if (item.isEmpty) continue;
    yield copy item;
    if (item == "stop") break;
  }
  yield "end";
}

// Two loops may use one binding name for different element types, and a
// loop without a `yield` or a local may use it too.
function mixed(labels: Array<String>, counts: Array<i32>): Generator<String> {
  for (const item of labels) {
    yield `label ${item}`;
  }
  let total = 0;
  for (const item of counts) {
    total = total + item;
  }
  for (const item of counts) {
    yield `count ${item}`;
  }
  const item = total;
  yield `total ${item}`;
}

function pairs(rows: Array<String>, columns: Array<i32>): Generator<String> {
  for (const row of rows) {
    for (const column of columns) {
      yield `${row}${column}`;
    }
  }
}

function fields(rows: Array<Row>): Generator<String> {
  for (const { name, count: amount } of rows) {
    yield `${name}=${amount}`;
  }
}

function entries(scores: Map<String, i32>, seen: Set<i32>): Generator<String> {
  for (const entry of scores) {
    yield `${entry.key}:${entry.value}`;
  }
  for (const value of seen) {
    yield `seen ${value}`;
  }
}

function fixed(): Generator<i32> {
  const values = [7, 8, 9];
  for (const value of values) {
    yield value;
  }
}

function build(): Array<String> {
  let built = Array<String>();
  built.push("made");
  built.push("here");
  return built;
}

// A collection the generator makes is a local of its frame.
function made(): Generator<String> {
  const items = build();
  for (const item of items) {
    yield copy item;
  }
}

// A local of the pass is released when the pass ends, and when the
// generator is dropped in the middle of one.
function noted(labels: Array<String>): Generator<String> {
  for (const label of labels) {
    const note = Note({ label: copy label });
    yield `note ${note.label}`;
  }
}

function guarded(items: Array<i32>, limit: i32): Generator<i32> {
  let rounds = 0;
  while (rounds < 2) {
    if (limit > 0) {
      for (const item of items) {
        if (item > limit) continue;
        yield item + rounds * 100;
      }
    }
    rounds = rounds + 1;
  }
}

function counted(items: Array<String>): Generator<String, usize> {
  let bytes: usize = 0;
  for (const item of items) {
    if (item == "quit") return bytes;
    bytes = bytes + item.byteLength;
    yield copy item;
  }
  return bytes;
}

function strict(items: Array<i32>): Generator<i32> throws String {
  for (const item of items) {
    if (item < 0) throw `negative ${item}`;
    yield item;
  }
}

function drain(stream: Generator<String>): void {
  for (const value of stream) {
    console.log(value);
  }
}

// Dropped while a pass is suspended: the pass's local is still released.
function first(labels: Array<String>): void {
  let early = noted(labels);
  match (early.next()) {
    some(text) => console.log(`first ${text}`);
    none => console.log("empty");
  }
  console.log("dropping");
}

function main(): i32 {
  const three = Array<i32>(1, 2, 3);
  let total = 0;
  for (const value of numbers(three)) {
    total = total + value;
  }
  console.log(`numbers ${total}`);
  const empty = Array<i32>();
  for (const value of numbers(empty)) {
    console.log(`never ${value}`);
  }

  const spoken = Array<String>("a", "", "bc", "stop", "never");
  drain(words(spoken));
  const labels = Array<String>("x", "y");
  const counts = Array<i32>(4, 5);
  drain(mixed(labels, counts));
  const rows = Array<String>("r", "s");
  const columns = Array<i32>(1, 2);
  drain(pairs(rows, columns));
  const table = Array<Row>(Row({ name: "left", count: 1 }), Row({ name: "right", count: 2 }));
  drain(fields(table));

  let scores = Map<String, i32>();
  scores.set("one", 1);
  scores.set("two", 2);
  let seen = Set<i32>();
  seen.add(30);
  seen.add(40);
  drain(entries(scores, seen));

  for (const value of fixed()) {
    console.log(`fixed ${value}`);
  }
  drain(made());
  const noteLabels = Array<String>("n0", "n1");
  drain(noted(noteLabels));

  const earlyLabels = Array<String>("e0", "e1");
  first(earlyLabels);
  console.log("dropped");

  const limited = Array<i32>(1, 9, 2);
  for (const value of guarded(limited, 5)) {
    console.log(`guarded ${value}`);
  }

  const texts = Array<String>("ab", "cde", "quit", "zz");
  let counting = counted(texts);
  let running = true;
  while (running) {
    match (counting.next()) {
      yielded(text) => console.log(`counted ${text}`);
      complete(bytes) => {
        console.log(`bytes ${bytes}`);
        running = false;
      }
    }
  }

  const signed = Array<i32>(1, -2, 3);
  let checked = strict(signed);
  let checking = true;
  while (checking) {
    match (attempt checked.next()) {
      success(step) => match (step) {
        some(value) => console.log(`strict ${value}`);
        none => checking = false;
      }
      failure(message) => {
        console.log(`failed ${message}`);
        checking = false;
      }
    }
  }
  return 0;
}
