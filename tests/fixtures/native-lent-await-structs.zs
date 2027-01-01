// What an awaited call is lent lives until the call is done, whichever form the
// waiting function takes: a struct written there, or the Slice of a list.
import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

struct Point { x: i32; y: i32; }

class Loud {
  n: i32;
  deinit { console.log(`gone ${this.n}`); }
}

struct Kept { loud: Loud; note: String = "no note"; }

async function sum(in point: Point): i32 {
  await delay(1);
  return point.x + point.y;
}

async function show(in value: Kept, ms: u64): i32 {
  await delay(ms);
  console.log(`${value.loud.n}: ${value.note}`);
  return value.loud.n;
}

async function last(in values: Slice<String>, ms: u64): String {
  await delay(ms);
  return copy values[values.length - 1];
}

class Desk {
  loud: Loud;
  async function sum(in point: Point): i32 {
    await delay(1);
    return point.x + point.y;
  }
  async function check(in value: Kept, limit: i32): i32 throws String {
    await delay(1);
    if (value.loud.n > limit) throw `${value.loud.n} is over ${limit}`;
    return value.loud.n;
  }
}

async function tail(n: i32): i32 {
  return await sum(Point({ x: n, y: 5 }));
}

async function bound(n: i32): i32 {
  const got = await show(Kept({ loud: new Loud({ n }) }), 1);
  console.log("bound");
  return got;
}

async function method(desk: Desk, n: i32): i32 {
  return await desk.sum(Point({ x: n, y: 7 }));
}

@thread(main)
async function onMain(desk: Desk, n: i32): i32 {
  const first = await desk.sum(Point({ x: n, y: 9 }));
  return first + await show(Kept({ loud: desk.loud, note: `shared ${n}` }), 1);
}

async function checked(desk: Desk, n: i32): i32 throws String {
  return try await desk.check(Kept({ loud: new Loud({ n }) }), 30);
}

async function ends(n: i32): String {
  const names = Array<String>("first", `name ${n}, too long for a short text`);
  const end = await last(in names, 1);
  return `${end}, ${await last(names, 1)}`;
}

async function end(n: i32): String {
  const names = Array<String>("first", `name ${n}, too long for a short text`);
  return await last(names, 1);
}

async function late(n: i32): i32 {
  return await show(Kept({ loud: new Loud({ n }) }), 5000);
}

async function main(): i32 {
  const desk = new Desk({ loud: new Loud({ n: 1 }) });
  console.log(`tail ${await tail(4)}`);
  console.log(`bound ${await bound(10)}`);
  console.log(`method ${await method(desk, 4)}`);
  console.log(`main ${await onMain(desk, 4)}`);
  for (const n of [20, 40]) {
    match (attempt await checked(desk, n)) {
      success(got) => console.log(`checked ${got}`);
      failure(problem) => console.log(problem);
    }
  }
  console.log(`ends ${await ends(4)}`);
  console.log(`end ${await end(5)}`);
  const arrow = async (n: i32): i32 => await sum(Point({ x: n, y: 11 }));
  console.log(`arrow ${await arrow(4)}`);
  const worker = thread.spawn(async (): i32 => { return await sum(Point({ x: 4, y: 13 })); });
  console.log(`worker ${await worker}`);
  const stopped = task late(50);
  await delay(1);
  await stopped.cancel();
  console.log("stopped");
  return 0;
}
