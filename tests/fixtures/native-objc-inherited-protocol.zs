// An adapter for a protocol answers the methods it inherits from the
// protocols it extends, and conforms to them.
import native from "native-objc-inherited-protocol.h";
import console from "std/console";
import objc from "std/objc";
import { thread } from "std/thread";

@thread(main)
class Watcher implements native.ZInheritedChild {
  changes: i32;
  notes: Array<native.ZInheritedNote>;
  function scaled(value: i32): i32 as "scaled:" { return value * 7; }
  function measure(inout this, in note: native.ZInheritedNote): i32 as "measure:" {
    this.notes.push(note);
    return note.value;
  }
  function changed(inout this, value: i32): void as "childChanged:" {
    this.changes = this.changes + value;
  }
}

@thread(main)
function main(): i32 {
  const watcher = new Watcher({ changes: 0, notes: Array<native.ZInheritedNote>() });
  const adapter = objc.adapt<native.ZInheritedChild>(watcher);
  console.log(`answers ${native.ZInheritedDriver.answers(adapter)}`);
  console.log(`drive ${native.ZInheritedDriver.drive(adapter)}`);
  console.log(`changes ${watcher.changes} kept ${watcher.notes.length} value ${watcher.notes[0].value}`);
  return 0;
}
