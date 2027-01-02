// Methods that take an array of protocol objects, or an untyped pointer that the
// header marks `nullable`. Neither kind was there for a program to call.
import native from "./native-objc-context-pointers.h";
import console from "std/console";
import objc from "std/objc";
import { thread } from "std/thread";

@thread(main)
function main(): i32 {
  const shelf = native.ZShelf.alloc().init();
  const tags = native.NSMutableArray.array();
  tags.addObject(native.ZTag.tagWithNumber(1));
  tags.addObject(native.ZTag.tagWithNumber(2));
  console.log(`wrote ${shelf.write(tags)}`);
  shelf.tags = tags;
  console.log(`keeps ${shelf.tags.count}`);
  console.log(`${shelf.runWithDelegate(null, didRun: null, contextInfo: null)}`);
  console.log(`${shelf.runWithDelegate(shelf, didRun: objc.action("undo:"), contextInfo: null)}`);
  return 0;
}
