// `instanceof` naming a Z class that extends an Objective-C class: the same
// isKindOfClass: check as for an imported class, against the class the
// compiler emits for it. The true branch, and the path after a negated early
// return, narrow the binding so the class's Z methods can be called.
import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { thread } from "std/thread";

@thread(main)
class Panel extends AppKit.NSView {
  private number: i32;

  constructor(number: i32) {
    super.initWithFrame(AppKit.NSMakeRect(0, 0, 10, 10));
    this.number = number;
  }

  function describe(): String {
    return `panel ${this.number}`;
  }
}

// A Z class under a deeper AppKit class: NSButton, an NSControl, an NSView.
@thread(main)
class Toggle extends AppKit.NSButton {
  private presses: i32;

  constructor(presses: i32) {
    super.initWithFrame(AppKit.NSMakeRect(0, 0, 20, 20));
    this.presses = presses;
  }

  function pressed(): i32 {
    return this.presses;
  }
}

@thread(main)
function describe(in view: AppKit.NSView): String {
  if (view instanceof Panel) return view.describe();
  if (view instanceof Toggle) return `toggle ${view.pressed()}`;
  if (view instanceof AppKit.NSButton) return "button";
  return "view";
}

@thread(main)
function label(in view: AppKit.NSView): String {
  if (!(view instanceof Panel)) return "none";
  return view.describe();
}

@thread(main)
export function main(): i32 {
  const panel: AppKit.NSView = new Panel(1);
  const plain = AppKit.NSView.alloc().initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1));
  const toggle: AppKit.NSView = new Toggle(3);
  const button: AppKit.NSView = AppKit.NSButton.alloc().initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1));
  const kinds = `${describe(panel)}, ${describe(plain)}, ${describe(toggle)}, ${describe(button)}`;
  const labels = `${label(panel)}, ${label(plain)}, ${label(toggle)}`;
  console.log(kinds);
  console.log(labels);
  console.log(panel instanceof Panel, plain instanceof Panel, toggle instanceof Panel, toggle instanceof Toggle,
    button instanceof Toggle, toggle instanceof AppKit.NSControl, panel instanceof AppKit.NSControl);
  return 0;
}
