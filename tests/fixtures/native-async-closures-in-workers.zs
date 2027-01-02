import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

// A worker that gives an async closure what it captured itself: the closure
// reads its own copy, and the worker still has what it captured.

readonly class Page {
  title: String;
  size: i32;
  constructor(title: String, size: i32) { this.title = title; this.size = size; }
}

struct Missing {
  title: String;
}

async function once(work: async () => i32): i32 { return await work(); }

async function twice(work: async () => i32): i32 {
  const first = await work();
  const second = await work();
  return first + second;
}

async function checked(work: async () => i32 throws Missing): i32 throws Missing {
  return try await work();
}

async function measured(page: Page): i32 {
  await delay(1);
  return page.size;
}

async function inBlock(page: Page): i32 {
  const worker = thread.spawn(async move (): i32 => {
    const size = await once(async move (): i32 => {
      await delay(1);
      return page.size + 1;
    });
    return size + page.size;
  });
  return await worker;
}

async function inExpression(page: Page): i32 {
  const worker = thread.spawn(async move (): i32 => await once(async move (): i32 => await measured(page)));
  return await worker;
}

async function repeated(page: Page, extra: i32): i32 {
  const worker = thread.spawn(async move (): i32 => {
    return await twice(async move (): i32 => {
      await delay(1);
      return page.size + extra;
    });
  });
  return await worker;
}

async function nested(page: Page): i32 {
  const worker = thread.spawn(async move (): i32 => {
    return await once(async move (): i32 => {
      return await once(async move (): i32 => {
        await delay(1);
        return page.size * 2;
      });
    });
  });
  return await worker;
}

async function failing(page: Page): i32 throws Missing {
  const worker = thread.spawn(async move (): i32 throws Missing => {
    return try await checked(async move (): i32 throws Missing => {
      await delay(1);
      if (page.size > 10) throw Missing({ title: copy page.title });
      return page.size;
    });
  });
  return try await worker;
}

async function main(): i32 {
  const small = new Page("a title that is long enough to be owned", 4);
  const large = new Page("another title that is long enough to be owned", 40);
  const block = await inBlock(small);
  const expression = await inExpression(small);
  const both = await repeated(small, 3);
  const inner = await nested(large);
  console.log(`${block} ${expression} ${both} ${inner}`);
  match (attempt await failing(small)) {
    success(size) => console.log(`kept ${size}`);
    failure(missing) => console.log(`missing ${missing.title}`);
  }
  match (attempt await failing(large)) {
    success(size) => console.log(`kept ${size}`);
    failure(missing) => console.log(`missing ${missing.title}`);
  }
  console.log(`${small.title} ${large.size}`);
  return 0;
}
