// Objective-C subclasses that implement a Z trait: a bound takes them, and a
// trait value holds the object itself.
import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { thread } from "std/thread";
import { Counting, Plain, Responder, Tracked } from "./counting.zs";

@thread(main)
function show(in value: Counting): void {
  const text = value.label("n");
  console.log(text);
}

@thread(main)
function bump<C: Counting>(inout value: C): void { value.add(1); }

@thread(main)
function make(hits: i32): Counting { return new Tracked<AppKit.NSButton>(hits); }

@thread(main)
function lists(): void {
  let button = new Tracked<AppKit.NSButton>(1);
  show(button);
  bump(inout button);

  let all = Array<Counting>();
  all.push(button);
  all.push(new Tracked<AppKit.NSTextField>(10));
  all.push(new Plain(20));
  let index: usize = 0;
  while (index < all.length) {
    all[index].add(1);
    all[index].setHidden(true);
    index = index + 1;
  }
  let sum = 0;
  for (const each of all) { sum = sum + each.count(); }
  console.log(`${sum} ${button.count()} ${button.hidden}`);
}

@thread(main)
function narrows(): void {
  let held = make(5);
  console.log(`${held instanceof Tracked<AppKit.NSButton>} ${held instanceof Tracked<AppKit.NSTextField>} ${held instanceof Plain}`);
  if (held instanceof Tracked<AppKit.NSButton>) {
    held.title = "press";
    held.add(1);
    const title = held.title;
    const owned: Tracked<AppKit.NSButton> = held;
    console.log(`${title} ${owned.count()}`);
  }
  held = new Plain(3);
  show(held);
}

// Each object goes when the last trait value or local holding it does.
@thread(main)
function releases(): void {
  let held: Counting = new Responder(1);
  held = new Responder(2);
  {
    const lent = new Responder(3);
    show(lent);
    show(lent);
    let list = Array<Counting>();
    list.push(lent);
    list.push(new Responder(4));
    if (held instanceof Responder) {
      const shared: Responder = held;
      shared.add(5);
    }
  }
  console.log("end");
}

@thread(main)
function main(): i32 {
  lists();
  narrows();
  releases();
  return 0;
}
