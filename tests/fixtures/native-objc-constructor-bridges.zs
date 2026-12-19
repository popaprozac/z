// Generated helpers used only in a class constructor or deinit: a closure
// passed as a block, a String passed as an NSString, an NSString read into a
// String inside a closure, NSData.copy, objc.connect, objc.pool, and
// Mutex.withLock. The emitter chose the helpers to emit from ordinary
// functions alone, so clang found each one undeclared.
import AppKit from "AppKit/AppKit.h";
import Foundation from "Foundation/Foundation.h";
import native from "native-objc-constructor-bridges.h";
import console from "std/console";
import objc from "std/objc";
import { Mutex } from "std/sync";
import { thread } from "std/thread";

@thread(main)
class Counter {
  fired: i32;
}

@thread(main)
class Bridged {
  taker: native.ZCtorBridge;
  got: i32;
  name: String;
  length: i32;
  pooled: i32;
  locked: i32;
  menu: AppKit.NSMenu;
  connection: objc.Connection;

  constructor(taker: native.ZCtorBridge, counter: Counter) {
    const base = 10;
    const got = taker.required(move (value): void => { console.log("block", base + value); });
    taker.record("constructed");
    const read = (): String => {
      const last: String = taker.last();
      return last;
    };
    const bytes = Array<u8>(1, 2, 3);
    const length = taker.measure(Foundation.NSData.copy(bytes.slice(0, 3)));
    // A closure's own `return` leaves the closure.
    const pooled = objc.pool((): i32 => {
      if (length > 100) return 0;
      return length + 1;
    });
    const lock = Mutex<i32>(5);
    const locked = lock.withLock((inout value: i32): i32 => {
      value = value + length;
      return value;
    });
    const menu = AppKit.NSMenu.alloc().initWithTitle("Edit");
    const item = AppKit.NSMenuItem.alloc().initWithTitle("Toggle", action: objc.action("copy:"), keyEquivalent: "t");
    menu.addItem(item);
    const connection = objc.connect(item, move (): void => { counter.fired = counter.fired + 1; });
    this.taker = taker;
    this.got = got;
    this.name = read();
    this.length = length;
    this.pooled = pooled;
    this.locked = locked;
    this.menu = menu;
    this.connection = connection;
  }

  deinit {
    const answered = this.taker.required((value): void => { console.log("deinit block", value); });
    console.log("deinit", answered);
  }

  function fire(): void {
    this.menu.performActionForItemAtIndex(0);
  }
}

@thread(main)
function main(): i32 {
  const app = AppKit.NSApplication.sharedApplication;
  const counter = new Counter({ fired: 0 });
  {
    const bridged = new Bridged(native.ZCtorBridge.alloc().init(), counter);
    bridged.fire();
    console.log("constructed", bridged.got, bridged.name, bridged.length, bridged.pooled, bridged.locked, counter.fired);
  }
  console.log("released", counter.fired);
  return 0;
}
