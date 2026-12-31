import console from "std/console";
import { Generator } from "std/iteration";
import { TextBuffer } from "std/text";
import { delay } from "std/time";

// `type Watch = Weak<Item>` is `Weak<Item>` under another name: passing one,
// storing it, or reading it from a field, a list, an Option or a closure
// shares it, and each object is still released once. Then every place that can
// change a TextBuffer, through the method that adds one code point.

class Item {
  readonly id: i32;

  deinit {
    console.log(`released ${this.id}`);
  }
}

type First = Weak<Item>;
type Watch = First;
type Maybe = Option<Watch>;

struct Pair {
  left: Watch;
  right: First;
  size: i32;
}

class Keeper {
  watch: Watch;

  function first(): Watch {
    return this.watch;
  }

  function both(): boolean {
    const held = this.watch;
    return alive(held) && alive(this.watch) && alive(held);
  }

  async function wait(): boolean {
    const now = alive(this.watch) && alive(this.watch);
    await delay(1);
    return now && alive(this.watch) && alive(this.watch);
  }
}

function alive(watch: Watch): boolean {
  return match (attempt watch.upgrade()) { success(_) => true; failure(_) => false; };
}

function seen(maybe: Maybe): boolean {
  return match (maybe) { some(watch) => alive(watch) && alive(watch); none => false; };
}

function expired(id: i32): Watch {
  const item = new Item({ id });
  const watch: Watch = weak item;
  console.log(`made ${alive(watch)}`);
  return watch;
}

function keep(item: Item): Keeper {
  const watch: Watch = weak item;
  const first = new Keeper({ watch });
  const second = new Keeper({ watch });
  return alive(watch) ? first : second;
}

function pick(first: Watch, second: Watch, flag: boolean): Watch {
  if (flag) return first;
  return second;
}

function later(watch: Watch): () => boolean {
  return move (): boolean => {
    const held = watch;
    return alive(held) && alive(watch) && alive(held);
  };
}

function handles(watch: Watch): Generator<Watch> {
  yield watch;
  const kept = watch;
  yield kept;
  yield watch;
}

function plain(watch: Weak<Item>): boolean {
  return alive(watch) && alive(watch);
}

function passed(): void {
  const item = new Item({ id: 1 });
  const watch: Watch = weak item;
  const first: First = watch;
  console.log(`passed ${alive(watch)} ${alive(watch)} ${plain(watch)} ${alive(first)} ${alive(watch)}`);
  const pair = Pair({ left: watch, right: watch, size: 1 });
  const wider = Pair({ ...pair, size: 2 });
  console.log(`pair ${alive(pair.left)} ${alive(pair.right)} ${alive(wider.left)} ${wider.size}`);
  let list = Array<Watch>();
  list.push(watch);
  list.push(watch);
  for (const one of list) {
    console.log(`list ${alive(one)} ${alive(list[0])}`);
  }
  const maybe: Maybe = Option.some(watch);
  console.log(`option ${seen(maybe)} ${seen(maybe)} ${alive(watch)}`);
  for (const found of handles(watch)) {
    console.log(`yielded ${alive(found)} ${alive(found)}`);
  }
}

function chosen(): void {
  const item = new Item({ id: 2 });
  const other = new Item({ id: 3 });
  const watch: Watch = weak item;
  const far: Watch = weak other;
  let index: i32 = 0;
  while (index < 3) {
    const one = pick(watch, far, index == 1);
    match (attempt one.upgrade()) {
      success(found) => console.log(`chosen ${found.id}`);
      failure(_) => console.log("gone");
    }
    index = index + 1;
  }
}

function released(): void {
  const gone = expired(4);
  console.log(`gone ${alive(gone)} ${alive(gone)}`);
  let check: () => boolean = (): boolean => false;
  if (true) {
    const item = new Item({ id: 5 });
    let watch: Watch = gone;
    watch = weak item;
    const lent = (): boolean => alive(watch) && alive(watch);
    check = later(watch);
    console.log(`closure ${lent()} ${check()} ${check()} ${alive(watch)}`);
  }
  console.log(`closure ${check()}`);
}

class Page {
  text: TextBuffer;

  function add(inout this, point: u32): void {
    this.text.appendCodePoint(point);
  }
}

struct Sheet {
  text: TextBuffer;

  function add(inout this, point: u32): void {
    this.text.appendCodePoint(point);
  }
}

function add(inout text: TextBuffer): void {
  text.appendCodePoint(233);
}

function sizes(): Generator<usize> {
  let text = TextBuffer();
  text.appendCodePoint(65);
  yield text.byteLength;
  text.appendCodePoint(128640);
  yield text.byteLength;
}

function written(): void {
  let text = TextBuffer();
  const more = (): void => { text.appendCodePoint(128640); };
  more();
  add(inout text);
  const made = text.finish();
  let page = new Page({ text: TextBuffer() });
  page.add(65);
  page.text.appendCodePoint(233);
  let sheet = Sheet({ text: TextBuffer() });
  sheet.add(66);
  sheet.text.appendCodePoint(937);
  console.log(`${made} ${page.text.byteLength} ${sheet.text.byteLength}`);
  for (const size of sizes()) {
    console.log(`size ${size}`);
  }
}

async function main(): i32 {
  passed();
  chosen();
  released();
  const item = new Item({ id: 6 });
  const keeper = keep(item);
  console.log(`keeper ${keeper.both()} ${alive(keeper.first())} ${alive(keeper.watch)}`);
  const now = await keeper.wait();
  const again = await keeper.wait();
  console.log(`waited ${now} ${again}`);
  written();
  return 0;
}
