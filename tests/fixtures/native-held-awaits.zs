import console from "std/console";
import { delay } from "std/time";

// An awaited call, or a task, can be lent what a class field or an element
// holds while another task replaces it. The object stays alive until the call
// is done: each "freed" line follows the last use.

trait Shown { function show(): usize; }

class Page implements Shown {
  title: String;
  rows: Array<String>;
  function show(): usize { return this.title.byteLength; }
  deinit { console.log(`freed ${this.title}`); }
}

struct Label implements Shown {
  name: String;
  function show(): usize { return this.name.byteLength; }
}

struct Row { name: String; }

class App {
  page: Page;
  pages: Array<Page>;
  shown: Shown;

  function clear(inout this): void {
    const label: Shown = Label({ name: "none" });
    this.page = page("empty");
    this.pages = Array<Page>();
    this.shown = label;
    console.log("cleared");
  }

  async function own(): usize { return await measure(this.page); }
}

class Reader {
  extra: usize;
  async function read(in held: Page): usize { await delay(10); return held.title.byteLength + this.extra; }
  async function risky(in held: Page): usize throws String {
    await delay(10);
    if (held.rows.length > 1) throw copy held.title;
    return held.title.byteLength;
  }
}

function page(title: String): Page {
  return new Page({ title: copy title, rows: Array<String>(`${title}'s first row`, `${title}'s second row`) });
}

function open(name: String): App {
  const shown: Shown = page(`${name} shown`);
  return new App({ page: page(`${name} page`), pages: Array<Page>(page(`${name} element`)), shown });
}

async function clearing(app: App): void { await delay(2); let change = app; change.clear(); }

async function measure(in held: Page): usize { await delay(10); return held.title.byteLength; }
async function words(in held: String): usize { await delay(10); return held.byteLength; }
async function show(in held: Shown): usize { await delay(10); return held.show(); }
async function width(in held: Row): usize { await delay(1); return held.name.byteLength; }
async function number(in held: i32): i32 { await delay(1); return held; }
async function later(value: i32): i32 { await delay(1); return value; }
async function lines(held: Slice<String>): usize {
  await delay(10);
  let total: usize = 0;
  for (const line of held) { total = total + line.byteLength; }
  return total;
}

async function returned(app: App): usize { return await measure(app.page); }
async function stored(app: App): usize { const n = await measure(app.pages[0]); return n + 1; }
async function text(app: App): usize { return await words(app.page.title); }
async function traitValue(app: App): usize { const n = await show(app.shown); return n; }
async function slice(app: App): usize { const n = await lines(app.page.rows); return n; }
async function method(app: App): usize { const reader = new Reader({ extra: 100 }); return await reader.read(app.page); }
async function thrown(app: App): usize throws String {
  const reader = new Reader({ extra: 0 });
  return try await reader.risky(app.pages[0]);
}
async function scoped(app: App): usize {
  let total: usize = 0;
  async scope {
    const first = task measure(app.page);
    const second = task words(app.page.title);
    total = await first + await second;
  }
  return total;
}

function closure(app: App): async () => usize { return async move (): usize => await measure(app.page); }

// An element that owns its text is lent where it is, and freed once.
async function elements(): String {
  const names = Array<String>(`a name of ${20} letters`, `another name of ${25} letters`);
  const rows = Array<Row>(Row({ name: `a row named ${1}` }));
  const numbers = Array<i32>(4, 5);
  const work = task later(7);
  const a = await words(names[1]);
  const b = await width(rows[0]);
  const c = await words(rows[0].name);
  const d = await number(numbers[1]);
  const e = await work;
  return `${a} ${b} ${c} ${d} ${e} ${names[1].byteLength}`;
}

async function cancelled(app: App): void {
  async scope {
    const reading = task measure(app.page);
    const other = task clearing(app);
    await other;
    await reading.cancel();
    console.log("cancelled");
  }
}

async function main(): i32 {
  const a = open("returned"); const clearsA = task clearing(a);
  const n1 = await returned(a); await clearsA; console.log(`returned ${n1}`);
  const b = open("stored"); const clearsB = task clearing(b);
  const n2 = await stored(b); await clearsB; console.log(`stored ${n2}`);
  const c = open("text"); const clearsC = task clearing(c);
  const n3 = await text(c); await clearsC; console.log(`text ${n3}`);
  const d = open("trait"); const clearsD = task clearing(d);
  const n4 = await traitValue(d); await clearsD; console.log(`trait ${n4}`);
  const e = open("slice"); const clearsE = task clearing(e);
  const n5 = await slice(e); await clearsE; console.log(`slice ${n5}`);
  const f = open("method"); const clearsF = task clearing(f);
  const n6 = await method(f); await clearsF; console.log(`method ${n6}`);
  const g = open("own"); const clearsG = task clearing(g);
  const n7 = await g.own(); await clearsG; console.log(`own ${n7}`);
  const h = open("thrown"); const clearsH = task clearing(h);
  match (attempt await thrown(h)) {
    success(n) => console.log(`${n}`);
    failure(message) => console.log(`threw ${message}`);
  }
  await clearsH;
  const i = open("scoped"); const clearsI = task clearing(i);
  const n8 = await scoped(i); await clearsI; console.log(`scoped ${n8}`);
  const j = open("closure"); const clearsJ = task clearing(j);
  const run = closure(j); const n9 = await run(); await clearsJ; console.log(`closure ${n9}`);
  const k = open("cancelled"); await cancelled(k);
  const made = await elements();
  console.log(made);
  return 0;
}
