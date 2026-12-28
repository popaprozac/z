import console from "std/console";
import { Generator, Iterator } from "std/iteration";
import { Mutex } from "std/sync";

// Text on the heap: reading it after its object is freed reads freed memory.
function text(name: String, n: i32): String {
  return `the ${name} with a title long enough for the heap, number ${n}`;
}

class Page {
  title: String;
  rows: Array<String>;
  note: Option<String>;

  function run(work: () => void): void {
    work();
    console.log(this.title);
  }

  deinit { console.log(`freed ${this.title}`); }
}

function page(name: String, n: i32): Page {
  return new Page({
    title: text(copy name, n),
    rows: Array<String>(text("first row", n), text("second row", n)),
    note: Option.some(text("note", n)),
  });
}

struct Slot {
  page: Page;
  label: String;
}

enum State {
  closed,
  open Page,
}

class App {
  page: Page;
  slot: Slot;
  state: State;
  current: Option<Page>;
  pages: Array<Page>;
  click: () => void;
  handlers: Array<(index: i32) => void>;

  // Drops every page and function the app holds.
  function clear(inout this): void {
    this.page = page("empty page", 0);
    this.slot = Slot({ page: page("empty slot", 0), label: "" });
    this.state = State.closed;
    this.current = Option<Page>.none;
    this.pages = Array<Page>();
    this.click = (): void => {};
    this.handlers = Array<(index: i32) => void>();
  }

  function press(): void { this.click(); }

  function emit(): void {
    for (const handler of this.handlers) {
      handler(7);
    }
  }
}

function makeApp(): App {
  return new App({
    page: page("page", 1),
    slot: Slot({ page: page("slot page", 2), label: text("label", 2) }),
    state: State.open(page("open page", 3)),
    current: Option.some(page("current page", 4)),
    pages: Array<Page>(page("listed page", 5), page("listed page", 6)),
    click: (): void => {},
    handlers: Array<(index: i32) => void>(),
  });
}

function clearing(app: App): () => void {
  return move (): void => {
    let change = app;
    change.clear();
  };
}

// The object a method runs on, read from a field and through a struct.
function receivers(): void {
  const app = makeApp();
  app.page.run(clearing(app));
  const other = makeApp();
  other.slot.page.run(clearing(other));
}

function show(in page: Page, work: () => void): void {
  work();
  console.log(page.title);
}

function showText(in title: String, work: () => void): void {
  work();
  console.log(title);
}

function showRows(rows: Slice<String>, work: () => void): void {
  work();
  console.log(rows[1]);
}

// An object lent to a parameter, and the object that a lent value lies in.
function lent(): void {
  const first = makeApp();
  show(first.page, clearing(first));
  const second = makeApp();
  showText(second.page.title, clearing(second));
  const third = makeApp();
  showRows(third.page.rows, clearing(third));
  const fourth = makeApp();
  show(fourth.pages[1], clearing(fourth));
}

function listen(app: App): void {
  const told = text("handler", 8);
  const same = app;
  let change = app;
  change.click = move (): void => {
    let changed = same;
    changed.clear();
    console.log(told);
  };
  const word = text("handler", 9);
  const again = app;
  const handler = move (index: i32): void => {
    let changed = again;
    changed.clear();
    console.log(`${word}, given ${index}`);
  };
  change.handlers.push(handler);
}

// A stored function that takes itself out of the object while it runs.
function functions(): void {
  const app = makeApp();
  listen(app);
  app.press();
  const other = makeApp();
  listen(other);
  other.emit();
}

function firstTitle(in app: App, work: () => void): String {
  for (const listed of app.pages) {
    work();
    return copy listed.title;
  }
  return "no page";
}

// A loop's item and the object it reads its list from, however a pass ends.
function loops(): void {
  const app = makeApp();
  const work = clearing(app);
  for (const listed of app.pages) {
    work();
    console.log(listed.title);
  }
  const other = makeApp();
  const clear = clearing(other);
  for (const row of other.page.rows) {
    clear();
    console.log(row);
  }
  const third = makeApp();
  const title = firstTitle(third, clearing(third));
  console.log(title);
}

function openTitle(in app: App, work: () => void): String {
  match (in app.state) {
    open(shown) => {
      work();
      return copy shown.title;
    }
    closed => return "closed";
  }
}

// A `match` payload and the object it reads its value from.
function matches(): void {
  const app = makeApp();
  const title = openTitle(app, clearing(app));
  console.log(title);
  const other = makeApp();
  const work = clearing(other);
  match (in other.current) {
    some(shown) => {
      work();
      console.log(shown.title);
    }
    none => console.log("no page");
  }
  const third = makeApp();
  const clear = clearing(third);
  match (in third.page.note) {
    some(note) => {
      clear();
      console.log(note);
    }
    none => console.log("no note");
  }
}

function next(app: App): String {
  let change = app;
  change.clear();
  return text("next row", 9);
}

function second(app: App): usize {
  let change = app;
  change.clear();
  return 1;
}

// What a built-in operation reads before a later part of it calls something.
function operands(): void {
  let app = makeApp();
  app.page.rows.push(next(app));
  const other = makeApp();
  const joined = `${other.page.title} and ${next(other)}`;
  console.log(joined);
  const third = makeApp();
  if (third.page.title == next(third)) console.log("the same");
  const fourth = makeApp();
  const row = copy fourth.page.rows[second(fourth)];
  console.log(row);
  let fifth = makeApp();
  fifth.page.rows[second(fifth)] = text("new row", 9);
}

// Only the part that is reached holds anything.
function chosen(first: boolean, in app: App, work: () => void): boolean {
  return first && shows(app.page, work) || shows(app.pages[0], work);
}

function shows(in page: Page, work: () => void): boolean {
  work();
  return page.title.byteLength > 3;
}

function reached(): void {
  const app = makeApp();
  console.log(`${chosen(true, app, clearing(app))}`);
  const other = makeApp();
  console.log(`${chosen(false, other, clearing(other))}`);
}

trait View {
  function draw(work: () => void): void;
}

struct Plain implements View {
  title: String;

  function draw(work: () => void): void {
    work();
    console.log(this.title);
  }
}

class Label implements View {
  title: String;

  function draw(work: () => void): void {
    work();
    console.log(this.title);
  }

  deinit { console.log(`freed ${this.title}`); }
}

class Window {
  view: View;
  views: Array<View>;

  function clear(inout this): void {
    this.view = Plain({ title: "" });
    this.views = Array<View>();
  }
}

function makeWindow(): Window {
  return new Window({
    view: Plain({ title: text("plain view", 1) }),
    views: Array<View>(new Label({ title: text("label", 2) }), Plain({ title: text("plain view", 3) })),
  });
}

function closing(window: Window): () => void {
  return move (): void => {
    let change = window;
    change.clear();
  };
}

// A trait value, whether it holds a struct or an object.
function views(): void {
  const window = makeWindow();
  window.view.draw(closing(window));
  const other = makeWindow();
  const close = closing(other);
  for (const view of other.views) {
    view.draw(close);
  }
}

class Counter {
  counts: Mutex<Array<i32>>;

  function replace(inout this): void { this.counts = Mutex<Array<i32>>(Array<i32>(9)); }
}

// The lock stays with the Mutex it was taken on.
function locks(): void {
  const counter = new Counter({ counts: Mutex<Array<i32>>(Array<i32>(1, 2)) });
  const same = counter;
  const replace = move (): void => {
    let change = same;
    change.replace();
  };
  counter.counts.withLock((inout counts: Array<i32>): void => {
    replace();
    counts.push(3);
    console.log(`${counts.length}`);
  });
  counter.counts.withLock((inout counts: Array<i32>): void => {
    console.log(`${counts.length}`);
  });
}

struct Countdown implements Iterator<i32> {
  left: i32;

  function next(inout this): Option<i32> {
    if (this.left == 0) return Option<i32>.none;
    this.left = this.left - 1;
    return Option.some(this.left);
  }
}

class Clock {
  seconds: i32;

  function countdown(work: () => void): Countdown {
    work();
    return Countdown({ left: this.seconds });
  }

  deinit { console.log(`freed clock ${this.seconds}`); }
}

function ticks(): Generator<i32> {
  yield 1;
  yield 2;
}

class Tower {
  clock: Clock;
  ticks: () => Generator<i32>;

  function stop(inout this): void { this.clock = new Clock({ seconds: 0 }); }
}

class Shelf {
  first: Option<Clock>;

  function clear(inout this): void { this.first = Option<Clock>.none; }
}

// What a call after `?.` runs on.
function chained(): void {
  const shelf = new Shelf({ first: Option.some(new Clock({ seconds: 5 })) });
  const same = shelf;
  const clear = move (): void => {
    let change = same;
    change.clear();
  };
  const left = shelf.first?.countdown(clear);
  match (left) {
    some(found) => console.log(`${found.left}`);
    none => console.log("none");
  }
  shelf.first?.countdown(clear);
}

// Runs `before` ahead of each step.
class Echo implements Iterator<String> {
  name: String;
  left: i32;
  before: () => void;

  function next(inout this): Option<String> {
    this.before();
    if (this.left == 0) return Option<String>.none;
    this.left = this.left - 1;
    return Option.some(`${this.name}, ${this.left} left`);
  }

  deinit { console.log(`freed ${this.name}`); }
}

function echo(name: String, n: i32, before: () => void): Echo {
  return new Echo({ name: text(name, n), left: 2, before });
}

class Radio {
  echo: Echo;
  other: Iterator<String>;
  ticks: Generator<i32>;
}

function radio(n: i32): Radio {
  return new Radio({ echo: echo("echo", n, (): void => {}), other: echo("other echo", n, (): void => {}), ticks: ticks() });
}

class Studio {
  radio: Radio;
}

function firstWord(studio: Studio): String {
  let open = studio;
  for (const word of inout open.radio.echo) {
    return word;
  }
  return "silent";
}

// What a loop steps can be dropped by its own step or by the body. The next pass
// steps what the place holds then.
function stepped(): void {
  const studio = new Studio({ radio: radio(1) });
  const same = studio;
  let changed = studio;
  changed.radio.echo = echo("dropped echo", 1, move (): void => {
    let change = same;
    change.radio = radio(2);
  });
  for (const word of inout changed.radio.echo) {
    console.log(word);
  }
  changed.radio = radio(3);
  let passes = 0;
  for (const word of inout changed.radio.other) {
    console.log(word);
    passes = passes + 1;
    if (passes == 1) { changed.radio = radio(4); }
  }
  passes = 0;
  for (const tick of changed.radio.ticks) {
    console.log(`tick ${tick}`);
    passes = passes + 1;
    if (passes == 1) { changed.radio = radio(5); }
  }
  const heard = firstWord(studio);
  console.log(heard);
}

// What a loop makes its own iterator with.
function made(): void {
  const tower = new Tower({ clock: new Clock({ seconds: 2 }), ticks });
  const same = tower;
  const stop = move (): void => {
    let change = same;
    change.stop();
  };
  for (const left of tower.clock.countdown(stop)) {
    console.log(`${left}`);
  }
  for (const tick of tower.ticks()) {
    console.log(`${tick}`);
  }
}

trait Job {
  function run(work: () => void): usize;
  function finish(move this): usize;
}

struct Print implements Job {
  page: Page;
  copies: usize;

  function run(work: () => void): usize {
    work();
    return this.copies;
  }

  function finish(move this): usize { return this.copies + 100; }
}

class Queue {
  jobs: Array<Job>;
  prints: Array<Print>;
}

function queue(n: i32): Queue {
  const job: Job = Print({ page: page("print", n), copies: 3 });
  return new Queue({ jobs: Array<Job>(job), prints: Array<Print>() });
}

// A struct that leaves its trait value while a method runs on it: the method
// finds it empty, and what left is released once.
function taken(): void {
  const first = queue(1);
  const one = first;
  const finish = move (): void => {
    let change = one;
    match (change.jobs.pop()) {
      some(job) => {
        const done = job.finish();
        console.log(`${done}`);
      }
      none => {}
    }
  };
  const left = first.jobs[0].run(finish);
  console.log(`${left}`);
  const second = queue(2);
  const other = second;
  const store = move (): void => {
    let change = other;
    match (change.jobs.pop()) {
      some(job) => {
        if (job instanceof Print) { change.prints.push(move job); }
      }
      none => {}
    }
  };
  const after = second.jobs[0].run(store);
  console.log(`${after} ${second.prints.length} ${second.prints[0].page.title}`);
}

function main(): i32 {
  console.log("receivers");
  receivers();
  console.log("lent");
  lent();
  console.log("functions");
  functions();
  console.log("loops");
  loops();
  console.log("matches");
  matches();
  console.log("operands");
  operands();
  console.log("reached");
  reached();
  console.log("views");
  views();
  console.log("locks");
  locks();
  console.log("stepped");
  stepped();
  console.log("made");
  made();
  console.log("chained");
  chained();
  console.log("taken");
  taken();
  return 0;
}
