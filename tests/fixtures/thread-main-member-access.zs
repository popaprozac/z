// A worker that carries a `@thread(main)` object opaquely reads its
// `@thread(any)` fields and calls its `@thread(any)` methods directly; every
// other member hops to thread.main. `await window.count` and
// `await copy window.title` read a field there and bring its value back, and
// `await app.window.measure(...)` reads `app.window` there in the same trip
// as the call. A nested await's result that owns storage lives until its
// statement is done, here and in any async function.
import console from "std/console";
import { thread } from "std/thread";

@thread(main)
class Window {
  title: String;
  count: i32;
  tags: Array<String>;

  @thread(any)
  readonly id: i32;

  @thread(any)
  readonly kind: String;

  constructor(title: String, count: i32, id: i32) {
    this.title = title;
    this.count = count;
    this.tags = Array<String>("a", "b");
    this.id = id;
    this.kind = "panel";
  }

  @thread(any)
  function doubledId(): i32 {
    return this.id * 2;
  }

  function measure(suffix: String): usize {
    return this.title.byteLength + suffix.byteLength;
  }

  function currentTitle(): String {
    return copy this.title;
  }
}

@thread(main)
class Application {
  window: Window;

  constructor(window: Window) {
    this.window = window;
  }
}

// Not main-isolated as a whole: only `status` is main's.
class Holder {
  readonly base: i32;

  @thread(main)
  status: i32;

  constructor(base: i32) {
    this.base = base;
    this.status = 4;
  }
}

@thread(main)
function show(text: String): usize {
  return text.byteLength * 10;
}

async function load(name: String): String {
  return `${name}!`;
}

// Not on thread.main: a parameter's fields hop as a capture's do.
async function report(window: Window): usize {
  return usize(await window.count) + (await copy window.title).byteLength;
}

// Not on thread.main and no hop: two nested awaits that own a String each.
async function lengths(): usize {
  return (await load("ab")).byteLength + (await load("abc")).byteLength;
}

@thread(main)
async function main(): i32 {
  const window = new Window("main", 3, 7);
  const app = new Application(new Window("inner", 5, 9));
  const holder = new Holder(1);
  const worker = thread.spawn(async move (): usize => {
    const id = window.id;
    const doubled = window.doubledId();
    const kind = copy window.kind;
    console.log(`any ${id} ${doubled} ${kind} ${window.kind.byteLength}`);
    const count = await window.count;
    const title = await copy window.title;
    const sized = (await copy window.title).byteLength;
    const current = (await window.currentTitle()).byteLength;
    const tags = (await copy window.tags).length;
    console.log(`read ${count} ${title} ${sized} ${current} ${tags}`);
    const measured = await app.window.measure("ab");
    const innerTitle = await copy app.window.title;
    const innerCount = await app.window.count;
    console.log(`path ${measured} ${innerTitle} ${innerCount}`);
    const shown = await show(await copy app.window.title);
    const both = (await copy window.title).byteLength + (await window.currentTitle()).byteLength;
    console.log(`nested ${shown} ${both}`);
    const status = await holder.status;
    console.log(`mixed ${holder.base + status}`);
    return usize(count) + sized + measured;
  });
  console.log(`worker ${await worker}`);
  console.log(`report ${await report(window)}`);
  console.log(`lengths ${await lengths()}`);
  return 0;
}
