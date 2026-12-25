// A class that extends its own type parameter: each instance is an
// Objective-C class of its own, the same one in every file that names it.
import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { thread } from "std/thread";
import { build, isTrackedButton, makeButton } from "./make.zs";
import { Owner, Tracked } from "./tracked.zs";

@thread(main)
function hide(in view: AppKit.NSView): void { view.setHidden(true); }

@thread(main)
function widthOf<V: AppKit.NSView>(in view: V): f64 { return view.frame.size.width; }

@thread(main)
function areaOf<C: AppKit.NSControl>(in control: Tracked<C>): f64 { return control.area(); }

// NSWindow only reads worksWhenModal; NSPanel can set it, so its instance can.
@thread(main)
class Framed<Base: AppKit.NSWindow> extends Base {
  constructor() {
    super.initWithContentRect(AppKit.NSMakeRect(0, 0, 40, 30), styleMask: AppKit.NSWindowStyleMaskTitled,
      backing: AppKit.NSBackingStoreBuffered, defer: true);
    this.setReleasedWhenClosed(false);
  }
}

// AppKit autoreleases controls while it sets them up, on some systems and not
// others. A responder goes when its last holder does.
@thread(main)
class Quiet<Base: AppKit.NSResponder> extends Base {
  private id: i32;
  constructor(id: i32) { super.init(); this.id = id; }
  deinit { console.log(`gone ${this.id}`); }
}

@thread(main)
function main(): i32 {
  const quiet = new Quiet<AppKit.NSResponder>(9);
  {
    const button = makeButton(3);
    const field = new Tracked<AppKit.NSSecureTextField>(button, 4);

    // The override runs for each instance and counts in its own storage.
    hide(button);
    hide(button);
    hide(field);
    console.log(`${button.hitCount()} ${field.hitCount()} ${button.hidden}`);
    field.rename("password");
    const name = field.name();
    console.log(name);

    // Members of the bound, and those only the actual superclass has.
    button.title = "press";
    const title = button.title;
    field.setStringValue("typed");
    const text = field.stringValue;
    console.log(`${title} ${text} ${field.hasPeer()} ${button.hasPeer()}`);
    console.log(`${widthOf(button)} ${widthOf(field)} ${button.area()} ${areaOf(field)}`);

    const owner = new Owner(7);
    console.log(`${button.ownerValue()}`);
    button.own(owner);
    console.log(`${button.ownerValue()}`);

    const same = button.itself();
    const twin = button.twin(5);
    console.log(`${button.sameAs(same)} ${button.sameAs(twin)} ${twin.hasPeer()}`);
    button.follow(twin);
    console.log(`${twin.hidden} ${twin.hitCount()}`);

    const view: AppKit.NSView = field;
    console.log(`${view instanceof AppKit.NSSecureTextField} ${view instanceof Tracked<AppKit.NSSecureTextField>} ${view instanceof Tracked<AppKit.NSTextField>}`);
    console.log(`${isTrackedButton(button)} ${isTrackedButton(twin)} ${isTrackedButton(view)}`);
    if (view instanceof Tracked<AppKit.NSSecureTextField>) {
      const narrowed = view.name();
      console.log(narrowed);
    }

    let all = Array<Tracked<AppKit.NSButton>>();
    all.push(button);
    all.push(twin);
    all.push(new Tracked<AppKit.NSButton>(null, 6));
    let sum: f64 = 0;
    for (const each of all) { sum = sum + each.area(); }
    console.log(`${sum}`);
  }
  const slider = build<AppKit.NSSlider>(9);
  slider.maxValue = 4;
  console.log(`${slider.maxValue}`);
  AppKit.NSApplication.sharedApplication;
  const window = new Framed<AppKit.NSWindow>();
  const panel = new Framed<AppKit.NSPanel>();
  panel.worksWhenModal = true;
  console.log(`${window.worksWhenModal} ${panel.worksWhenModal}`);
  return 0;
}
