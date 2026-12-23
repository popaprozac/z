// A selector comparison is a boolean expression, so it can be an expect()
// operand directly.
import AppKit from "AppKit/AppKit.h";
import objc from "std/objc";
import { expect } from "std/test";
import { thread } from "std/thread";

@thread(main)
test "compare a menu item's action inline" {
  const item = AppKit.NSMenuItem.alloc().init();
  item.action = objc.action("copy:");
  expect(item.action == objc.action("copy:")).toEqual(true);
  expect(item.action != objc.action("paste:")).toEqual(true);
}
