// A class that extends plain NSObject, whose header doesn't say which thread it
// belongs to. The class's own `@thread(main)` does.
import native from "./native-nsobject-subclass.h";
import console from "std/console";
import objc from "std/objc";
import { thread } from "std/thread";

@thread(main)
class Ended extends native.NSObject {
  private name: String;
  private count: i32;

  constructor(first: i32) {
    super.init();
    this.name = "sheet";
    this.count = first;
  }

  deinit { console.log(`released ${this.name}`); }

  override function matches(in other: objc.Object): boolean as "isEqual:" { return this.count > 1; }

  function ended(inout this, in post: native.ZPost): void as "ended:" { this.count = this.count + 1; }

  function told(): String { return `${this.name} ended ${this.count}`; }
}

@thread(main)
function use(): void {
  const ended = new Ended(1);
  const post = native.ZPost.alloc().init();
  const before = native.ZPost.is(ended, equalTo: post);
  native.ZPost.end(ended, with: post);
  native.ZPost.end(ended, with: post);
  const told = ended.told();
  console.log(told);
  console.log(`${before} ${native.ZPost.is(ended, equalTo: post)}`);
}

@thread(main)
function main(): i32 {
  objc.pool(@thread(main) (): void => { use(); });
  console.log("done");
  return 0;
}
