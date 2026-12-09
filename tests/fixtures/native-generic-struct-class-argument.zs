import console from "std/console";
import { thread } from "std/thread";

enum Status { loading, failed, }
struct Async<T> { status: Status; value: Option<T>; }

class Cell<T> on thread.main {
  value: T;

  // Calling a function value whose result is a generic struct instance.
  function latest(change: (in current: T) => T on thread.main): T {
    return change(this.value);
  }
}

function describe(in state: Async<String>): String {
  const status = match (state.status) {
    loading => "loading";
    failed => "failed";
  };
  return match (in state.value) {
    some(text) => `${status} ${text}`;
    none => `${status} empty`;
  };
}

function run(): i32 on thread.main {
  const cell = new Cell<Async<String>>({ value: Async<String>({ status: Status.loading, value: Option.some("first") }) });
  const next = cell.latest((in current: Async<String>): Async<String> => Async<String>({
    status: Status.failed,
    value: Option.some(`after ${describe(current)}`),
  }));
  const before = describe(cell.value);
  const after = describe(next);
  console.log(before);
  console.log(after);
  return 0;
}

async function main(): i32 {
  return await on thread.main run();
}
