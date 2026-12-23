import native from "objc-registration.h";
import objc from "std/objc";
import console from "std/console";
import { thread } from "std/thread";

class RegistrationHandler implements native.ZRegistrationHandler {
  function receive(
    in owner: native.ZRegistrationOwner,
    value: i32
  ): void as "registrationOwner:didReceiveValue:" {
    console.log(`received ${value}`);
  }
}

@thread(main)
class RegistrationRoot {
  owner: native.ZRegistrationOwner;
  registration: objc.Registration;

  function publish(): void {
    this.owner.emitValue(42);
  }
}

@thread(main)
function createRegistrationRoot(): RegistrationRoot {
  const owner = native.ZRegistrationOwner.alloc().init();
  const handler = new RegistrationHandler({});
  const registration = objc.register({
    add: owner.addHandler(handler, "bridge"),
    remove: owner.removeHandlerForName("bridge"),
  });
  return new RegistrationRoot({ owner, registration });
}

function main(): i32 {
  const root = createRegistrationRoot();
  root.publish();
  return 0;
}
