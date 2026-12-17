import native from "objc-registration-native.h";
import objc from "std/objc";
import console from "std/console";
import { thread } from "std/thread";

class NativeRegistrationHandler implements native.ZNativeRegistrationHandler {
  function receive(
    in owner: native.ZNativeRegistrationOwner,
    value: i32
  ): void as "registrationOwner:didReceiveValue:" {
    if (value == -1) owner.emitValue(value);
    console.log(`received ${value}`);
  }
}

@thread(main)
class NativeRegistrationRoot {
  owner: native.ZNativeRegistrationOwner;
  registration: objc.Registration;

  function publish(): void {
    this.owner.emitValue(42);
  }
}

@thread(main)
function createRegistrationRoot(): NativeRegistrationRoot {
  const owner = native.ZNativeRegistrationOwner.alloc().init();
  const handler = new NativeRegistrationHandler({});
  const registration = objc.register({
    add: owner.addHandler(handler, "bridge"),
    remove: owner.removeHandlerForName("bridge"),
  });
  return new NativeRegistrationRoot({ owner, registration });
}

@thread(main)
function main(): i32 {
  const root = createRegistrationRoot();
  root.publish();
  return 0;
}
