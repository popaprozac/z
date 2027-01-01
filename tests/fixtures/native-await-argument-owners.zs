// What an argument of an awaited call reads through a class's field is kept
// while the argument is worked out, and let go before the function waits.
import console from "std/console";
import { delay } from "std/time";

class Searches {
  last: String;
  deinit { console.log(`gone ${this.last}`); }
  function text(): String { return copy this.last; }
  function size(): i32 { return this.last.byteLength == 5 ? 5 : 0; }
}

struct Query { text: String; size: i32; }

async function find(text: String, step: i32): i32 {
  await delay(1);
  console.log(`find ${text}`);
  return step;
}

async function ask(query: Query): i32 {
  await delay(1);
  console.log(`ask ${query.text} ${query.size}`);
  return query.size;
}

async function strict(text: String): i32 throws String {
  await delay(1);
  throw `no ${text}`;
}

class Page {
  searches: Searches;
  list: Array<Searches>;

  async function seek(text: String, step: i32): i32 {
    await delay(1);
    console.log(`seek ${text}`);
    return step;
  }

  async function next(): i32 { return await this.seek(this.searches.text(), 1); }

  // The next argument puts another object there: the first one goes before
  // the wait.
  async function replaced(): i32 { return await find(this.searches.text(), replace(this)); }

  function swap(inout this): void { this.searches = new Searches({ last: "third" }); }
}

function replace(page: Page): i32 {
  let changed = page;
  changed.swap();
  return changed.searches.size();
}

async function element(page: Page): i32 {
  const got = await find(page.list[1].text(), page.list[0].size());
  return got + 1;
}

async function inStruct(page: Page): i32 {
  return await ask(Query({ text: `<${page.searches.text()}>`, size: page.searches.size() }));
}

@thread(main)
async function onMain(page: Page): i32 {
  const first = await find("plain", 2);
  const second = await find(page.searches.text(), first);
  return second;
}

async function failing(page: Page): i32 throws String {
  return try await strict(page.searches.text());
}

async function main(): i32 {
  const page = new Page({
    searches: new Searches({ last: "first" }),
    list: Array<Searches>(new Searches({ last: "fourth" }), new Searches({ last: "fifth" })),
  });
  console.log(`next ${await page.next()}`);
  console.log(`replaced ${await page.replaced()}`);
  console.log(`element ${await element(page)}`);
  console.log(`struct ${await inStruct(page)}`);
  console.log(`main ${await onMain(page)}`);
  match (attempt await failing(page)) {
    success(got) => console.log(`${got}`);
    failure(problem) => console.log(problem);
  }
  const arrow = async (page: Page): i32 => await find(page.searches.text(), 6);
  console.log(`arrow ${await arrow(page)}`);
  return 0;
}
