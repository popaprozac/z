// A closure that runs twice reads, matches, copies, and changes what it
// captured, and still owns it afterwards.
import console from "std/console";
import { delay } from "std/time";

function keep(text: String): void {
  console.log(`kept ${text}`);
}

function later(run: () => void): void {
  run();
}

function report(name: Option<String>, done: Option<() => void>): () => void {
  return move (): void => {
    match (name) {
      some(text) => console.log(`match ${text}`);
      none => console.log("no name");
    }
    match (done) {
      some(run) => run();
      none => {}
    }
  };
}

function nest(name: String): () => void {
  return move (): void => {
    const inner = copy name;
    later(move (): void => { console.log(`inner ${inner}`); });
    keep(copy name);
  };
}

async function twice(run: async () => void): void {
  await run();
  await run();
}

async function main(): i32 {
  const reported = report(Option.some(`Ada ${1}`), Option.some((): void => console.log("done")));
  reported();
  reported();
  const nested = nest(`Bob ${2}`);
  nested();
  nested();
  const name = `Cleo ${3}`;
  await twice(async move (): void => {
    await delay(1);
    console.log(`waited ${name}`);
    keep(copy name);
  });
  return 0;
}
