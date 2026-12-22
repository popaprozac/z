import console from "std/console";
import { delay } from "std/time";

// A `try await` inside a larger expression runs ahead of its statement and
// propagates its failure, in a block-bodied async closure as in a named
// async function: in a template part, a call argument, an array element, a
// struct field, an operand, and a value-producing scope's `select`. A value
// already produced is released when a later one fails.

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
  return 0;
}
