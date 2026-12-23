// A Z subclass of a class that observes itself in its initializer. The
// observation swaps the instance's class for a runtime subclass of the Z
// class, and the generated initializer took that for a superclass
// initializer returning some other object, so construction aborted.
import native from "native-objc-subclass-kvo-init.h";
import console from "std/console";
import { thread } from "std/thread";

// No fields: the bare repro shape.
@thread(main)
class Plain extends native.ZKvoObserved {
  constructor(value: i32) {
    super.initWithValue(value);
  }
}

// A field and a Z-only method, which needs the Ready receiver.
@thread(main)
class Labeled extends native.ZKvoObserved {
  private label: i32;

  constructor(value: i32) {
    super.initWithValue(value);
    this.label = value * 10;
  }

  function described(): i32 {
    return this.label + this.value;
  }
}

@thread(main)
function construct(): void {
  const plain = new Plain(1);
  const labeled = new Labeled(2);
  console.log("swapped", native.z_kvo_swapped(plain), native.z_kvo_swapped(labeled));
  labeled.value = 3;
  plain.value = 4;
  console.log("observed", native.z_kvo_change_count(), labeled.described(), plain.value);
  console.log("alive", native.z_kvo_count());
}

@thread(main)
function main(): i32 {
  construct();
  console.log("after", native.z_kvo_count());
  return 0;
}
