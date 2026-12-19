// A stored Option of an Objective-C object or protocol value is shared like
// what it holds: a read, a by-value argument, a return, a copy, and a closure
// capture each take a reference of their own, and the source stays usable.
// Each line prints tags, whether two holders name the same object, and the
// tracked objects alive; the header aborts at exit if any is left.
import native from "native-objc-option-reads.h";
import console from "std/console";
import objc from "std/objc";
import { thread } from "std/thread";

struct Holder { thing?: native.ZOptionTracked; }

function make(tag: i32): Option<native.ZOptionTracked> {
  const view = native.ZOptionTracked.alloc().init();
  view.tag = tag;
  return Option.some(view);
}

function tagOf(in value: Option<native.ZOptionTracked>): i32 {
  match (in value) {
    some(view) => return view.tag;
    none => return -1;
  }
}

function same(in left: Option<native.ZOptionTracked>, in right: Option<native.ZOptionTracked>): boolean {
  match (in left) {
    some(a) => match (in right) {
      some(b) => return a == b;
      none => return false;
    }
    none => return false;
  }
}

function keep(value: Option<native.ZOptionTracked>): i32 {
  return tagOf(value);
}

function thingOf(in holder: Holder): Option<native.ZOptionTracked> {
  return holder.thing;
}

function reads(): void {
  const holder = Holder({ thing: make(1) });
  const fromField = holder.thing;
  const fromLocal = fromField;
  let items = Array<Option<native.ZOptionTracked>>();
  items.push(make(2));
  const fromElement = items[0];
  console.log("reads", tagOf(fromField), tagOf(fromLocal), tagOf(fromElement),
    same(fromField, holder.thing), same(fromLocal, fromField), same(fromElement, items[0]),
    native.z_option_count());
}

function passes(): void {
  const holder = Holder({ thing: make(3) });
  const local = holder.thing;
  console.log("passes", keep(holder.thing), keep(local), tagOf(holder.thing), tagOf(local),
    native.z_option_count());
  const returned = thingOf(holder);
  const copied = copy holder.thing;
  console.log("returns", tagOf(returned), same(returned, holder.thing), same(copied, holder.thing),
    native.z_option_count());
}

function captures(): void {
  const holder = Holder({ thing: make(4) });
  const local = holder.thing;
  const read = move (): i32 => tagOf(local);
  console.log("captures", read(), tagOf(local), tagOf(holder.thing), native.z_option_count());
}

function replaces(): void {
  let holder = Holder({ thing: make(5) });
  const kept = holder.thing;
  holder.thing = Option.none;
  console.log("cleared", tagOf(kept), tagOf(holder.thing), native.z_option_count());
  holder.thing = make(6);
  const second = holder.thing;
  holder = Holder({ thing: make(7) });
  console.log("replaced", tagOf(kept), tagOf(second), tagOf(holder.thing), native.z_option_count());
}

function matches(): void {
  const holder = Holder({ thing: make(8) });
  const borrowed: i32 = match (in holder.thing) { some(view) => view.tag; none => 0; };
  const lent: i32 = match (holder.thing) { some(view) => view.tag; none => 0; };
  const local = holder.thing;
  const taken: i32 = match (local) { some(view) => view.tag; none => 0; };
  let source = holder.thing;
  const moved = move source;
  console.log("matches", borrowed, lent, taken, tagOf(moved), same(moved, holder.thing),
    native.z_option_count());
}

struct Tags { tagged?: native.ZTagged; }

function tagged(in value: Option<native.ZTagged>): i32 {
  match (in value) {
    some(view) => return view.tag;
    none => return -1;
  }
}

function keepTagged(value: Option<native.ZTagged>): i32 {
  return tagged(value);
}

// A protocol value: the visitor reads and keeps the Option it stored.
@thread(main)
class Visitor implements native.ZTaggedVisitor {
  kept: Option<native.ZTagged>;

  function visit(inout this, in value: native.ZTagged): void as "visit:" {
    const tags = Tags({ tagged: Option.some(value) });
    const shared = tags.tagged;
    const lent: i32 = match (tags.tagged) { some(view) => view.tag; none => 0; };
    this.kept = tags.tagged;
    console.log("protocol", tagged(shared), lent, keepTagged(tags.tagged), native.z_option_count());
  }
}

@thread(main)
function protocols(): void {
  const visitor = new Visitor({ kept: Option.none });
  native.ZOptionTracked.send(9, to: objc.adapt<native.ZTaggedVisitor>(visitor));
  const later = visitor.kept;
  console.log("kept", tagged(later), tagged(visitor.kept), native.z_option_count());
}

function main(): i32 {
  native.z_option_watch();
  reads();
  passes();
  captures();
  replaces();
  matches();
  protocols();
  console.log("after", native.z_option_count());
  return 0;
}
