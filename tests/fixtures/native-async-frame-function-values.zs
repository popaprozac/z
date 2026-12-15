import { scheduler } from "std/async";
import console from "std/console";
import { thread } from "std/thread";

// An async frame awaits a function value held in a parameter or a local,
// as it awaits a named function; the frame keeps the value alive meanwhile.
class Failure { message: String; }
struct Wire<I> { value: I; }

async function last(run: async (in x: i32) => i32 on thread.main, value: i32): void on thread.main {
  const got = await run(in value);
  console.log(`last ${got}`);
}

async function twice<T>(run: async (in x: T) => T on thread.main, value: T): T on thread.main {
  await scheduler.yield();
  const once = await run(in value);
  return await run(in once);
}

class Job<I, O, E> on thread.main {
  run: async (in input: I) => O throws E on thread.main;
  body: Option<Wire<I>>;
}

// A local copy of a field's function value, awaited with attempt inside a
// match arm while borrowing a field of the arm's binding.
async function answer<I, O, E>(job: Job<I, O, E>): String on thread.main {
  match (job.body) {
    some(input) => {
      const run = job.run;
      const ran = attempt await run(in input.value);
      return match (ran) {
        success(_) => "ok";
        failure(_) => "failed";
      };
    }
    none => return "no input";
  }
}

async function double(in x: i32): i32 on thread.main { await scheduler.yield(); return x * 2; }
async function echo(in text: String): String on thread.main { await scheduler.yield(); return `${text}!`; }
async function check(in x: i32): i32 throws Failure on thread.main {
  await scheduler.yield();
  if (x < 0) throw new Failure({ message: "negative" });
  return x + 1;
}

async function main(): i32 {
  await last(double, 2);
  const number = await twice<i32>(double, 3);
  console.log(`${number}`);
  const text = await twice<String>(echo, "hi");
  console.log(text);
  const offset: i32 = 5;
  const add: async (in x: i32) => i32 on thread.main = async move (in x: i32): i32 => x + offset;
  const shifted = await twice<i32>(add, 1);
  console.log(`${shifted}`);
  const first = await answer<i32, i32, Failure>(new Job<i32, i32, Failure>({ run: check, body: Option.some(Wire<i32>({ value: 1 })) }));
  const second = await answer<i32, i32, Failure>(new Job<i32, i32, Failure>({ run: check, body: Option.some(Wire<i32>({ value: -1 })) }));
  const third = await answer<i32, i32, Failure>(new Job<i32, i32, Failure>({ run: check, body: Option<Wire<i32>>.none }));
  console.log(`${first} ${second} ${third}`);
  return 0;
}
