import { thread } from "std/thread";

type MainOperation = @thread(main) () => i32;

@thread(main)
class WindowController {
  revision: i32;

  function currentRevision(): i32 {
    return this.revision;
  }
}

struct OperationEntry {
  run: MainOperation;
}

@thread(any)
function readBaseline(): i32 {
  return 40;
}

@thread(main)
function main(): i32 {
  const controller = new WindowController({ revision: 2 });

  const readWindow: MainOperation = move () => controller.currentRevision();
  const entry = OperationEntry({ run: readWindow });
  const revision = entry.run();

  // An arbitrary-thread callable is safe to use through a main-only contract.
  const baseline: MainOperation = readBaseline;
  return baseline() + revision - 42;
}
