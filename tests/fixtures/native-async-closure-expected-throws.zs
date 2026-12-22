import console from "std/console";
import { scheduler } from "std/async";

// An async closure given where `async () => T throws E` is expected takes
// that error type, as a synchronous closure does: a body that cannot fail
// returns its value as success, and `try` propagates inside the body, a
// block or an expression. Stored, in a field, or as an element, and beside
// named async functions that throw.
enum Problem { bad }

struct Job {
  work: async () => i32 throws Problem;
}

function check(ok: boolean): i32 throws Problem {
  if (!ok) throw Problem.bad;
  return 4;
}

async function fetch(id: i32): i32 {
  return id * 2;
}

async function greet(in name: String): String {
  return `hi ${name}`;
}

async function settle(): void {}

async function seven(): i32 throws Problem {
  return 7;
}

async function refuse(): i32 throws Problem {
  throw Problem.bad;
}

async function run(name: String, work: async () => i32 throws Problem): void {
  const outcome = attempt await work();
  match (outcome) {
    success(value) => console.log(`${name} ${value}`);
    failure(_) => console.log(`${name} failed`);
  }
}

async function runText(work: async () => String throws Problem): void {
  const outcome = attempt await work();
  match (outcome) {
    success(text) => console.log(text);
    failure(_) => console.log("text failed");
  }
}

async function runVoid(work: async () => void throws Problem): void {
  const outcome = attempt await work();
  match (outcome) {
    success => console.log("void done");
    failure(_) => console.log("void failed");
  }
}

async function main(): i32 {
  await run("awaited", async move () => await fetch(3));
  await run("unmoved", async () => await fetch(4));
  await run("typed", async move (): i32 throws Problem => await fetch(5));
  await run("immediate", async () => 9);
  const name = "zapp";
  await runText(async move () => await greet(in name));
  await runVoid(async () => await settle());
  await runVoid(async () => console.log("void now"));
  await runVoid(async () => await scheduler.yield());
  await run("block", async move (): i32 => {
    const id = try check(true);
    return await fetch(id);
  });
  await run("block-thrown", async move (): i32 => {
    const id = try check(false);
    return await fetch(id);
  });
  await run("tried", async move () => try check(true));
  await run("tried-thrown", async move () => try check(false));
  await run("named", seven);
  await run("named-thrown", refuse);
  await run("relayed-thrown", async () => try await refuse());
  const stored: async () => i32 throws Problem = async move () => await fetch(6);
  await run("stored", stored);
  const direct = attempt await stored();
  match (direct) {
    success(value) => console.log(`direct ${value}`);
    failure(_) => console.log("direct failed");
  }
  const job = Job({ work: async () => await fetch(7) });
  await run("field", job.work);
  const works = Array<async () => i32 throws Problem>(async () => await fetch(8), async move (): i32 => {
    const id = try check(false);
    return id;
  });
  await run("element", works[0]);
  await run("element-thrown", works[1]);
  return 0;
}
