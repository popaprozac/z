import { scheduler } from "std/async";
import console from "std/console";
import { AsyncGenerator } from "std/iteration";
import { delay } from "std/time";

// What a `for await` gets, and what its body declares, go when the pass ends,
// however it ends.
struct Ticket {
  name: String;

  deinit {
    console.log(`released ${this.name}`);
  }
}

function ticket(name: String, n: i32): Ticket {
  return Ticket({ name: `${name} ${n}` });
}

async function tickets(name: String, count: i32): AsyncGenerator<Ticket> {
  let n = 1;
  while (n <= count) {
    await delay(1);
    yield ticket(copy name, n);
    n = n + 1;
  }
}

async function failing(): AsyncGenerator<Ticket, void, String> throws String {
  yield ticket("failing", 1);
  throw "no more tickets";
}

function keep(entry: Ticket): void {
  console.log(`kept ${entry.name}`);
}

async function each(): void {
  for await (const entry of tickets("each", 2)) {
    const stub = ticket("stub", 1);
    await delay(1);
    console.log(`${entry.name}, ${stub.name}`);
  }
}

async function skipThenStop(): void {
  let passes = 0;
  for await (const entry of tickets("skipped", 5)) {
    const stub = ticket("half", passes);
    passes = passes + 1;
    if (passes == 1) continue;
    if (passes == 3) break;
    console.log(entry.name);
  }
  console.log(`${passes} passes`);
}

async function keepFirst(): void {
  let first = true;
  for await (const entry of tickets("given", 2)) {
    if (first) keep(move entry);
    first = false;
  }
}

async function find(): usize {
  for await (const entry of tickets("found", 3)) {
    return entry.name.byteLength;
  }
  return 0;
}

async function fail(): void throws String {
  try for await (const entry of failing()) {
    console.log(entry.name);
  }
}

async function cancelled(): void {
  for await (const entry of tickets("cancelled", 3)) {
    for await (const inner of tickets("inner", 3)) {
      await delay(10000);
      console.log(`${entry.name} ${inner.name}`);
    }
  }
}

async function ready(): AsyncGenerator<Ticket> {
  yield ticket("ready", 1);
  await scheduler.yield();
  yield ticket("ready", 2);
}

async function read(): void {
  for await (const entry of ready()) {
    console.log(entry.name);
  }
}

// At some turns a ticket is ready that the loop hasn't taken yet.
async function cancelAt(turns: i32): void {
  const reading = task read();
  let turn = 0;
  while (turn < turns) {
    await scheduler.yield();
    turn = turn + 1;
  }
  await reading.cancel();
  console.log(`cancelled at turn ${turns}`);
}

async function names(): AsyncGenerator<String> {
  for await (const entry of tickets("named", 2)) {
    yield copy entry.name;
  }
}

async function main(): i32 {
  await each();
  await skipThenStop();
  await keepFirst();
  console.log(`${await find()}`);
  match (attempt await fail()) {
    success => console.log("no failure");
    failure(reason) => console.log(reason);
  }
  const waiting = task cancelled();
  await delay(50);
  await waiting.cancel();
  let turns = 1;
  while (turns <= 5) {
    await cancelAt(turns);
    turns = turns + 1;
  }
  for await (const name of names()) {
    console.log(name);
  }
  return 0;
}
