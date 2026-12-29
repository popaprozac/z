import console from "std/console";
import process from "std/process";
import { Map, Set } from "std/collections";
import { Hashable, Hasher } from "std/hash";
import { Generator } from "std/iteration";
import { TextBuffer } from "std/text";
import c from "./native-text-views.h";

struct Header {
  name: String;
  value: String;

  function initial(): view String { return this.name.viewBytes(0, 1); }
  function longer(in other: String): view String {
    if (other.byteLength > this.name.byteLength) return other;
    return this.name;
  }
}

class Page {
  title: String;
  readonly name: String;

  function wider(in text: String): boolean { return this.title.byteLength > text.byteLength; }
}

trait Measured { function measure(in text: String): usize; }

struct Ruler implements Measured {
  step: usize;

  function measure(in text: String): usize { return text.byteLength * this.step; }
}

// Two lines are the same when their first two bytes are.
readonly struct Line implements Hashable {
  text: String;

  function equals(in other: Line): boolean { return this.text.viewBytes(0, 2) == other.text.viewBytes(0, 2); }
  function hash(inout hasher: Hasher): void { hasher.add(this.text.viewBytes(0, 2)); }
}

function shout(in text: String): String {
  return `${text}!`;
}

function pick(flag: boolean, in text: String): String {
  const part = flag ? text.viewBytes(0, 5) : text.viewBytes(6, 11);
  return copy part;
}

function count(in text: String, in needle: String): i32 {
  let found = 0;
  let at: usize = 0;
  while (at + needle.byteLength <= text.byteLength) {
    if (text.viewBytes(at, at + needle.byteLength) == needle) found = found + 1;
    at = at + 1;
  }
  return found;
}

function reading(): void {
  const text = "hello world".copyBytes(0, 11);
  const word = text.viewBytes(6, 11);
  console.log(word, word.byteLength, word.byteAt(0));
  const loud = shout(word);
  const quiet = shout(text.viewBytes(0, 1));
  console.log(`[${word}] ${loud} ${quiet}`, word == "world", word.startsWith("wor"));
  const inner = word.viewBytes(1, 3);
  const kept: String = copy inner;
  console.log(inner, kept);
  const one = pick(true, text);
  const two = pick(false, text);
  console.log(one, two, count("a-b-c-", "-"), count(text, "l"), count(text, "lo"));
  const literal = "café 😀";
  console.log(literal.viewBytes(3, 5), literal.viewBytes(6, 10), literal.viewBytes(3, 3).isEmpty);
}

// Parts of fields, list items and Map keys, and one of two parts.
function places(): void {
  const text = "hello".copyBytes(0, 5);
  const header = Header({ name: copy text, value: "there".copyBytes(0, 5) });
  const page = new Page({ title: copy text, name: "world".copyBytes(0, 5) });
  const first = header.name.viewBytes(0, 1);
  const title = page.title.viewBytes(0, 4);
  const name = page.name.viewBytes(1, 4);
  console.log(first, title, name);
  const words = Array<String>("alpha", "beta");
  for (const item of words) {
    const head = item.viewBytes(0, 2);
    if (head == "al" || item.viewBytes(2, 4) == "ta") console.log(head);
  }
  let scores = Map<String, i32>();
  scores.set("ell", 7);
  console.log(scores.get(text.viewBytes(1, 4)) ?? 0, scores.has(first));
  const whole = view text;
  let seen = Set<String>();
  seen.add(copy text);
  console.log(seen.has(whole), seen.has(text.viewBytes(0, 4)), seen.delete(whole));
  const chosen = first == "h" ? title : name;
  const size = (): usize => chosen.byteLength + name.byteLength;
  const measure = (in part: String): usize => part.byteLength;
  console.log(chosen, size(), measure(whole), measure(title), measure(text.viewBytes(0, 2)));
}

// A view lent to methods, and read by the library's own types.
function lending(): void {
  const text = "hello".copyBytes(0, 5);
  const whole = view text;
  const part = text.viewBytes(1, 4);
  const page = new Page({ title: "four", name: "" });
  const ruler = Ruler({ step: 10 });
  const measured: Measured = Ruler({ step: 100 });
  console.log(page.wider(part), page.wider(whole), ruler.measure(part), measured.measure(whole));
  const none: Option<String> = Option.none;
  let buffer = TextBuffer();
  buffer.append(part);
  buffer.append(whole);
  buffer.append(text.viewBytes(0, 1));
  buffer.append(none ?? "-");
  const marked = `${whole}!`;
  buffer.append(marked);
  const joined = buffer.finish();
  let lines = Set<Line>();
  lines.add(Line({ text: copy text }));
  const same = Line({ text: "help".copyBytes(0, 4) });
  const other = Line({ text: "halt".copyBytes(0, 4) });
  console.log(joined, lines.has(same), lines.has(other));
}

// C text ends at a zero byte, so C gets a copy of a part with text after it.
function cSize(in text: String): usize { return c.text_size(text); }

function after(in text: String, in mark: String): String {
  return unsafe {
    const found: cstring = c.text_after(text, mark);
    select String.from(found);
  };
}

function toC(): void {
  const text = "key:value;more:less".copyBytes(0, 19);
  const pair = text.viewBytes(0, 9);
  console.log(c.text_size(text), c.text_size(pair), cSize(pair), cSize(text));
  console.log(c.text_sizes(text.viewBytes(0, 3), text.viewBytes(10, 14)), c.text_size(text.viewBytes(10, 19)));
  const middle = after(pair, ":");
  const end = after(text.viewBytes(10, 19), ":");
  console.log(middle, end);
}

// Views that functions return: a part, the whole text, or a literal.
function scheme(in url: String): view String {
  let end: usize = 0;
  while (end < url.byteLength && url.byteAt(end) != 58) { end = end + 1; }
  if (end == url.byteLength) return "";
  return url.viewBytes(0, end);
}

function valueOf(in header: Header): view String { return header.value; }
function itemAt(in list: Array<String>, at: usize): view String { return list[at]; }
function through(in url: String): view String { return scheme(url); }

function either(first: boolean, in a: String, in b: String): view String {
  return first ? a.viewBytes(0, 1) : b.viewBytes(1, 2);
}

function isSet(in name: String): boolean {
  return match (attempt process.environment(name)) {
    success(found) => match (in found) {
      some(value) => value.byteLength > 0;
      none => false;
    }
    failure(_) => false;
  };
}

// The system reads a variable's name up to a zero, and an `S` follows this one.
function toSystem(): void {
  const names = "PATHS".copyBytes(0, 5);
  console.log(isSet(names.viewBytes(0, 4)), isSet(names));
  match (attempt process.environment(names.viewBytes(0, 4))) {
    success(found) => match (in found) {
      some(_) => console.log("set");
      none => console.log("not set");
    }
    failure(error) => console.log(error);
  }
}

function returning(): void {
  const url = "https://z.dev/a".copyBytes(0, 15);
  const found = scheme(url);
  const none = scheme("no colon");
  console.log(found, scheme(url).byteLength, through(url), none.isEmpty, scheme("ftp://x"));
  if (scheme(url) == "https") console.log(`<${scheme(url)}>`, c.text_size(scheme(url)));
  const header = Header({ name: "host".copyBytes(0, 4), value: "z.dev".copyBytes(0, 5) });
  console.log(header.initial(), valueOf(header), header.longer(url), header.longer(found));
  const list = Array<String>("alpha", "beta");
  const second = itemAt(list, 1);
  console.log(second, either(true, url, second), either(false, url, second));
  const kept = copy scheme(url);
  let counts = Map<String, i32>();
  counts.set(copy kept, 1);
  console.log(kept, counts.has(scheme(url)), counts.get(through(url)) ?? 0);
  scheme(url);
}

function sizes(text: String): Generator<usize> {
  let at: usize = 0;
  while (at < 2) {
    if (text.viewBytes(at, at + 2) == "el") yield 100;
    yield text.viewBytes(at, at + 2).byteLength + at;
    at = at + 1;
  }
}

function main(): i32 {
  reading();
  places();
  lending();
  toC();
  toSystem();
  returning();
  let steps = sizes("hello".copyBytes(0, 5));
  for (const size of steps) { console.log(size); }
  return 0;
}
