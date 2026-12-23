// A `@thread(main)` function value runs on thread.main from another thread
// with `await`, as a named `@thread(main)` function does. A worker carries
// one opaquely: it only calls it there, and its reference goes back to
// thread.main, so a main-isolated value a closure holds is released there
// exactly once.
import console from "std/console";
import { thread } from "std/thread";

struct Failure {
  code: i32;
}

@thread(main)
class Label {
  text: String;

  constructor(text: String) {
    this.text = text;
  }

  deinit {
    console.log(`released ${this.text}`);
  }
}

type Publish = @thread(main) (value: i32) => i32;

@thread(main)
function publish(value: i32): i32 {
  return value + 1;
}

@thread(main)
async function settle(value: i32): i32 {
  return value * 2;
}

@thread(main)
function check(value: i32): i32 throws Failure {
  if (value > 100) throw Failure({ code: value });
  return value;
}

// Not on thread.main, so each call through a function value hops there.
async function run(
  operation: Publish,
  later: @thread(main) async (value: i32) => i32,
  verify: @thread(main) (value: i32) => i32 throws Failure
): i32 throws Failure {
  const now = await operation(40);
  const settled = await later(now);
  return try await verify(settled);
}

// Once this returns, the worker holds the closure's last reference.
@thread(main)
function launch(title: String): Task<usize> {
  const operation: Publish = publish;
  const label = new Label(title);
  const measure = @thread(main) move (extra: usize): usize => label.text.byteLength + extra;
  return thread.spawn(async move (): usize => {
    const named = await operation(1);
    const measured = await measure(2);
    return measured + usize(named);
  });
}

@thread(main)
async function main(): i32 {
  const verified = attempt await run(publish, settle, check);
  const parameter = match (verified) {
    success(value) => value;
    failure(error) => error.code;
  };
  console.log(`parameter ${parameter}`);
  const worker = launch("worker");
  const total = await worker;
  console.log(`worker ${total}`);
  return parameter == 82 && total == 10 ? 0 : 1;
}
