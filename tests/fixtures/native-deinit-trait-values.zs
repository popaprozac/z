import console from "std/console";

// A deinit boxes, checks and calls trait values: a conversion, `instanceof`
// of a converted implementor, and a requirement call, on a struct and a class
// implementor. Deinit bodies were emitted before the trait runtime, so clang
// found the box, vtable and dispatch helper undeclared.
trait View {
  function describe(): String;
}

struct Note implements View {
  text: String;
  function describe(): String { return copy this.text; }
}

class Badge implements View {
  label: String;
  constructor(label: String) { this.label = label; }
  function describe(): String { return copy this.label; }
}

function show(in view: View): String {
  return view.describe();
}

class Holder {
  view: View;
  constructor(view: View) { this.view = view; }
  deinit {
    const note: View = Note({ text: "parting" });
    const badge: View = new Badge("badge");
    const isNote = this.view instanceof Note;
    const isBadge = badge instanceof Badge;
    console.log(`deinit ${isNote} ${isBadge} ${this.view.describe()} ${note.describe()} ${badge.describe()}`);
  }
}

function main(): i32 {
  const first: View = Note({ text: "first" });
  const second: View = new Badge("second");
  console.log(`${show(first)} ${show(second)}`);
  {
    const holder = new Holder(Note({ text: "held" }));
    console.log(`made ${show(holder.view)}`);
  }
  return 0;
}
