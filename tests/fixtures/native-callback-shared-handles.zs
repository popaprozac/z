import console from "std/console";
import native from "./native-callback-shared-handles.h";

class Kept {
  objects: Array<native.ZChObject>;
  function keep(inout this, object: native.ZChObject): void { this.objects.push(object); }
}

// An ordinary closure owns what it is given, and drops it.
function give(take: (object: native.ZChObject) => void, in object: native.ZChObject): void { take(object); }

function visited(): void {
  const file = native.z_ch_open();
  native.z_ch_visit(file, (lent) => { console.log(`closed during the call ${native.z_ch_closed()}`); });
  console.log(`closed after it ${native.z_ch_closed()}`);
}

function main(): i32 {
  const made = native.z_ch_object();
  // C lends its object to the closure, which releases nothing.
  native.z_ch_on(made, move (self) => { if (self != null) console.log(`called with ${native.z_ch_references(self)}`); });
  native.z_ch_on(made, move (self) => { console.log("ignored"); });
  native.z_ch_on_erased(made, move (self) => { console.log(`named with ${native.z_ch_references(self)}`); });
  native.z_ch_on_erased(made, move (self) => native.z_ch_on_erased(self, move (inner) => {}));
  console.log(`after ${native.z_ch_references(made)}`);

  // Keeping it takes a reference.
  const kept = new Kept({ objects: Array<native.ZChObject>() });
  native.z_ch_on_erased(made, move (self) => kept.keep(copy self));
  console.log(`kept ${native.z_ch_references(made)}`);
  give((object) => console.log(`given ${native.z_ch_references(object)}`), made);
  console.log(`still ${native.z_ch_references(made)}`);

  visited();
  console.log(`closed at the end ${native.z_ch_closed()}`);

  const parent = native.z_ch_parent(made);
  const alone = parent == null;
  const accompanied = parent != null;
  console.log(`${alone} ${accompanied}`);
  return 0;
}
