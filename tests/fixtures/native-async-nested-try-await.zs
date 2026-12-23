import console from "std/console";
import { delay } from "std/time";

// A `try await` inside a larger expression runs ahead of its statement and
// propagates its failure, in an async closure as in a named async function:
// in a template part, a call argument, an array element, a struct field, an
// operand, and a value-producing scope's `select`. A value already produced
// is released when a later one fails. A synchronous `try` may sit anywhere in
// the statement too. The statement's awaits run first, in source order, then
// the rest of it left to right. An async closure whose body runs at once
// destroys the owned parameter it does not move on, as a synchronous one does.

enum Problem { bad }

struct Note {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

struct Pair {
  left: i32;
  right: String;
}

async function name(id: i32): String throws Problem {
  await delay(1);
  if (id < 0) throw Problem.bad;
  return `name${id}`;
}

async function number(id: i32): i32 throws Problem {
  await delay(1);
  if (id < 0) throw Problem.bad;
  return id;
}

async function note(id: i32): Note throws Problem {
  await delay(1);
  if (id < 0) throw Problem.bad;
  return Note({ label: `note${id}` });
}

async function plain(id: i32): i32 {
  await delay(1);
  return id;
}

function measure(in text: String, count: i32): String {
  return `${text}:${count}`;
}

function described(in held: Note, count: i32): String {
  return `${held.label}/${count}`;
}

function logged(id: i32): i32 {
  console.log(`logged ${id}`);
  return id;
}

function risky(id: i32): i32 throws Problem {
  console.log(`risky ${id}`);
  if (id < 0) throw Problem.bad;
  return id;
}

function check(ok: boolean): i32 throws Problem {
  console.log(`check ${ok}`);
  if (!ok) throw Problem.bad;
  return 7;
}

async function traced(id: i32): i32 {
  await delay(1);
  console.log(`traced ${id}`);
  return id;
}

async function tracedNumber(id: i32): i32 throws Problem {
  await delay(1);
  console.log(`number ${id}`);
  if (id < 0) throw Problem.bad;
  return id;
}

function shown(outcome: Result<i32, Problem>): i32 {
  return match (outcome) {
    success(value) => value;
    failure(_) => -1;
  };
}

async function run(work: async () => String throws Problem): void {
  const outcome = attempt await work();
  match (outcome) {
    success(value) => console.log(value);
    failure(_) => console.log("failed");
  }
}

async function runNumber(work: async () => i32 throws Problem): void {
  const outcome = attempt await work();
  match (outcome) {
    success(value) => console.log(`value ${value}`);
    failure(_) => console.log("failed");
  }
}

function inOrder(id: i32): String throws Problem {
  return `${logged(1)} ${try risky(id)} ${logged(3)}`;
}

function syncOrder(id: i32): String {
  return match (attempt inOrder(id)) {
    success(text) => text;
    failure(_) => "failed";
  };
}

async function mixed(id: i32): String throws Problem {
  return `${logged(1)} ${await traced(2)} ${try await tracedNumber(3)} ${logged(4)} ${try risky(id)} ${await traced(6)}`;
}

async function fetched(ok: boolean): i32 throws Problem {
  return await traced(try check(ok));
}

async function call(work: async (who: String) => String, who: String): String {
  return await work(who);
}

async function callThrowing(work: async (who: String) => String throws Problem, who: String): String {
  const outcome = attempt await work(who);
  return match (outcome) {
    success(value) => value;
    failure(_) => "failed";
  };
}

async function greet(id: i32): String throws Problem {
  return `${try await name(id)}!`;
}

async function positions(id: i32): String throws Problem {
  const argument = measure(try await name(id), try await number(id));
  const values = [try await number(id), 10];
  const pair = Pair({ left: try await number(id), right: try await name(id) });
  const operand = (try await number(id)) * 2 + 1;
  const attempted = shown(attempt await number(id - 10));
  const after = `${try await number(id)} ${await plain(id + 1)}`;
  return `${argument} ${values[0] + values[1]} ${pair.left} ${pair.right} ${operand} ${attempted} ${after}`;
}

async function partial(id: i32): String throws Problem {
  return described(try await note(id), try await number(id - 10));
}

async function selected(id: i32): String {
  const outcome = attempt async scope {
    select `${try await name(id)}?`;
  };
  return match (outcome) {
    success(value) => value;
    failure(_) => "scope failed";
  };
}

async function main(): i32 {
  await run(async move (): String throws Problem => {
    return `${try await name(1)}!`;
  });
  await run(async move (): String throws Problem => {
    return `${try await name(-1)}!`;
  });
  const suffix = "?";
  await run(async move (): String throws Problem => {
    return `${try await name(2)}${suffix}`;
  });
  await run(async move (): String throws Problem => try await greet(3));
  await run(async move (): String throws Problem => try await greet(-3));
  await run(async move (): String throws Problem => try await positions(4));
  await run(async move (): String throws Problem => try await positions(-4));
  await run(async move (): String throws Problem => try await partial(15));
  await run(async move (): String throws Problem => try await partial(5));
  const chosen = await selected(6);
  console.log(chosen);
  const refused = await selected(-6);
  console.log(refused);
  const ordered = syncOrder(2);
  console.log(ordered);
  const unordered = syncOrder(-2);
  console.log(unordered);
  await run(async move (): String throws Problem => try await mixed(5));
  await run(async move (): String throws Problem => try await mixed(-5));
  await run(async move (): String throws Problem => {
    return `${logged(1)} ${await traced(2)} ${try await tracedNumber(3)} ${logged(4)} ${try risky(5)} ${await traced(6)}`;
  });
  await runNumber(async move (): i32 throws Problem => try await fetched(true));
  await runNumber(async move (): i32 throws Problem => try await fetched(false));
  await runNumber(async move () => await traced(try check(true)));
  await runNumber(async move () => await traced(try check(false)));
  await run(async move () => `${await traced(8)}!`);
  await runNumber(async move (): i32 throws Problem => (await traced(9)) + (try await tracedNumber(10)));
  const greeted = await call(async (who: String): String => `${who}!`, `person ${11}, long enough to be on the heap`);
  console.log(greeted);
  const asked = await callThrowing(async (who: String): String => `${who}?`, `person ${12}, long enough to be on the heap`);
  console.log(asked);
  return 0;
}
