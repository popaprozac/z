// `return await f()` in a throwing async function, where f does not throw:
// the frame returns f's value as the success of its Result.
@thread(main);

import console from "std/console";
import { TaskScope } from "std/async";
import { thread } from "std/thread";

struct Missing {
  id: i32;
}

async function lookup(id: i32): Option<String> {
  if (id < 0) return Option.none;
  return Option.some(`found ${id}`);
}

async function refuse(id: i32): Option<String> throws Missing {
  throw Missing({ id });
}

async function handler(in id: i32): Option<String> throws Missing {
  return await lookup(id);
}

// One branch passes a typed error on, the other wraps a plain value.
async function either(in id: i32): Option<String> throws Missing {
  if (id == 0) return try await refuse(id);
  return await lookup(id);
}

class Finder {
  prefix: String;

  async function find(id: i32): String throws Missing {
    return await this.label(id);
  }

  async function label(id: i32): String {
    return `${this.prefix} ${id}`;
  }
}

class Job<I, O, E> {
  run: @thread(main) async (in input: I) => O throws E;
}

function wrap<I, O, E>(work: @thread(main) async (in input: I) => O throws E): Job<I, O, E> {
  return new Job<I, O, E>({ run: work });
}

function describe(in ran: Result<Option<String>, Missing>): String {
  match (in ran) {
    success(answer) => match (in answer) {
      some(text) => return copy text;
      none => return "none";
    }
    failure(missing) => return `missing ${missing.id}`;
  }
}

function main(): i32 {
  const job = wrap<i32, Option<String>, Missing>(handler);
  const finder = new Finder({ prefix: "label" });
  const tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => {
    const run = job.run;
    const one: i32 = 1;
    const stored = attempt await run(in one);
    const storedText = describe(stored);
    console.log(storedText);
    const negative: i32 = -1;
    const direct = attempt await handler(in negative);
    const directText = describe(direct);
    console.log(directText);
    const zero: i32 = 0;
    const refused = attempt await either(in zero);
    const refusedText = describe(refused);
    console.log(refusedText);
    const two: i32 = 2;
    const wrapped = attempt await either(in two);
    const wrappedText = describe(wrapped);
    console.log(wrappedText);
    const found = attempt await finder.find(3);
    match (found) {
      success(text) => console.log(text);
      failure(missing) => console.log(`missing ${missing.id}`);
    }
  });
  return 0;
}
