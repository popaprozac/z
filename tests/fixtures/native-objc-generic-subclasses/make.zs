import AppKit from "AppKit/AppKit.h";
import { thread } from "std/thread";
import { Tracked } from "./tracked.zs";

@thread(main)
export function build<C: AppKit.NSControl>(width: f64): Tracked<C> { return new Tracked<C>(null, width); }

@thread(main)
export function makeButton(width: f64): Tracked<AppKit.NSButton> { return build<AppKit.NSButton>(width); }

@thread(main)
export function isTrackedButton(in view: AppKit.NSView): boolean {
  return view instanceof Tracked<AppKit.NSButton>;
}
