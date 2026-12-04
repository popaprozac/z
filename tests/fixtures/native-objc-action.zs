// objc.action("name:") names a responder-chain action for a nil target: one
// declared by an imported class (copy:, performClose:), a documented standard
// action no header declares (undo:), or a native subclass method. It lowers to
// @selector(name:) and works as an argument and as a property value.
import AppKit from "AppKit/AppKit.h";
import native from "native-objc-action.h";
import console from "std/console";
import objc from "std/objc";
import { thread } from "std/thread";

class Editor extends AppKit.NSResponder on thread.main {
  constructor() {
    super.init();
  }

  function format(in sender: AppKit.NSMenuItem): void as "formatDocument:" {}
}

async function main(): i32 {
  const copy = AppKit.NSMenuItem.alloc().initWithTitle("Copy", action: objc.action("copy:"), keyEquivalent: "c");
  const undo = AppKit.NSMenuItem.alloc().initWithTitle("Undo", action: objc.action("undo:"), keyEquivalent: "z");
  const close = AppKit.NSMenuItem.alloc().initWithTitle("Close", action: objc.action("performClose:"), keyEquivalent: "w");
  console.log(`${native.ZActionProbe.item(copy, sends: "copy:")} ${native.ZActionProbe.item(undo, sends: "undo:")} ${native.ZActionProbe.item(close, sends: "performClose:")}`);
  let format = AppKit.NSMenuItem.alloc().initWithTitle("Format", action: objc.action("formatDocument:"), keyEquivalent: "f");
  const before = native.ZActionProbe.item(format, sends: "formatDocument:");
  format.action = objc.action("paste:");
  console.log(`${before} ${native.ZActionProbe.item(format, sends: "paste:")}`);
  return 0;
}
