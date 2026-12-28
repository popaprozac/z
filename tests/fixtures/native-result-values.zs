import console from "std/console";

// `Result` written by hand, with both of its types or with neither, and the
// values that a case converts to the type it holds.

trait Shown {
  function show(): String;
}

class Node implements Shown {
  name: String;

  function show(): String {
    return `node ${this.name}`;
  }

  deinit {
    console.log(`freed ${this.name}`);
  }
}

struct Job {
  run: () => i32;
}

enum Slot {
  held Shown,
  outcome Result<i32, String>,
  empty,
}

type Maybe = Option<String>;
type Done = Result<void, String>;

class Store {
  last: Result<String, String>;

  function set(inout this): void {
    this.last = Result.success("stored");
  }
}

function load(good: boolean): String throws String {
  if (!good) throw "not loaded";
  return "loaded";
}

function show(in outcome: Result<String, String>): void {
  match (in outcome) {
    success(text) => console.log(text);
    failure(error) => console.log(`failed: ${error}`);
  }
}

function keep(outcome: Result<String, String>): void {
  show(outcome);
}

// The value or the error alone doesn't say both types: the return type does.
function parse(count: i32): Result<i32, String> {
  if (count < 0) return Result.failure(`${count} is too low`);
  return Result.success(count * 2);
}

function finish(good: boolean): Done {
  if (good) return Result.success;
  return Done.failure("not finished");
}

function wrap<T>(value: T): Result<T, String> {
  return Result.success(value);
}

async function later(good: boolean): Result<String, String> {
  if (good) return Result.success("later");
  return Result<String, String>.failure("never");
}

function showCount(count: i32): void {
  match (parse(count)) {
    success(value) => console.log(`${value}`);
    failure(error) => console.log(error);
  }
}

function showDone(good: boolean): void {
  const done: Result<void, String> = finish(good);
  match (done) {
    success => console.log("finished");
    failure(error) => console.log(error);
  }
}

function skipOrLoad(ask: boolean, good: boolean): void {
  const page = ask ? (attempt load(good)) : Result<String, String>.success("skipped");
  show(page);
}

function objects(): void {
  const node = new Node({ name: "one" });
  const held = Result<Node, String>.success(node);
  match (in held) {
    success(value) => console.log(`${value.name} ${node.name}`);
    failure(error) => console.log(error);
  }
  const shown = Result<Shown, String>.success(new Node({ name: "two" }));
  match (in shown) {
    success(value) => {
      const text = value.show();
      console.log(text);
    }
    failure(error) => console.log(error);
  }
}

function slots(): void {
  const slots = Array<Slot>(Slot.held(new Node({ name: "three" })), Slot.outcome(Result.failure("no slot")), Slot.empty);
  for (const slot of slots) {
    match (in slot) {
      held(value) => {
        const text = value.show();
        console.log(text);
      }
      outcome(result) => match (in result) {
        success(count) => console.log(`${count}`);
        failure(error) => console.log(error);
      }
      empty => console.log("empty");
    }
  }
}

async function main(): i32 {
  skipOrLoad(true, true);
  skipOrLoad(true, false);
  skipOrLoad(false, false);
  showCount(4);
  showCount(-1);
  showDone(true);
  showDone(false);
  keep(Result.failure("kept"));

  let store = new Store({ last: Result.failure("nothing stored") });
  show(store.last);
  store.set();
  show(store.last);

  const wrapped = wrap("wrapped");
  show(wrapped);
  const job = Result<Job, String>.success({ run: (): i32 => 5 });
  match (job) {
    success(made) => {
      const run = made.run;
      console.log(`${run()}`);
    }
    failure(error) => console.log(error);
  }

  const depth = 3;
  const nested = Result<Option<String>, String>.success(Option.some("nested"));
  match (nested) {
    success(found) => match (found) {
      some(text) => console.log(text);
      none => console.log("none");
    }
    failure(error) => console.log(error);
  }
  const inside = Option<Option<Result<i32, String>>>.some(Option.some(Result.failure(`inside ${depth}`)));
  match (in inside) {
    some(outer) => match (in outer) {
      some(result) => match (in result) {
        success(count) => console.log(`${count}`);
        failure(error) => console.log(error);
      }
      none => console.log("none");
    }
    none => console.log("none");
  }
  const maybe = Maybe.some("named");
  const named = maybe ?? "none";
  console.log(named);
  const nothing = Maybe.none;
  const unnamed = nothing ?? "none";
  console.log(unnamed);

  objects();
  slots();
  const first = await later(true);
  show(first);
  const second = await later(false);
  show(second);
  return 0;
}
