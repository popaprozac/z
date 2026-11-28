import console from "std/console";
import { Map } from "std/collections";

// A view that a method or function returns points into storage its caller
// names: the receiver, or an immutable input. The result stays tied to that
// owner, and may itself be returned where the owner outlives the call.

struct Display {
  name: String;
  scale: i32;
}

struct Session {
  screen: Display;

  function shown(): view Display {
    return this.screen;
  }

  function maybeShown(): Option<view Display> {
    return Option.some(this.screen);
  }
}

struct Holder {
  session: Session;

  // A view method's result on this receiver's own storage.
  function inner(): view Display {
    return this.session.shown();
  }
}

function make(in name: String, scale: i32): Session {
  return Session({ screen: Display({ name: copy name, scale }) });
}

// A view method's result on an immutable input.
function outer(in session: Session): view Display {
  return session.shown();
}

function maybeOuter(in session: Session): Option<view Display> {
  return session.maybeShown();
}

// An optional chain and a collection lookup on an immutable input.
function chained(in session: Option<Session>): Option<view Display> {
  return session?.screen;
}

function found(in items: Map<i32, Display>, key: i32): Option<view Display> {
  return items.get(key);
}

function show(in label: String, in display: Option<view Display>): void {
  match (in display) {
    some(value) => console.log(`${label} ${value.name} ${value.scale}`);
    none => console.log(`${label} none`);
  }
}

function main(): i32 {
  const holder = Holder({ session: make("main", 2) });
  const inner = holder.inner();
  console.log(`inner ${inner.name} ${inner.scale}`);

  let session = make("side", 3);
  const shown = outer(session);
  console.log(`outer ${shown.name} ${shown.scale}`);
  const maybe = maybeOuter(session);
  show("maybe", maybe);
  // The views are no longer used, so their owner may change.
  session = make("next", 4);
  const next = session.shown();
  console.log(`next ${next.name} ${next.scale}`);

  const present = Option.some(make("opt", 5));
  const absent = Option<Session>.none;
  const chainedPresent = chained(present);
  show("chained", chainedPresent);
  const chainedAbsent = chained(absent);
  show("chained", chainedAbsent);

  let items = Map<i32, Display>();
  items.set(1, Display({ name: "one", scale: 1 }));
  const first = found(items, 1);
  show("found", first);
  const missing = found(items, 2);
  show("found", missing);
  return 0;
}
