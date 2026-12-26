import console from "std/console";
import AppKit from "AppKit/AppKit.h";

@thread(main)
class Panel extends AppKit.NSView {
  constructor() { super.initWithFrame(AppKit.NSMakeRect(0, 0, 10, 10)); }
}

function letterAllowed(set: AppKit.NSCharacterSet): boolean { return set.characterIsMember(65); }

// A class property read through its own class, a class that inherits it, and a
// class written in Z.
@thread(main)
function main(): i32 {
  const inherited = AppKit.NSMutableCharacterSet.URLUserAllowedCharacterSet;
  console.log(`${letterAllowed(AppKit.NSCharacterSet.URLUserAllowedCharacterSet)} ${letterAllowed(inherited)}`);
  const layout = Panel.requiresConstraintBasedLayout;
  console.log(`${AppKit.NSView.requiresConstraintBasedLayout} ${layout} ${Panel.requiresConstraintBasedLayout()}`);
  return 0;
}
