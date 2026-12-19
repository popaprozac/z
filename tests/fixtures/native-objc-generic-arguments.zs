// A generic Z class or struct whose type argument is an Objective-C class:
// one a header declares, Z subclasses of it (clang offered AppKit's NSPanel
// for the unknown `Z_Panel`), and AppKit's own NSView. Native lowering took
// the argument for a Z class of its source name (`Z_Card`,
// `Z_AppKit.NSView`), which clang refused. Lines end with the tracked
// objects alive; the header aborts at exit if any is left.
import AppKit from "AppKit/AppKit.h";
import native from "native-objc-generic-arguments.h";
import console from "std/console";
import objc from "std/objc";
import { thread } from "std/thread";

class Kept<T> {
  key: usize;
  item: T;

  function current(): T {
    return this.item;
  }
}

struct Slot<T> {
  key: usize;
  item: T;
}

@thread(main)
class Card extends native.ZGenericTracked {
  constructor(tag: i32) {
    super.initWithTag(tag);
  }

  function doubled(): i32 {
    return this.tag * 2;
  }
}

@thread(main)
class Panel extends native.ZGenericTracked {
  constructor(tag: i32) {
    super.initWithTag(tag);
  }

  function tripled(): i32 {
    return this.tag * 3;
  }
}

@thread(main)
function keepCard(tag: i32): Kept<Card> {
  return new Kept<Card>({ key: usize(tag), item: new Card(tag) });
}

@thread(main)
function cardOf(in kept: Kept<Card>): i32 {
  return kept.item.doubled();
}

@thread(main)
function panelOf(in slot: Slot<Panel>): i32 {
  return slot.item.tripled();
}

@thread(main)
function consume(slot: Slot<Panel>): i32 {
  return slot.item.tripled();
}

@thread(main)
function imported(): void {
  const kept = new Kept<native.ZGenericTracked>({ key: 1, item: native.ZGenericTracked.alloc().initWithTag(1) });
  const slot = Slot<native.ZGenericTracked>({ key: 2, item: native.ZGenericTracked.alloc().initWithTag(2) });
  console.log("imported", kept.item.tag, slot.item.tag, native.z_generic_count());
}

@thread(main)
function subclasses(): void {
  const kept = new Kept<Card>({ key: 3, item: new Card(3) });
  const slot = Slot<Panel>({ key: 4, item: new Panel(4) });
  console.log("subclasses", kept.item.doubled(), slot.item.tripled(), kept.item.tag, native.z_generic_count());
}

@thread(main)
function collections(): void {
  let cards = Array<Kept<Card>>();
  cards.push(keepCard(5));
  cards.push(keepCard(6));
  const loose: Option<Card> = Option.some(new Card(7));
  const maybe: Option<Kept<Card>> = Option.some(keepCard(8));
  let total: i32 = 0;
  for (const kept of cards) {
    total = total + kept.item.doubled();
  }
  match (in loose) {
    some(card) => total = total + card.tag;
    none => {}
  }
  match (in maybe) {
    some(kept) => total = total + kept.item.tag;
    none => {}
  }
  console.log("collections", cards.length, total, native.z_generic_count());
}

@thread(main)
function passes(): void {
  const kept = keepCard(9);
  const slot = Slot<Panel>({ key: 10, item: new Panel(10) });
  console.log("passes", cardOf(kept), panelOf(slot), kept.item.tag, slot.item.tag, native.z_generic_count());
  console.log("moved", consume(slot));
}

@thread(main)
function replaces(): void {
  let kept = new Kept<Card>({ key: 11, item: new Card(11) });
  const first = kept.item;
  kept.item = new Card(12);
  let slot = Slot<native.ZGenericTracked>({ key: 13, item: native.ZGenericTracked.alloc().initWithTag(13) });
  slot.item = native.ZGenericTracked.alloc().initWithTag(14);
  console.log("replaces", first.tag, kept.item.tag, slot.item.tag, native.z_generic_count());
}

function returned(): void {
  const kept = new Kept<native.ZGenericPlain>({ key: 15, item: native.ZGenericPlain.alloc().initWithTag(15) });
  // A Z method's Objective-C result is autoreleased; the pool drains it.
  const tag = objc.pool((): i32 => {
    return kept.current().tag;
  });
  const same = objc.pool((): boolean => {
    return kept.current() == kept.item;
  });
  console.log("returned", tag, same, native.z_generic_count());
}

@thread(main)
function appkit(): void {
  const view = AppKit.NSView.alloc().initWithFrame(AppKit.NSMakeRect(0, 0, 10, 20));
  const kept = new Kept<AppKit.NSView>({ key: 16, item: view });
  const slot = Slot<AppKit.NSView>({ key: 17, item: AppKit.NSView.alloc().initWithFrame(AppKit.NSMakeRect(0, 0, 30, 40)) });
  console.log("appkit", kept.item.frame.size.height, slot.item.frame.size.width, kept.item == view);
}

@thread(main)
export function main(): i32 {
  native.z_generic_watch();
  imported();
  subclasses();
  collections();
  passes();
  replaces();
  returned();
  appkit();
  console.log("after", native.z_generic_count());
  return 0;
}
