// A native subclass overrides a selector that AppKit declares only in a
// deprecated NSObject category (validateMenuItem:). NSResponder never
// implements it, so the generated pre-Ready fallback must check the superclass
// at run time, and the build must pass -Werror.
import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { thread } from "std/thread";

class Responder extends AppKit.NSResponder on thread.main {
  private calls: i32;

  constructor() {
    super.init();
    this.calls = 0;
  }

  override function validate(inout this, in item: AppKit.NSMenuItem): boolean as "validateMenuItem:" {
    this.calls = this.calls + 1;
    return this.calls == 1;
  }

  function count(): i32 {
    return this.calls;
  }
}

async function main(): i32 {
  let responder = new Responder();
  const item = AppKit.NSMenuItem.alloc().init();
  console.log(`first ${responder.validate(item)}`);
  console.log(`second ${responder.validate(item)}`);
  console.log(`calls ${responder.count()}`);
  return 0;
}
