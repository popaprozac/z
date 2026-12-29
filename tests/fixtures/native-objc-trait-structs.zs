import console from "std/console";
import objc from "std/objc";
import Foundation from "Foundation/Foundation.h";

// A struct that holds an Objective-C object and leaves its trait value: the
// object is released with the struct. A map that holds its values weakly tells
// whether it is still there.

trait Job {
  function finish(move this): usize;
}

struct Print implements Job {
  text: Foundation.NSMutableString;

  function finish(move this): usize { return this.text.length; }
}

type Seen = Foundation.NSMapTable;

function print(in seen: Seen, key: String): Job {
  const text = Foundation.NSMutableString.stringWithString(`a text that is too long to be stored in a pointer, ${key}`);
  seen.setObject(text, Foundation.NSString.stringWithString(key));
  const job: Job = Print({ text });
  return job;
}

function there(in seen: Seen, key: String): boolean {
  return seen.objectForKey(Foundation.NSString.stringWithString(key)) != null;
}

function consumed(in seen: Seen): void {
  const job = print(seen, "consumed");
  const size = job.finish();
  const kept = print(seen, "kept");
  const before = there(seen, "kept");
  console.log(`finished ${size} ${before}`);
}

function narrowed(in seen: Seen): void {
  const job = print(seen, "narrowed");
  let prints = Array<Print>();
  if (job instanceof Print) { prints.push(move job); }
  console.log(`moved ${prints[0].text.length}`);
}

function left(in seen: Seen): void {
  const consumed = there(seen, "consumed");
  const kept = there(seen, "kept");
  const narrowed = there(seen, "narrowed");
  console.log(`left ${consumed} ${kept} ${narrowed}`);
}

function main(): i32 {
  const seen = Foundation.NSMapTable.strongToWeakObjectsMapTable();
  objc.pool((): void => { consumed(seen); });
  objc.pool((): void => { narrowed(seen); });
  objc.pool((): void => { left(seen); });
  return 0;
}
