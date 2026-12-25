import console from "std/console";

trait View {
  function describe(): String;
}

struct Note implements View {
  text: String;
  count: i32;
  function describe(): String { return copy this.text; }
  function bump(inout this, by: i32): void { this.count = this.count + by; }
}

struct Line implements View {
  width: i32;
  function describe(): String { return "line"; }
}

// Never converted to View: a check for it is constant false.
struct Unused implements View {
  function describe(): String { return "unused"; }
}

class Badge implements View {
  label: String;
  constructor(label: String) { this.label = label; }
  function describe(): String { return copy this.label; }
  function rename(inout this, label: String): void { this.label = label; }
}

trait Source<T> {
  function next(inout this): T;
}

struct Counter implements Source<i32> {
  n: i32;
  function next(inout this): i32 { this.n = this.n + 1; return this.n; }
}

struct Fixed<T> implements Source<T> {
  value: T;
  function next(inout this): T { return this.value; }
}

// Only an `instanceof` names an instance of this one.
struct Echo<T> implements Source<i32> {
  value: T;
  function next(inout this): i32 { return 0; }
}

function width(in note: Note): i32 { return note.count * 2; }
function takeNote(note: Note): String { return `${note.text}/${note.count}`; }
function keepBadge(badge: Badge): String { return copy badge.label; }

function unwrap(view: View): Note {
  if (view instanceof Note) return view;
  return Note({ text: "none", count: 0 });
}

function count(in view: View): i32 {
  if (view instanceof Note) return view.count;
  return -1;
}

function grow(inout view: View): void {
  if (view instanceof Note) view.count = view.count + 1;
}

// In place: reads, `in` calls, field writes, and `inout this` calls.
function inPlace(): void {
  let view: View = Note({ text: "note", count: 1 });
  if (view instanceof Note) {
    const doubled = width(view);
    view.count = view.count + 10;
    view.bump(5);
    const text = view.describe();
    console.log(`in place ${doubled} ${view.count} ${text}`);
  }
  grow(inout view);
  const seen = count(view);
  const unused = view instanceof Unused;
  const line = view instanceof Line;
  console.log(`${seen} ${unused} ${line}`);
}

// Moving out frees the box; the trait value is then moved or reassigned.
function moves(): void {
  let view: View = Note({ text: "moved", count: 3 });
  if (view instanceof Note) {
    const taken = takeNote(view);
    console.log(taken);
    view = Line({ width: 9 });
  }
  const back = unwrap(Note({ text: "back", count: 7 }));
  const other: View = Note({ text: "bound", count: 1 });
  if (other instanceof Note) {
    const bound: Note = other;
    const text = view.describe();
    console.log(`${text} ${back.text} ${bound.text}`);
  }
  const guarded: View = Note({ text: "guarded", count: 2 });
  if (!(guarded instanceof Note)) return;
  const big = guarded.count > 1;
  console.log(`${guarded.text} ${big}`);
}

// A struct with no cleanup copies out of the box; the trait value keeps it.
function lineWidth(line: Line): i32 { return line.width * 2; }

function copies(): void {
  const view: View = Line({ width: 4 });
  if (view instanceof Line) {
    const doubled = lineWidth(view);
    const kept: Line = view;
    console.log(`copies ${doubled} ${kept.width} ${view.width}`);
  }
  if (!(view instanceof Line)) return;
  const again = lineWidth(view);
  const text = view.describe();
  console.log(`${again} ${text}`);
}

// A class implementor is shared, not moved.
function shared(): void {
  const view: View = new Badge("first");
  if (view instanceof Badge) {
    view.rename("second");
    const kept = keepBadge(view);
    const alias: Badge = view;
    const text = view.describe();
    console.log(`${kept} ${alias.label} ${text}`);
  }
}

// Generic implementors and generic trait instances.
function generic(): void {
  let counter: Source<i32> = Counter({ n: 4 });
  let fixed: Source<i32> = Fixed<i32>({ value: 9 });
  if (counter instanceof Counter) counter.n = counter.n * 10;
  if (fixed instanceof Fixed<i32>) fixed.value = fixed.value + 1;
  const counterFixed = counter instanceof Fixed<i32>;
  const first = counter.next();
  const second = fixed.next();
  console.log(`${first} ${second} ${counterFixed} ${counter instanceof Echo<String>}`);
}

// A negated check that continues or breaks keeps its proof for the rest of
// the loop body.
function loops(): void {
  let total: i32 = 0;
  let round = 0;
  while (round < 4) {
    round = round + 1;
    let view: View = Line({ width: round });
    if (round % 2 == 0) view = Note({ text: "even", count: round });
    if (!(view instanceof Note)) continue;
    total = total + view.count;
  }
  while (true) {
    const view: View = Line({ width: 6 });
    if (!(view instanceof Line)) break;
    total = total + view.width;
    break;
  }
  console.log(`loops ${total}`);
}

async function tick(): i32 { return 1; }

async function suspended(): i32 {
  let view: View = Note({ text: "async", count: 5 });
  const one = await tick();
  if (view instanceof Note) {
    view.count = view.count + one;
    const two = await tick();
    return width(view) + two;
  }
  return 0;
}

async function main(): i32 {
  inPlace();
  moves();
  copies();
  shared();
  generic();
  loops();
  const total = await suspended();
  console.log(`${total}`);
  return 0;
}
