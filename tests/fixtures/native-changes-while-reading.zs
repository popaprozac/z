import console from "std/console";
import { Generator } from "std/iteration";
import { delay } from "std/time";

// Each program part changes what another name for the same object is reading,
// at a point where nothing uses the old value anymore.

function text(n: i32): String {
  return `text ${n}, long enough to be on the heap`;
}

struct Row {
  name: String;
  seen: i32;
}

class Log {
  lines: Array<String>;
  last: Option<String>;
  rows: Array<Row>;

  function clear(inout this): void {
    this.lines = Array<String>();
    this.last = Option.none;
  }

  function add(inout this, n: i32): void {
    this.lines.push(text(n));
  }

  function fill(inout this): void {
    this.last = Option.some(text(5));
  }

  function mark(inout this, at: usize): void {
    this.rows[at].seen = this.rows[at].seen + 1;
  }
}

function made(): Log {
  return new Log({
    lines: Array<String>(text(1), text(2)),
    last: Option.some(text(3)),
    rows: Array<Row>(Row({ name: text(6), seen: 0 }), Row({ name: text(7), seen: 0 })),
  });
}

function clear(log: Log): void {
  let changed = log;
  changed.clear();
}

function add(log: Log, n: i32): void {
  let changed = log;
  changed.add(n);
}

function printThenClear(log: Log): void {
  for (const line of log.lines) {
    console.log(line);
    clear(log);
  }
  console.log(`${log.lines.length} left`);
}

function clearThenLeave(log: Log): void {
  for (const line of log.lines) {
    if (line.byteLength > 3) {
      clear(log);
      break;
    }
    console.log(line);
  }
  console.log(`${log.lines.length} left`);
}

function copyThenClear(log: Log): void {
  match (in log.last) {
    some(held) => {
      const kept = copy held;
      clear(log);
      console.log(kept);
    }
    none => {}
  }
}

function last(log: Log): String {
  match (in log.last) {
    some(held) => {
      return copy held;
    }
    none => {
      let changed = log;
      changed.fill();
    }
  }
  return "nothing yet";
}

function grow(log: Log): void {
  let passes: i32 = 0;
  for (const line of log.lines) {
    if (passes < 2) add(log, 7);
    passes = passes + 1;
    console.log(line);
  }
  console.log(`${passes} passes`);
}

function count(log: Log): void {
  let at: usize = 0;
  for (const row of log.rows) {
    let changed = log;
    changed.mark(at);
    changed.mark(0);
    console.log(row.name);
    at = at + 1;
  }
  console.log(`${log.rows[0].seen} ${log.rows[1].seen}`);
}

function clearAnother(log: Log, other: Log): void {
  for (const line of log.lines) {
    clear(other);
    console.log(line);
  }
}

// A method that changes its struct works on the storage itself, and so does
// what it calls.
struct Native {
  names: Array<String>;
  count: i32;

  function layout(inout this, tree: Tree): void {
    let changed = tree;
    changed.note();
    this.names.push(text(9));
    console.log(this.names[0]);
    this.count = this.count + 1;
  }

  // The other one can be this one: it is read before this one changes.
  function take(inout this, in other: Native): void {
    const name = copy other.names[0];
    this.names.clear();
    this.names.push(name);
  }

  function relayout(inout this, tree: Tree): void {
    let changed = tree;
    changed.noteFirst();
    this.names.push(text(9));
    console.log(this.names[0]);
  }
}

class Tree {
  native: Native;
  parts: Array<Native>;

  function note(inout this): void {
    this.native.names.clear();
    this.native.names.push(text(8));
    this.native.count = 7;
  }

  function noteFirst(inout this): void {
    this.parts[0].names.clear();
    this.parts[0].names.push(text(8));
  }
}

function planted(n: i32): Tree {
  return new Tree({
    native: Native({ names: Array<String>(text(n), text(n + 1)), count: 0 }),
    parts: Array<Native>(Native({ names: Array<String>(text(n + 2)), count: 0 })),
  });
}

function layout(left: Tree, right: Tree): void {
  let changed = left;
  changed.native.layout(right);
  changed.parts[0].relayout(right);
  console.log(`${left.native.count}`);
}

function join(left: Tree, right: Tree): void {
  let changed = left;
  changed.native.take(right.native);
  changed.parts[0].take(right.parts[0]);
  console.log(`${left.native.names[0]} ${left.parts[0].names[0]}`);
}

// A Slice is the list's own items.
function fill(inout lines: Slice<String>, n: i32): void {
  let at: usize = 0;
  while (at < lines.length) {
    lines[at] = text(n);
    at = at + 1;
  }
}

struct Page {
  lines: Array<String>;

  function refill(inout this, n: i32): void {
    fill(inout this.lines, n);
  }
}

class Book {
  page: Page;
}

function refill(left: Book, right: Book): void {
  let changed = left;
  for (const line of right.page.lines) {
    console.log(line);
    changed.page.refill(50);
  }
  console.log(left.page.lines[1]);
}

// A shelf's log can be replaced. What still reads the old one keeps it.
class Shelf {
  log: Log;

  function replace(inout this): void {
    this.log = made();
    this.log.rows[0].name = text(70);
  }
}

function replace(shelf: Shelf): i32 {
  let changed = shelf;
  changed.replace();
  return 1;
}

function same(in row: Row): view Row {
  return view row;
}

function show(in row: Row, n: i32): void {
  console.log(`${row.name} ${n}`);
}

function lookThenReplace(left: Shelf, right: Shelf): void {
  const row = same(left.log.rows[0]);
  replace(right);
  console.log(row.name);
  console.log(left.log.rows[0].name);
}

function lookThenClear(left: Log, right: Log): void {
  const row = same(left.rows[1]);
  console.log(row.name);
  let changed = right;
  changed.rows.clear();
  console.log(`${left.rows.length} left`);
}

function passThenReplace(left: Shelf, right: Shelf): void {
  show(left.log.rows[0], replace(right));
  console.log(`${left.log.rows[0].name} ${replace(right)}`);
}

// A generator waits in the middle of its loop.
function names(shelf: Shelf): Generator<usize> {
  for (const row of shelf.log.rows) {
    yield row.name.byteLength;
    console.log(row.name);
  }
}

function lines(log: Log): Generator<usize> {
  for (const line of log.lines) {
    console.log(line);
    yield line.byteLength;
  }
}

function step(left: Shelf, right: Shelf): void {
  for (const size of names(left)) {
    if (size > 0) replace(right);
  }
  for (const size of lines(left.log)) {
    clear(right.log);
    console.log(`${size}`);
  }
  for (const size of names(left)) {
    console.log(`${size}`);
    break;
  }
  let changed = right.log;
  changed.rows.clear();
  console.log(`${left.log.rows.length} left`);
}

// Clears the log when it goes.
class Clearer {
  log: Log;
  size: usize;

  deinit {
    clear(this.log);
  }
}

function clearer(in line: String, log: Log): Clearer {
  return new Clearer({ log, size: line.byteLength });
}

function total(in line: String, clearer: Clearer): usize {
  return line.byteLength + clearer.size;
}

function told(tell: (line: String) => void, in line: String): usize {
  tell(copy line);
  return line.byteLength;
}

// Each of these has its last look at the line before the log is cleared.
function clearAtEnd(log: Log): void {
  for (const line of log.lines) {
    const last = clearer(line, log);
  }
  console.log(`${log.lines.length} left`);
}

function clearWithArgument(log: Log): usize {
  return total(log.lines[0], new Clearer({ log, size: 100 }));
}

function clearWithTemporary(log: Log): usize {
  return total(log.lines[0], clearer("a", log));
}

function tellThenClear(log: Log, tell: (line: String) => void): void {
  for (const line of log.lines) {
    const last = clearer("a", log);
    if (line.byteLength > 0) tell(copy line);
  }
  console.log(`${log.lines.length} left`);
}

function returnThenClear(log: Log, tell: (line: String) => void): usize {
  for (const line of log.lines) {
    const last = clearer("a", log);
    return told(tell, line);
  }
  return 0;
}

function clearInValue(log: Log, longest: usize): usize {
  const line = view log.lines[0];
  const size = if (line.byteLength > longest) {
    const whole = line.byteLength;
    clear(log);
    select whole;
  } else {
    clear(log);
    select longest;
  };
  return size;
}

function clearInArm(log: Log, at: Option<usize>): usize {
  const line = view log.lines[0];
  const size = match (at) {
    some(from) => {
      const rest = line.byteLength - from;
      clear(log);
      select rest;
    }
    none => line.byteLength;
  };
  return size + log.lines.length;
}

async function size(in held: String): usize {
  await delay(5);
  return held.byteLength;
}

async function clearSoon(log: Log): void {
  await delay(1);
  clear(log);
}

async function waitThenClear(log: Log, other: Log): void {
  const soon = task clearSoon(other);
  let total: usize = 0;
  while (total < 60) {
    if (log.lines.length > 1) total = total + await size(log.lines[1]);
    else break;
  }
  await soon;
  await clearSoon(log);
  console.log(`${total} ${log.lines.length} ${other.lines.length}`);
}

async function main(): i32 {
  printThenClear(made());
  clearThenLeave(made());
  const kept = made();
  copyThenClear(kept);
  const first = last(kept);
  const second = last(kept);
  console.log(`${first} | ${second}`);
  grow(made());
  count(made());
  clearAnother(made(), made());
  const tree = planted(20);
  layout(tree, tree);
  join(planted(30), planted(40));
  join(tree, tree);
  const book = new Book({ page: Page({ lines: Array<String>(text(60), text(61)) }) });
  refill(book, book);
  const shelf = new Shelf({ log: made() });
  lookThenReplace(shelf, shelf);
  passThenReplace(shelf, shelf);
  step(shelf, shelf);
  const log = made();
  lookThenClear(log, log);
  await waitThenClear(made(), made());
  clearAtEnd(made());
  console.log(`${clearWithArgument(made())} ${clearWithTemporary(made())}`);
  tellThenClear(made(), (line: String): void => { console.log(line); });
  console.log(`${returnThenClear(made(), (line: String): void => { console.log(line); })}`);
  console.log(`${clearInValue(made(), 9)} ${clearInValue(made(), 99)}`);
  console.log(`${clearInArm(made(), Option.some(7))} ${clearInArm(made(), Option.none)}`);
  return 0;
}
