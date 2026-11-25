import console from "std/console";

// A class instance placed in an enum payload is shared with it: the binding
// stays usable, and a match that consumes the enum releases only the
// payload's reference.

class Session {
  id: i32;

  deinit {
    console.log(`released session ${this.id}`);
  }
}

enum SessionOption {
  some Session,
  none,
}

struct Holder {
  option: SessionOption;
}

function observe(option: SessionOption): i32 {
  return match (option) {
    some(value) => value.id;
    none => -1;
  };
}

function main(): i32 {
  const session = new Session({ id: 7 });
  const first = SessionOption.some(session);
  const observed = match (first) {
    some(value) => value.id;
    none => -1;
  };
  console.log(`observed ${observed}`);
  // The binding is still live after the match consumed the first payload.
  const second = SessionOption.some(session);
  const passed = observe(second);
  console.log(`passed ${passed}`);
  const held = Holder({ option: SessionOption.some(session) });
  const kept = match (in held.option) {
    some(value) => value.id;
    none => -1;
  };
  console.log(`kept ${kept} ${session.id}`);
  return observed + passed + kept == 21 ? 0 : 1;
}
