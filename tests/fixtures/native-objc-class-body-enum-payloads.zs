import console from "std/console";
import Foundation from "Foundation/Foundation.h";

// An enum with an Objective-C payload built, stored and matched in a class
// constructor and deinit: the payload is retained once by each holder.
enum Boxed {
  text Foundation.NSString,
  empty,
}

class Holder {
  state: Boxed;
  length: usize;
  constructor() {
    const word: Foundation.NSString = "hello";
    const made = Boxed.text(word);
    this.length = match (in made) {
      text(item) => item.length;
      empty => usize(0);
    };
    this.state = made;
  }
  deinit {
    const bye: Foundation.NSString = "bye";
    const local = Boxed.text(bye);
    const seen = match (in this.state) {
      text(item) => item.length;
      empty => usize(0);
    };
    const other = match (in local) {
      text(item) => item.length;
      empty => usize(0);
    };
    console.log(`deinit ${seen} ${other}`);
  }
}

function main(): i32 {
  const warm: Foundation.NSString = "warm";
  console.log(`warm ${warm.length}`);
  {
    const holder = new Holder();
    console.log(`length ${holder.length}`);
  }
  return 0;
}
