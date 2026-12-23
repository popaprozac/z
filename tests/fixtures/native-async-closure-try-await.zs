// A stored async closure passes on the typed error of what it awaits with
// `try await`, as a named async function does across its suspension.
@thread(main);

import console from "std/console";
import { TaskScope } from "std/async";
import { thread } from "std/thread";

struct Oops {
  reason: String;
}

async function work(fail: boolean): i32 throws Oops {
  if (fail) throw Oops({ reason: "work failed" });
  return 1;
}

async function label(in prefix: String, fail: boolean): String throws Oops {
  if (fail) throw Oops({ reason: `${prefix} refused` });
  return `${prefix} done`;
}

class Job {
  run: @thread(main) async (fail: boolean) => i32 throws Oops;
}

class Labeler {
  run: @thread(main) async (fail: boolean) => String throws Oops;
}

class Wrapped<I, O, E> {
  run: @thread(main) async (in input: I) => O throws E;
}

function wrap<I, O, E>(work: @thread(main) async (in input: I) => O throws E): Wrapped<I, O, E> {
  return new Wrapped<I, O, E>({ run: async move (in input: I): O throws E => try await work(in input) });
}

async function double(in value: i32): i32 throws Oops {
  if (value < 0) throw Oops({ reason: `negative ${value}` });
  return value * 2;
}

function main(): i32 {
  const job = new Job({ run: async move (fail: boolean): i32 throws Oops => try await work(fail) });
  const prefix = "label";
  const labeler = new Labeler({ run: async move (fail: boolean): String throws Oops => try await label(in prefix, fail) });
  const doubled = wrap<i32, i32, Oops>(double);
  const tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => {
    const run = job.run;
    const failed = attempt await run(true);
    match (failed) {
      success(value) => console.log(`ran ${value}`);
      failure(oops) => console.log(oops.reason);
    }
    const ran = attempt await run(false);
    match (ran) {
      success(value) => console.log(`ran ${value}`);
      failure(oops) => console.log(oops.reason);
    }
    const name = labeler.run;
    const refused = attempt await name(true);
    match (refused) {
      success(text) => console.log(text);
      failure(oops) => console.log(oops.reason);
    }
    const named = attempt await name(false);
    match (named) {
      success(text) => console.log(text);
      failure(oops) => console.log(oops.reason);
    }
    const twice = doubled.run;
    const negative: i32 = -3;
    const rejected = attempt await twice(in negative);
    match (rejected) {
      success(value) => console.log(`doubled ${value}`);
      failure(oops) => console.log(oops.reason);
    }
    const four: i32 = 4;
    const accepted = attempt await twice(in four);
    match (accepted) {
      success(value) => console.log(`doubled ${value}`);
      failure(oops) => console.log(oops.reason);
    }
  });
  return 0;
}
