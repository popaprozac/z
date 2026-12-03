// Blocks whose parameter or result the header spells through a scalar typedef
// (like AppKit's NSModalResponse) keep that spelling in the block literal, and
// a received block captured by a block the host keeps stays alive.
import console from "std/console";
import objc from "std/objc";
import native from "native-objc-block-scalar-typedefs.h";

class Asker implements native.ZAsker {
  host: native.ZSheetHost;

  function ask(in completion: () => void): void as "askWithCompletion:" {
    // The host keeps this block after `ask` returns, so it must keep
    // `completion` alive too.
    this.host.beginWithHandler(move (response: i64) => {
      console.log(`ended ${response}`);
      completion();
    });
  }
}

function main(): i32 {
  const host = native.ZSheetHost.new();
  const asker = new Asker({ host: host });
  const adapter = objc.adapt<native.ZAsker>(asker);
  host.driveAsker(adapter);
  console.log("asked");
  host.end(7);
  const score = host.score((value: i64): i64 => value + 1);
  console.log(`score ${score}`);
  const checked = host.check((value: i64): boolean => value == 3);
  console.log(`check ${checked}`);
  return 0;
}
