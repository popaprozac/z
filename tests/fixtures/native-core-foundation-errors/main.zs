import shelf from "./shelf.h";
import CF from "CoreFoundation/CoreFoundation.h";
import { NSError, NSURL } from "Foundation/Foundation.h";
import console from "std/console";
import objc from "std/objc";

// C functions that end in a `CFErrorRef *`: they throw, as Cocoa's methods do.
function title(book: i32): String throws NSError {
  try shelf.shelf_open(book);
  const text = try shelf.shelf_title(book);
  return text;
}

function describe(in error: NSError): String {
  return `${error.domain} ${error.code}`;
}

function show(book: i32): void {
  match (attempt title(book)) {
    success(text) => console.log(text);
    failure(error) => console.log(`failed: ${describe(error)}`);
  }
}

function round(): void {
  show(3);
  show(-4);
  match (attempt shelf.shelf_title(0)) {
    success(_) => console.log("no title expected");
    failure(error) => console.log(`no title: ${describe(error)}`);
  }
  match (attempt shelf.shelf_close()) {
    success => console.log("closed");
    failure(error) => console.log(`${describe(error)}: ${error.localizedDescription}`);
  }
  match (attempt shelf.shelf_warn()) {
    success => console.log("warned");
    failure(error) => console.log(`${describe(error)}`);
  }

  // The two that keep their error as an output.
  let problem;
  const count = shelf.shelf_count(-2, out problem);
  if (problem != null) console.log(`count ${count}: ${describe(problem)}`);
  const checked = shelf.shelf_check(2, out problem);
  console.log(`check ${checked} ${problem == null}`);

  // Core Foundation's own.
  const missing = NSURL.fileURLWithPath("/no/such/file");
  match (attempt CF.CFURLResourceIsReachable(missing)) {
    success => console.log("reachable");
    failure(error) => console.log(`${describe(error)}`);
  }
}

function main(): i32 {
  objc.pool((): void => { round(); });
  objc.pool((): void => { round(); });
  return 0;
}
