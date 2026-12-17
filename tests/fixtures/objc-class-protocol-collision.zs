import AppKit from "AppKit/AppKit.h";
import { thread } from "std/thread";

struct MenuDefinition {
  title: String;
}

@thread(main)
function createMenuItem(): AppKit.NSMenuItem {
  return AppKit.NSMenuItem.alloc().init();
}

@thread(main)
function main(): i32 {
  const item = createMenuItem();
  const definition = MenuDefinition({ title: "File" });
  item.title = definition.title;
  return 0;
}
