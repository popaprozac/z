// Overloaded methods of a class that extends an Objective-C class, and of one
// that answers an Objective-C protocol. `as "selector"` says which member the
// Objective-C side calls, and objc.selector takes the member with the
// registration's callback type.
import native from "native-objc-overloaded-members.h";
import console from "std/console";
import objc from "std/objc";
import { thread } from "std/thread";

@thread(main)
class Receiver extends native.ZOverloadControl {
  private total: i32;

  constructor(value: i32) {
    super.initWithValue(value);
    this.total = value;
  }

  overload function receive(inout this, value: i32): i32 as "receiveNumber:" {
    this.total = this.total + value;
    return this.total;
  }
  overload function receive(in object: native.ZOverloadControl): i32 as "receiveObject:" {
    return object.value() + this.helper(1) + this.helper(true);
  }
  overload function receive(a: i32, b: i32): i32 { return a * b; }
  overload override function scaled(value: i32): i32 as "scaled:" { return value * 7; }
  overload function scaled(value: i32, by: i32): i32 { return value * by; }
  private overload function helper(x: i32): i32 { return x + this.total; }
  private overload function helper(x: boolean): i32 { return 1000; }
}

@thread(main)
class Reader implements native.ZOverloadReader {
  seen: i32;
  overload function read(inout this, value: i32): i32 as "readNumber:" {
    this.seen = this.seen + 1;
    return value;
  }
  overload function read(inout this, in control: native.ZOverloadControl): i32 as "readControl:" {
    this.seen = this.seen + 1;
    return control.value();
  }
  overload function read(): i32 { return this.seen; }
}

@thread(main)
function main(): i32 {
  const receiver = new Receiver(40);
  receiver.registerNumberTarget(receiver, selector: objc.selector(Receiver.receive));
  const number = receiver.fireNumber(1);
  receiver.registerObjectTarget(receiver, selector: objc.selector(Receiver.receive));
  const object = receiver.fireObject(receiver);
  receiver.invalidate();
  console.log(`${number} ${object} ${receiver.receive(3, 4)} ${receiver.receive(5)}`);
  console.log(`${receiver.fireScaled(3)} ${receiver.scaled(2)} ${receiver.scaled(2, 5)}`);
  const reader = new Reader({ seen: 0 });
  const adapter = objc.adapt<native.ZOverloadReader>(reader);
  console.log(`${native.ZOverloadDriver.drive(adapter, control: receiver)} ${reader.read()}`);
  return 0;
}
