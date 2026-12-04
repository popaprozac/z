// objc.connect(item, action, validate: ...) makes the generated target answer
// validateMenuItem:, so NSMenu's autoenabling asks the Z closure. The action
// still fires, and dropping the connection releases both closures.
import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import objc from "std/objc";
import { thread } from "std/thread";

class State on thread.main {
  enabled: boolean;
  checks: i32;
  fired: i32;
}

class Tracker on thread.main {
  deinit { console.log("released"); }
  function enabled(): boolean { return true; }
}

function exercise(): void on thread.main {
  const state = new State({ enabled: false, checks: 0, fired: 0 });
  const menu = AppKit.NSMenu.alloc().initWithTitle("Edit");
  const item = AppKit.NSMenuItem.alloc().initWithTitle("Toggle", action: objc.action("copy:"), keyEquivalent: "t");
  menu.addItem(item);
  const connection = objc.connect(item, move (): void => { state.fired = state.fired + 1; },
    validate: move (in menuItem) => {
      state.checks = state.checks + 1;
      return state.enabled;
    });
  menu.update();
  console.log(`disabled ${item.isEnabled()} checks ${state.checks}`);
  state.enabled = true;
  menu.update();
  console.log(`enabled ${item.isEnabled()} checks ${state.checks}`);
  menu.performActionForItemAtIndex(0);
  console.log(`fired ${state.fired}`);
}

function teardown(): void on thread.main {
  const tracker = new Tracker({});
  const item = AppKit.NSMenuItem.alloc().initWithTitle("Close", action: objc.action("performClose:"), keyEquivalent: "w");
  const connection = objc.connect(item, move (): void => {}, validate: move (in menuItem) => tracker.enabled());
}

function main(): i32 {
  const app = AppKit.NSApplication.sharedApplication;
  exercise();
  teardown();
  console.log("done");
  return 0;
}
