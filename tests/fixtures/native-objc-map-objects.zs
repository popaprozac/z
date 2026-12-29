import console from "std/console";
import objc from "std/objc";
import Foundation from "Foundation/Foundation.h";
import { Map } from "std/collections";
import { Mutex } from "std/sync";

// Objective-C objects as the values of a Map. A map that holds its values
// weakly tells which objects are still there.

type Seen = Foundation.NSMapTable;
type Text = Foundation.NSMutableString;

function text(in seen: Seen, name: String): Text {
  const made = Foundation.NSMutableString.stringWithString(`a text that is too long to be stored in a pointer, ${name}`);
  seen.setObject(made, Foundation.NSString.stringWithString(name));
  return made;
}

function alive(in seen: Seen, count: i32): i32 {
  let found: i32 = 0;
  objc.pool((): void => {
    let index: i32 = 0;
    while (index < count) {
      const key = Foundation.NSString.stringWithString(`t${index}`);
      if (seen.objectForKey(key) != null) found = found + 1;
      index = index + 1;
    }
  });
  return found;
}

function size(in shown: Text): usize { return shown.length; }

function use(in seen: Seen): void {
  let kept = Map<i32, Text>();
  let list = Array<Text>();
  objc.pool((): void => {
    let index: i32 = 0;
    while (index < 12) {
      kept.set(index, text(seen, `t${index}`));
      index = index + 1;
    }
  });
  console.log(`made ${alive(seen, 12)}`);
  objc.pool((): void => {
    match (kept.get(1)) {
      some(found) => {
        console.log(`found ${found.length} ${size(found)}`);
        list.push(found);
      }
      none => {}
    }
    const other = kept.get(40) ?? text(seen, "t40");
    let total: usize = 0;
    for (const { key, value } of kept) { total = total + value.length; }
    console.log(`other ${other.length} total ${total}`);
  });
  const gone = kept.delete(1);
  console.log(`deleted ${gone} ${alive(seen, 12)}`);
  list.clear();
  console.log(`let go ${alive(seen, 12)}`);
  objc.pool((): void => {
    kept.update(2, text(seen, "u0"), (inout found): void => { found.appendString("..."); });
    kept.update(3, text(seen, "u1"), (inout found): void => { found = text(seen, "u2"); });
    kept.update(50, text(seen, "u3"), (inout found): void => { found.appendString("!"); });
    const changed = kept.update(2, text(seen, "u4"), (in found): usize => found.length);
    const same = kept.update(50, text(seen, "u5"), (in found): Text => found);
    console.log(`updated ${changed} ${same.length}`);
  });
  console.log(`replaced ${alive(seen, 12)}`);
  objc.pool((): void => {
    match (kept.remove(4)) {
      some(taken) => console.log(`took ${taken.length}`);
      none => {}
    }
    const turns = Mutex<i32>(0);
    const held = text(seen, "h0");
    const back = turns.withLock((inout turn): Text => {
      turn = turn + 1;
      return held;
    });
    console.log(`locked ${back.length}`);
  });
  console.log(`removed ${alive(seen, 12)}`);
  kept.clear();
  console.log(`cleared ${alive(seen, 12)}`);
  objc.pool((): void => { kept.set(1, text(seen, "t1")); });
}

function main(): i32 {
  const seen = Foundation.NSMapTable.strongToWeakObjectsMapTable();
  objc.pool((): void => { use(seen); });
  console.log(`end ${alive(seen, 12)}`);
  return 0;
}
