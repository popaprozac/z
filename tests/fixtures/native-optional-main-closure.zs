// A closure literal in an optional callback field takes the field's function
// type: its `on thread.main` contract and its parameter types.
import console from "std/console";
import { thread } from "std/thread";

struct Holder {
  run?: @thread(main) () => i32;
  submit?: @thread(main) (value: i32) => i32;
  must: @thread(main) () => i32;
}

@thread(main)
function mainOnly(): i32 {
  return 7;
}

@thread(main)
function main(): i32 {
  const holder = Holder({ run: () => mainOnly(), submit: (value) => value + mainOnly(), must: () => mainOnly() });
  match (holder.run) {
    some(run) => console.log(`run ${run()}`);
    none => console.log("run none");
  }
  match (holder.submit) {
    some(submit) => console.log(`submit ${submit(35)}`);
    none => console.log("submit none");
  }
  const empty = Holder({ must: () => mainOnly() });
  match (empty.run) {
    some(run) => console.log(`run ${run()}`);
    none => console.log("run none");
  }
  console.log(`must ${holder.must()}`);
  return 0;
}
