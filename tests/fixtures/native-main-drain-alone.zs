import console from "std/console";
import { thread } from "std/thread";

// One of three programs that each use a single part of the async runtime, so
// nothing else brings in the types and system headers that part needs.
// A program may connect main to a host loop before it has any main-thread
// work: nothing here is async.

function drain(): boolean {
  return match (thread.drainMain()) {
    some(_) => true;
    none => false;
  };
}

function main(): i32 {
  const watched = match (thread.mainWakeDescriptor()) {
    some(descriptor) => descriptor >= 0;
    none => true;
  };
  const drainLater = (): boolean => drain();
  console.log(`descriptor ${watched}`);
  console.log(`timer ${drain()} ${drainLater()}`);
  return 0;
}
