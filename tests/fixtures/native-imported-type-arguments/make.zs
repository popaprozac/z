import AppKit from "AppKit/AppKit.h";
import { thread } from "std/thread";
import { Cell, Pair, Source, pairOf, valueOf } from "./shapes.zs";

@thread(main)
export function button(tag: i32): AppKit.NSButton {
  const made = AppKit.NSButton.alloc().initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1));
  made.tag = isize(tag);
  return made;
}

@thread(main)
export class Numbered implements Source<AppKit.NSButton> {
  private tag: i32;
  constructor(tag: i32) { this.tag = tag; }
  function next(): AppKit.NSButton { return button(this.tag); }
}

@thread(main)
export function pair(): Pair<AppKit.NSButton> { return pairOf(button(1)); }
@thread(main)
export function cell(): Cell<AppKit.NSButton> { return new Cell<AppKit.NSButton>(button(2)); }
@thread(main)
export function source(): Source<AppKit.NSButton> { return new Numbered(3); }
@thread(main)
export function tagOf(pair: Pair<AppKit.NSButton>): isize { return valueOf(pair).tag; }
@thread(main)
export function repeated(in cell: Cell<AppKit.NSButton>): Pair<AppKit.NSButton> { return cell.with(button(4)); }
