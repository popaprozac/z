// A match consumes an awaited value that owns cleanup (`match (attempt await
// t)`, `match (await f())`): the arm that binds a payload owns it, and the
// match releases what an arm leaves. In main, in another async function, in
// a loop, and with an arm that suspends.
import console from "std/console";
import { delay } from "std/time";

struct Failure {
  code: i32;
  note: String;
}

async function produce(fail: boolean, count: i32): String throws Failure {
  await delay(1);
  if (fail) throw Failure({ code: count, note: `bad${count}` });
  return `made${count}`;
}

async function find(hit: i32): Option<String> {
  await delay(1);
  if (hit % 2 == 0) return Option.some(`found${hit}`);
  return Option<String>.none;
}

async function scan(): i32 {
  let count = 0;
  let index = 0;
  while (index < 4) {
    match (await find(index)) {
      some(text) => {
        await delay(1);
        console.log(text);
        count = count + 1;
      }
      none => {}
    }
    index = index + 1;
  }
  return count;
}

async function main(): i32 {
  const good = task produce(false, 1);
  const bad = task produce(true, 2);
  const ignored = task produce(false, 3);
  match (attempt await good) {
    success(text) => console.log(text);
    failure(error) => console.log(`failed ${error.code}`);
  }
  match (attempt await bad) {
    success(text) => console.log(text);
    failure(error) => console.log(`failed ${error.code} ${error.note}`);
  }
  match (attempt await ignored) {
    success(_) => console.log("ignored");
    failure(_) => console.log("ignored failure");
  }
  match (attempt await produce(false, 4)) {
    success(text) => {
      await delay(1);
      console.log(`later ${text}`);
    }
    failure(error) => console.log(`failed ${error.code}`);
  }
  const found = await scan();
  console.log(`found ${found}`);
  return 0;
}
