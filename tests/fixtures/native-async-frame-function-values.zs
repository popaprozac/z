import { scheduler } from "std/async";
import console from "std/console";
import { thread } from "std/thread";

// An async frame awaits a function value held in a parameter or a local,
// as it awaits a named function; the frame keeps the value alive meanwhile.
class Failure { message: String; }
struct Wire<I> { value: I; }

@thread(main)
async function last(run: @thread(main) async (in x: i32) => i32, value: i32): void {
  const got = await run(in value);
  console.log(`last ${got}`);
}

@thread(main)
async function twice<T>(run: @thread(main) async (in x: T) => T, value: T): T {
  await scheduler.yield();
  const once = await run(in value);
  return await run(in once);
}

@thread(main)
class Job<I, O, E> {
  run: @thread(main) async (in input: I) => O throws E;
  body: Option<Wire<I>>;
}

// A local copy of a field's function value, awaited with attempt inside a
// match arm while borrowing a field of the arm's binding.
@thread(main)
async function answer<I, O, E>(job: Job<I, O, E>): String {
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

@thread(main)
async function double(in x: i32): i32 { await scheduler.yield(); return x * 2; }
@thread(main)
async function echo(in text: String): String { await scheduler.yield(); return `${text}!`; }
@thread(main)
async function check(in x: i32): i32 throws Failure {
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
  const add: @thread(main) async (in x: i32) => i32 = async move (in x: i32): i32 => x + offset;
  const shifted = await twice<i32>(add, 1);
  console.log(`${shifted}`);
  const first = await answer<i32, i32, Failure>(new Job<i32, i32, Failure>({ run: check, body: Option.some(Wire<i32>({ value: 1 })) }));
  const second = await answer<i32, i32, Failure>(new Job<i32, i32, Failure>({ run: check, body: Option.some(Wire<i32>({ value: -1 })) }));
  const third = await answer<i32, i32, Failure>(new Job<i32, i32, Failure>({ run: check, body: Option<Wire<i32>>.none }));
  console.log(`${first} ${second} ${third}`);
  return 0;
}
