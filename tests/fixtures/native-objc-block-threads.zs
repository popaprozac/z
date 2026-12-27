import console from "std/console";
import objc from "std/objc";
import { Mutex } from "std/sync";
import Foundation from "Foundation/Foundation.h";
import native from "./native-objc-block-threads.h";

// Not safe to share: a block that holds one belongs to the thread that made it.
class Total {
  value: i32;

  deinit {
    console.log(`released ${this.value}`);
  }
}

readonly class Label {
  text: String;

  function show(): void {
    native.ZBT.onceElsewhere(move (value: i32): void => { console.log(`${this.text} ${value}`); });
  }
}

function keep(): void {
  const total = new Total({ value: 0 });
  native.ZBT.keep(move (value: i32): void => {
    total.value = total.value + value;
  });
}

function main(): i32 {
  // Any thread: a Mutex, text, a class the header marks and one the contract does.
  const count = Mutex<i32>(0);
  const safe = native.ZBTSafe.alloc().init();
  const promised = native.ZBTPromised.alloc().init();
  const link = Foundation.NSURL.URLWithString("https://example.com");
  const text = "held";
  native.ZBT.everywhere(1000, move (value: i32): void => {
    const known = link != null && text.byteLength == 4;
    const added = known ? safe.value + promised.value : 0;
    count.withLock((inout total: i32): void => { total = total + added; });
  });
  count.withLock((inout total: i32): void => { console.log(`${total}`); });

  // A method's own object, when nothing can change it.
  const label = new Label({ text: "label" });
  label.show();

  // One call from another thread may change what the block holds.
  let calls: i32 = 0;
  native.ZBT.onceElsewhere(move (value: i32): void => {
    calls = calls + value;
    console.log(`once ${calls}`);
  });

  // This thread: anything.
  const here = new Total({ value: 0 });
  native.ZBT.callerHere(move (value: i32): void => { here.value = here.value + value; });
  console.log(`caller ${here.value}`);
  const total = new Total({ value: 0 });
  native.ZBT.here(move (value: i32): void => {
    total.value = total.value + value + native.ZBTMainOnly.value();
  });
  console.log(`here ${total.value}`);

  // No contract, and nothing that belongs to a thread.
  const name = "free";
  native.ZBT.elsewhere(move (value: i32): void => { console.log(`${name} ${value}`); });

  // Another thread lets go of a block made on main: main drops what it held.
  objc.pool((): void => { keep(); });
  native.ZBT.dropElsewhere();
  console.log("sent back");
  native.ZBT.settle();
  return 0;
}
