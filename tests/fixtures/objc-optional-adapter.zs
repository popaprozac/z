import native from "AppKit/AppKit.h";
import objc from "std/objc";
import console from "std/console";
import { thread } from "std/thread";

@thread(main)
class Observer implements native.NSWindowDelegate {
  deinit { console.log("released optional adapter"); }
}

@thread(main)
class Owner {
  readonly adapter: Option<objc.Adapter<native.NSWindowDelegate>>;
}

@thread(main)
function inspect(in owner: Owner): i32 {
  return match (in owner.adapter) {
    some(adapter) => {
      const values = native.NSArray.arrayWithObject(adapter);
      select i32(values.count);
    }
    none => 0;
  };
}

@thread(main)
function main(): i32 {
  const empty = new Owner({ adapter: Option.none });
  if (inspect(in empty) != 0) return 1;
  const observer = new Observer({});
  const adapter = objc.adapt<native.NSWindowDelegate>(observer);
  const present = new Owner({ adapter: Option.some(adapter) });
  return inspect(in present) == 1 ? 0 : 2;
}
