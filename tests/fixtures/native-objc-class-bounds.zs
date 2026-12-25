// A type parameter bounded by an Objective-C class takes that class and its
// subclasses. In the body it has the class's members and converts to it.
import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { thread } from "std/thread";

@thread(main)
function plainField(height: f64): AppKit.NSTextField {
  return AppKit.NSTextField.alloc().initWithFrame(AppKit.NSMakeRect(0, 0, 10, height));
}

@thread(main)
function secureField(height: f64): AppKit.NSSecureTextField {
  return AppKit.NSSecureTextField.alloc().initWithFrame(AppKit.NSMakeRect(0, 0, 10, height));
}

@thread(main)
function heightOf(in view: AppKit.NSView): f64 { return view.frame.size.height; }

// Methods, and properties read and written.
@thread(main)
function fill<F: AppKit.NSTextField>(in field: F, text: String): String {
  field.setStringValue(text);
  field.hidden = true;
  return field.stringValue;
}

// Conversion to the bound and to a class above it, and a bound met by a
// narrower bound.
@thread(main)
function twice<F: AppKit.NSTextField>(in field: F): f64 {
  const view: AppKit.NSView = field;
  return heightOf(field) + heightOf(view);
}
@thread(main)
function nested<F: AppKit.NSSecureTextField>(in field: F): f64 { return twice(field); }

// The caller gets its own class back.
@thread(main)
function shown<V: AppKit.NSView>(view: V, hidden: boolean): V {
  view.setHidden(hidden);
  return view;
}

@thread(main)
function kind<V: AppKit.NSView>(in view: V): String {
  if (view instanceof AppKit.NSSecureTextField) return "secure";
  return "plain";
}

@thread(main)
function same<V: AppKit.NSView>(a: V, b: V, view: AppKit.NSView): String {
  return `${a == b} ${a != b} ${a == view}`;
}

@thread(main)
function height<V: AppKit.NSView>(view: V | null): f64 {
  if (view != null) return view.frame.size.height + heightOf(view);
  return -1;
}

@thread(main)
function total<V: AppKit.NSView>(in views: Array<V>): f64 {
  let sum: f64 = 0;
  for (const view of views) {
    view.hidden = true;
    sum = sum + heightOf(view);
  }
  return sum;
}

@thread(main)
function through<V: AppKit.NSView>(make: @thread(main) () => V): f64 {
  const view = make();
  const read = @thread(main) (): f64 => heightOf(view) + view.frame.size.height;
  return read() + make().frame.size.height;
}

@thread(main)
class Row<F: AppKit.NSTextField> {
  private field: F;
  constructor(field: F) { this.field = field; }
  function set(text: String): void { this.field.stringValue = text; }
  function text(): String { return this.field.stringValue; }
  function height(): f64 { return heightOf(this.field); }
  function holds(in other: F): boolean { return this.field == other; }
  function get(): F { return this.field; }
}

// A Z class that extends the bound meets it, also where it is declared later.
@thread(main)
function countIn(in row: Row<Late>): i32 { return row.get().count(); }
@thread(main)
function countOf<L: Late>(in late: L): i32 { return late.count(); }

@thread(main)
class Late extends AppKit.NSTextField {
  private value: i32;
  constructor(value: i32) {
    super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 9));
    this.value = value;
  }
  function count(): i32 { return this.value; }
}

@thread(main)
function main(): i32 {
  const plain = plainField(20);
  const secure = secureField(30);
  const first = fill(plain, "first");
  const second = fill(secure, "second");
  const third = fill<AppKit.NSTextField>(secure, "third");
  console.log(`${first} ${second} ${third} ${plain.hidden}`);
  console.log(`${twice(plain)} ${nested(secure)}`);
  const returned = shown(secure, false);
  returned.setStringValue("returned");
  const text = secure.stringValue;
  console.log(`${text} ${secure.hidden}`);
  const kinds = `${kind(plain)} ${kind(secure)}`;
  console.log(kinds);
  const identity = same(secure, returned, plain);
  console.log(identity);
  console.log(`${height<AppKit.NSView>(plain)} ${height<AppKit.NSView>(null)}`);
  let fields = Array<AppKit.NSSecureTextField>();
  fields.push(secure);
  fields.push(secureField(5));
  console.log(`${total(fields)} ${fields[0].hidden}`);
  console.log(`${through(@thread(main) (): AppKit.NSSecureTextField => secureField(7))}`);
  const row = new Row(secure);
  row.set("row");
  const rowText = row.text();
  console.log(`${rowText} ${row.height()} ${row.holds(secure)} ${row.holds(returned)}`);
  const wide = new Row<AppKit.NSTextField>(secure);
  console.log(`${wide.holds(plain)} ${wide.get() == secure}`);
  const late = new Late(4);
  const lateRow = new Row(late);
  console.log(`${countIn(lateRow)} ${countOf(late)} ${twice(late)}`);
  return 0;
}
