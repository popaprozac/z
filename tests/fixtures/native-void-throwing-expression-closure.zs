import console from "std/console";

struct NotReady {
  code: i32;
}

function read(ok: boolean): i32 throws NotReady {
  if (!ok) throw NotReady({ code: 7 });
  return 1;
}

function sink(value: i32): void {
  console.log(`sink ${value}`);
}

function report(in outcome: Result<void, NotReady>): void {
  match (in outcome) {
    success => console.log("done");
    failure(error) => console.log(`not ready ${error.code}`);
  }
}

function runs(body: () => void throws NotReady): void {
  const outcome = attempt body();
  report(outcome);
}

// An expression-bodied void closure that propagates with `try`, or that a
// throwing closure type takes without one: the body is the whole statement,
// and the closure succeeds with no value.
function main(): i32 {
  const add: (ok: boolean) => void throws NotReady = move (ok: boolean): void => sink(try read(ok));
  const first = attempt add(true);
  report(first);
  const second = attempt add(false);
  report(second);
  runs(() => sink(3));
  const plain: () => void throws NotReady = () => sink(4);
  const third = attempt plain();
  report(third);
  return 0;
}
