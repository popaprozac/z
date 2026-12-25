// A Z class that extends an Objective-C class is an Objective-C object
// wherever an imported one is: its inherited properties can be set through any
// reference to it, and `instanceof` and closures take it.
import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { thread } from "std/thread";

@thread(main)
class Counter extends AppKit.NSTextField {
  private count: i32;
  constructor(count: i32) {
    super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 9));
    this.count = count;
  }
  function total(): i32 { return this.count; }
}

struct Holder { counter: Counter; }

@thread(main)
class Row {
  private counter: Counter;
  constructor(counter: Counter) { this.counter = counter; }
  function hide(): void { this.counter.hidden = true; }
}

@thread(main)
function rename(in counter: Counter, text: String): void { counter.stringValue = text; }

@thread(main)
function isControl(counter: Counter | null): boolean { return counter instanceof AppKit.NSControl; }

@thread(main)
function main(): i32 {
  const counter = new Counter(4);
  const row = new Row(counter);
  row.hide();
  rename(counter, "renamed");
  const holder = Holder({ counter: counter });
  holder.counter.editable = false;
  const text = counter.stringValue;
  console.log(`${counter.hidden} ${text} ${counter.editable}`);
  console.log(`${isControl(counter)} ${isControl(null)} ${counter instanceof AppKit.NSButton}`);
  const view: AppKit.NSView = counter;
  if (view instanceof Counter) {
    const read = @thread(main) (): i32 => view.total();
    const show = @thread(main) (): void => { view.hidden = false; };
    show();
    console.log(`${read()} ${counter.hidden}`);
  }
  return 0;
}
