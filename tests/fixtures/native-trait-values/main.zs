// Trait values: structs boxed and classes held by reference behind one trait,
// dispatched at run time, and dropped through the implementor's cleanup.
import console from "std/console";
import { Frame, Repeat, Source, View, drain, totalWidth } from "./view.zs";

struct Split implements View {
  ratio: f64;
  name: String;
  function measure(width: f64): f64 { return width * this.ratio; }
  function render(inout frame: Frame): void { frame.log = `${frame.log}[${this.name}]`; }
}

class WebPane implements View {
  url: String;
  function measure(width: f64): f64 { return width; }
  function render(inout frame: Frame): void { frame.log = `${frame.log}<${this.url}>`; }
}

// Zapp case 1: a runtime holding its scheduler as a trait value.
trait Scheduler {
  function schedule(inout this, job: i32): void;
  function pending(): usize;
}

struct Queue implements Scheduler {
  jobs: Array<i32>;
  function schedule(inout this, job: i32): void { this.jobs.push(job); }
  function pending(): usize { return this.jobs.length; }
}

struct Runtime {
  scheduler: Scheduler;
}

// Zapp case 2: one observer list over different generic instances.
trait Observer {
  function notify(in event: String): String;
}

// A consuming requirement: only structs declare `move this`.
trait Consumable {
  function finish(move this): i32;
}

struct Memo<T> implements Observer, Consumable {
  value: T;
  hits: i32;
  function notify(in event: String): String { return `memo:${event}`; }
  function finish(move this): i32 { return this.hits; }
}

class Effect implements Observer {
  label: String;
  function notify(in event: String): String { return `${this.label}:${event}`; }
}

trait Parser {
  function parse(in text: String): i32 throws String;
}

struct Digits implements Parser {
  function parse(in text: String): i32 throws String {
    if (text.byteLength == 0) throw "empty";
    return text.byteLength == 3 ? 3 : 1;
  }
}

// A generic trait instance over a type this module declares.
struct Word {
  text: String;
}

struct Words implements Source<Word> {
  texts: Array<String>;
  at: usize;
  function next(inout this): Option<Word> {
    if (this.at >= this.texts.length) return Option<Word>.none;
    const text = copy this.texts[this.at];
    this.at = this.at + 1;
    return Option.some(Word({ text }));
  }
}

function joinWords(inout source: Source<Word>): String {
  let joined = "";
  let going = true;
  while (going) {
    match (source.next()) {
      some(word) => joined = `${joined}${word.text};`;
      none => going = false;
    }
  }
  return joined;
}

function pane(in url: String): View {
  return new WebPane({ url: copy url });
}

function describe(in view: View): f64 {
  return view.measure(10.0);
}

function main(): i32 {
  // Zapp case 3: children of kinds the app defines, pushed as trait values.
  let children = Array<View>();
  children.push(Split({ ratio: 0.5, name: "left" }));
  const web = new WebPane({ url: "z.dev" });
  children.push(web);
  children.push(pane("docs"));
  let frame = Frame({ log: "" });
  for (const child of children) { child.render(inout frame); }
  const width = totalWidth(children, 100.0);
  const lent = Split({ ratio: 0.25, name: "lent" });
  const viewed = describe(lent);
  console.log(`${frame.log} ${width} ${viewed}`);

  let runtime = Runtime({ scheduler: Queue({ jobs: Array<i32>() }) });
  runtime.scheduler.schedule(1);
  runtime.scheduler.schedule(2);
  console.log(`pending ${runtime.scheduler.pending()}`);

  let observers = Array<Observer>();
  observers.push(Memo<i32>({ value: 1, hits: 3 }));
  observers.push(Memo<String>({ value: "s", hits: 4 }));
  observers.push(new Effect({ label: "fx" }));
  let notes = "";
  for (const observer of observers) {
    const note = observer.notify("tick");
    notes = `${notes}${note} `;
  }
  let last: Consumable = Memo<i32>({ value: 0, hits: 7 });
  const finished = last.finish();
  last = Memo<String>({ value: "later", hits: 9 });
  const again = last.finish();
  console.log(`${notes}${finished} ${again}`);

  const parser: Parser = Digits({});
  const parsed = attempt parser.parse("abc");
  const failed = attempt parser.parse("");
  const ok = match (parsed) { success(value) => value; failure(_) => -1; };
  const bad = match (failed) { success(value) => value; failure(_) => -1; };
  console.log(`parse ${ok} ${bad}`);

  let ints: Source<i32> = Repeat<i32>({ value: 3, left: 4 });
  const total = drain(inout ints);
  let texts = Array<String>();
  texts.push("a");
  texts.push("b");
  let words: Source<Word> = Words({ texts, at: 0 });
  const listed = joinWords(inout words);
  words = Repeat<Word>({ value: Word({ text: "r" }), left: 2 });
  const repeated = joinWords(inout words);
  console.log(`source ${total} ${listed} ${repeated}`);
  return 0;
}
