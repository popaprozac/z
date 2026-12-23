// A generic async function's last await is a stored async closure's, so the
// Result it attempts lives in a tail-await frame. Whether that Result owns
// its payload depends on the instance's T: String, a struct with a String
// field, a class, an Array, an Option, and the non-generic equivalent, on
// success, on failure, and left unconsumed; in a generic function, a generic
// method, and a generic class's method in the module that declares it, which
// is lowered before this one names its T. Inside an `if` the same Result
// lives in the general frame, which must release it too.
import console from "std/console";
import { Job, Problem } from "./job.zs";

struct Named {
  label: String;
}

class Box {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

class Runner {
  // A generic method of a plain class, lowered as its own instance.
  async function finish<T>(job: Job<T>): void {
    const work = job.work;
    const outcome = attempt await work();
    match (outcome) {
      success(value) => console.log("ran by runner");
      failure(problem) => console.log(problem.reason);
    }
  }
}

class PlainJob {
  work: async () => String throws Problem;
}

async function finish<T>(job: Job<T>): void {
  const work = job.work;
  const outcome = attempt await work();
  match (outcome) {
    success(value) => console.log("value");
    failure(problem) => console.log(problem.reason);
  }
}

async function settle<T>(job: Job<T>): void {
  const work = job.work;
  const outcome = attempt await work();
  console.log("settled");
}

async function settleIf<T>(job: Job<T>, go: boolean): void {
  if (go) {
    const work = job.work;
    const outcome = attempt await work();
    console.log("settled in if");
  }
}

async function finishPlain(job: PlainJob): void {
  const work = job.work;
  const outcome = attempt await work();
  match (outcome) {
    success(value) => console.log(value);
    failure(problem) => console.log(problem.reason);
  }
}

function text(id: i32): Job<String> {
  return new Job<String>({ work: async move (): String throws Problem => {
    return `text ${id}`;
  } });
}

function refusedText(id: i32): Job<String> {
  return new Job<String>({ work: async move (): String throws Problem => {
    throw Problem({ reason: `refused text ${id}` });
  } });
}

function named(id: i32): Job<Named> {
  return new Job<Named>({ work: async move (): Named throws Problem => {
    return Named({ label: `named ${id}` });
  } });
}

function boxed(id: i32): Job<Box> {
  return new Job<Box>({ work: async move (): Box throws Problem => {
    return new Box({ label: `box ${id}` });
  } });
}

function refusedBox(id: i32): Job<Box> {
  return new Job<Box>({ work: async move (): Box throws Problem => {
    throw Problem({ reason: `refused box ${id}` });
  } });
}

function list(id: i32): Job<Array<String>> {
  return new Job<Array<String>>({ work: async move (): Array<String> throws Problem => {
    return Array<String>(`list ${id}`, `item ${id}`);
  } });
}

function maybe(id: i32): Job<Option<String>> {
  return new Job<Option<String>>({ work: async move (): Option<String> throws Problem => {
    return Option.some(`maybe ${id}`);
  } });
}

function plain(id: i32, fail: boolean): PlainJob {
  return new PlainJob({ work: async move (): String throws Problem => {
    if (fail) throw Problem({ reason: `refused plain ${id}` });
    return `plain ${id}`;
  } });
}

async function main(): i32 {
  await finish<String>(text(1));
  await finish<String>(refusedText(2));
  await finish<Named>(named(3));
  await finish<Box>(boxed(4));
  await finish<Box>(refusedBox(5));
  await finish<Array<String>>(list(6));
  await finish<Option<String>>(maybe(7));
  await settle<String>(text(8));
  await settle<Box>(boxed(9));
  await settle<Array<String>>(list(10));
  await settleIf<Box>(boxed(11), true);
  await settleIf<String>(text(12), true);
  await finishPlain(plain(13, false));
  await finishPlain(plain(14, true));
  const textJob = text(15);
  await textJob.run();
  const boxJob = boxed(16);
  await boxJob.run();
  const refusedJob = refusedBox(17);
  await refusedJob.run();
  const runner = new Runner({});
  await runner.finish<String>(text(18));
  await runner.finish<Box>(boxed(19));
  return 0;
}
