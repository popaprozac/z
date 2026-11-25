import console from "std/console";
import { Map } from "std/collections";

// `receiver?.member` reads the member, and `receiver?.method(arguments)`
// calls the method, when the receiver holds a value. The result is lifted to
// Option, kept flat when the member already gives one; a void call gives
// nothing. The receiver's payload is borrowed, never copied or moved.

class Marker {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

class Account {
  id: i32;
  label: String;

  function describe(): String {
    return `${this.label}#${this.id}`;
  }

  function number(): i32 {
    return this.id;
  }
}

struct LoadError {
  code: i32;
}

struct Display {
  scale: i32;
  name: String;
}

struct Session {
  userId: i32;
  displayName: String;
  selectedDocumentId: Option<i32>;
  screen: Display;
  tags: Array<String>;

  function selection(): Option<i32> {
    return this.selectedDocumentId;
  }

  function summary(): String {
    return `${this.displayName} (#${this.userId})`;
  }

  function display(): Display {
    return Display({ scale: this.userId * 2, name: "main" });
  }

  function add(extra: i32): i32 {
    return this.userId + extra;
  }

  function join(in other: String): String {
    return `${this.displayName}+${other}`;
  }

  function shown(): view Display {
    return this.screen;
  }

  function loadSummary(): String throws LoadError {
    if (this.userId <= 0) { throw LoadError({ code: 404 }); }
    return this.summary();
  }

  function loadId(): i32 throws LoadError {
    if (this.userId <= 0) { throw LoadError({ code: 404 }); }
    return this.userId;
  }

  function check(): void throws LoadError {
    if (this.userId <= 0) { throw LoadError({ code: 404 }); }
    console.log(`checked ${this.displayName}`);
  }

  function report(): void {
    console.log(`active session: ${this.displayName}`);
  }
}

struct Dashboard {
  activeSession?: Session;

  function userId(): Option<i32> {
    return this.activeSession?.userId;
  }

  function summary(): Option<String> {
    return this.activeSession?.summary();
  }
}

struct Box<T> {
  value: T;

  function get(): T {
    return this.value;
  }
}

struct Wrapper {
  id: Option<i32>;
  label: Option<String>;
}

struct Guarded {
  marker: Marker;
  count: i32;

  function total(): i32 {
    return this.count + 1;
  }

  function name(): String {
    return `guarded ${this.count}`;
  }
}

function session(id: i32, in name: String): Session {
  let tags = Array<String>();
  tags.push("x");
  tags.push("yy");
  return Session({
    userId: id,
    displayName: copy name,
    selectedDocumentId: Option.some(7),
    screen: Display({ scale: 3, name: "side" }),
    tags,
  });
}

function dashboard(id: i32): Dashboard {
  return Dashboard({ activeSession: session(id, "Ada") });
}

// A receiver the expression makes: it is read, then destroyed.
function pick(id: i32): Option<Session> {
  if (id == 0) { return Option.none; }
  return Option.some(session(id, "Pat"));
}

function guarded(count: i32): Option<Guarded> {
  if (count == 0) { return Option.none; }
  return Option.some(Guarded({ marker: new Marker({ label: `guard ${count}` }), count }));
}

function showNumber(in name: String, in value: Option<i32>): void {
  match (in value) {
    some(number) => console.log(`${name} ${number}`);
    none => console.log(`${name} none`);
  }
}

function showSize(in name: String, in value: Option<usize>): void {
  match (in value) {
    some(number) => console.log(`${name} ${number}`);
    none => console.log(`${name} none`);
  }
}

function showText(in name: String, in value: Option<String>): void {
  match (in value) {
    some(text) => console.log(`${name} ${text}`);
    none => console.log(`${name} none`);
  }
}

function twice(value: Option<i32>): i32 {
  return match (value) {
    some(number) => number * 2;
    none => -1;
  };
}

function borrowedId(in receiver: Option<Session>): Option<i32> {
  return receiver?.userId;
}

function borrowedSummary(in owner: Dashboard): Option<String> {
  return owner.activeSession?.summary();
}

function load(in owner: Dashboard): Option<String> throws LoadError {
  return try owner.activeSession?.loadSummary();
}

function verify(in owner: Dashboard): void throws LoadError {
  try owner.activeSession?.check();
}

function showLoaded(in name: String, in outcome: Result<Option<String>, LoadError>): void {
  match (in outcome) {
    success(value) => match (in value) {
      some(text) => console.log(`${name} ok ${text}`);
      none => console.log(`${name} ok none`);
    }
    failure(error) => console.log(`${name} failed ${error.code}`);
  }
}

function showLoadedId(in name: String, in outcome: Result<Option<i32>, LoadError>): void {
  match (in outcome) {
    success(value) => match (in value) {
      some(number) => console.log(`${name} ok ${number}`);
      none => console.log(`${name} ok none`);
    }
    failure(error) => console.log(`${name} failed ${error.code}`);
  }
}

function showVerified(in name: String, in outcome: Result<void, LoadError>): void {
  match (in outcome) {
    success => console.log(`${name} ok`);
    failure(error) => console.log(`${name} failed ${error.code}`);
  }
}

function main(): i32 {
  const present = dashboard(42);
  const refused = dashboard(0);
  const empty = Dashboard();

  // Members and methods of a stored receiver.
  const userId = present.activeSession?.userId;
  showNumber("field", userId);
  const selection = present.activeSession?.selection();
  showNumber("flat method", selection);
  const summary = present.activeSession?.summary();
  showText("owned method", summary);
  const added = present.activeSession?.add(8);
  showNumber("argument", added);
  const label = "bound";
  const joined = present.activeSession?.join(label);
  showText("borrowed argument", joined);
  const joinedLiteral = present.activeSession?.join("literal");
  showText("literal argument", joinedLiteral);
  present.activeSession?.report();
  empty.activeSession?.report();

  // A stored value with cleanup is borrowed as a view of its owner.
  const displayName = present.activeSession?.displayName;
  match (in displayName) {
    some(name) => console.log(`view field ${name}`);
    none => console.log("view field none");
  }
  const screen = present.activeSession?.screen;
  match (in screen) {
    some(display) => console.log(`view struct ${display.name} ${display.scale}`);
    none => console.log("view struct none");
  }
  const shown = present.activeSession?.shown();
  match (in shown) {
    some(display) => console.log(`view method ${display.name}`);
    none => console.log("view method none");
  }
  const tags = present.activeSession?.tags;
  match (in tags) {
    some(list) => console.log(`view array ${list.length}`);
    none => console.log("view array none");
  }

  // Each `?.` is its own access: a chain reads through the Option before it.
  const scale = present.activeSession?.screen?.scale;
  showNumber("chain through a view", scale);
  const made = present.activeSession?.display()?.scale;
  showNumber("chain through a result", made);
  const nameBytes = present.activeSession?.displayName?.byteLength;
  showSize("chain to a String property", nameBytes);
  const tagCount = present.activeSession?.tags?.length;
  showSize("chain to an Array length", tagCount);

  // An absent receiver gives none and runs nothing.
  const noId = empty.activeSession?.userId;
  showNumber("absent field", noId);
  const noSummary = empty.activeSession?.summary();
  showText("absent method", noSummary);
  const noName = empty.activeSession?.displayName;
  match (in noName) {
    some(name) => console.log(`absent view ${name}`);
    none => console.log("absent view none");
  }
  const noScale = empty.activeSession?.display()?.scale;
  showNumber("absent chain", noScale);

  // String, class, and generic receivers.
  const text = Option<String>.some("zeta");
  const noText = Option<String>.none;
  const byteLength = text?.byteLength;
  showSize("String property", byteLength);
  const byte = text?.byteAt(1);
  match (in byte) {
    some(value) => console.log(`String method ${value}`);
    none => console.log("String method none");
  }
  const prefix = text?.copyBytes(0, 2);
  showText("String copy", prefix);
  const noLength = noText?.byteLength;
  showSize("absent String", noLength);
  const account = Option<Account>.some(new Account({ id: 3, label: "c" }));
  const accountId = account?.id;
  showNumber("class field", accountId);
  const described = account?.describe();
  showText("class method", described);
  const accountNumber = account?.number();
  showNumber("class scalar method", accountNumber);
  const box = Option<Box<i32>>.some(Box<i32>({ value: 5 }));
  const boxed = box?.get();
  showNumber("generic method", boxed);
  const boxValue = box?.value;
  showNumber("generic field", boxValue);

  // Borrowed receivers, and a receiver that is a field of `this`.
  const borrowed = borrowedId(present.activeSession);
  showNumber("borrowed receiver", borrowed);
  const borrowedText = borrowedSummary(present);
  showText("borrowed owner", borrowedText);
  const ownId = present.userId();
  showNumber("this field", ownId);
  const ownSummary = empty.summary();
  showText("absent this field", ownSummary);

  // A receiver the expression makes is destroyed once the access is done.
  const pickedId = pick(5)?.userId;
  showNumber("made field", pickedId);
  const pickedSummary = pick(6)?.summary();
  showText("made method", pickedSummary);
  const pickedSelection = pick(7)?.selection();
  showNumber("made flat method", pickedSelection);
  const pickedNone = pick(0)?.summary();
  showText("made absent", pickedNone);
  pick(8)?.report();
  pick(0)?.report();
  const total = guarded(4)?.total();
  showNumber("guarded total", total);
  const guardedName = guarded(5)?.name();
  showText("guarded name", guardedName);
  const guardedNone = guarded(0)?.total();
  showNumber("guarded absent", guardedNone);

  // Inside larger expressions.
  const doubled = twice(present.activeSession?.userId);
  const missing = twice(empty.activeSession?.add(1));
  console.log(`nested ${doubled} ${missing}`);
  let round = 0;
  while (round < 2) {
    const got = round == 0 ? present.activeSession?.add(round) : empty.activeSession?.add(round);
    showNumber("conditional", got);
    round = round + 1;
  }
  const inner = present.activeSession?.add(twice(present.activeSession?.selection()));
  showNumber("nested argument", inner);
  if (twice(present.activeSession?.userId) > 3) { console.log("condition taken"); }
  let waited = 0;
  while (twice(empty.activeSession?.add(waited)) < 0 && waited < 2) { waited = waited + 1; }
  console.log(`loop condition ${waited}`);
  match (present.activeSession?.summary()) {
    some(matched) => console.log(`matched ${matched}`);
    none => console.log("matched none");
  }
  const wrapped = Wrapper({ id: present.activeSession?.userId, label: present.activeSession?.summary() });
  showNumber("literal field", wrapped.id);
  showText("literal field", wrapped.label);
  const read = (): Option<i32> => present.activeSession?.add(1);
  const closed = read();
  showNumber("closure", closed);
  present.activeSession?.userId;

  // A receiver that is a match arm's payload, an Array element, or a Map.
  const outer = Option<Dashboard>.some(dashboard(7));
  match (in outer) {
    some(held) => {
      const heldId = held.activeSession?.userId;
      showNumber("arm payload", heldId);
      const heldSummary = held.activeSession?.summary();
      showText("arm payload", heldSummary);
    }
    none => console.log("arm payload none");
  }
  let sessions = Array<Option<Session>>();
  const first = Option<Session>.some(session(3, "Eve"));
  const second = Option<Session>.none;
  sessions.push(first);
  sessions.push(second);
  let index: usize = 0;
  while (index < sessions.length) {
    const elementId = sessions[index]?.userId;
    showNumber("element", elementId);
    const elementName = sessions[index]?.displayName;
    match (in elementName) {
      some(name) => console.log(`element ${name}`);
      none => console.log("element none");
    }
    index = index + 1;
  }
  let table = Map<String, i32>();
  table.set("k", 3);
  const held = Option<Map<String, i32>>.some(move table);
  const has = held?.has("k");
  match (in has) {
    some(flag) => console.log(`map has ${flag}`);
    none => console.log("map none");
  }
  const size = held?.length;
  showSize("map length", size);

  // A method that throws keeps its error; absence is a successful none.
  const loaded = attempt load(present);
  showLoaded("try", loaded);
  const loadRefused = attempt load(refused);
  showLoaded("try", loadRefused);
  const loadEmpty = attempt load(empty);
  showLoaded("try", loadEmpty);
  const direct = attempt present.activeSession?.loadId();
  showLoadedId("attempt", direct);
  const directRefused = attempt refused.activeSession?.loadId();
  showLoadedId("attempt", directRefused);
  const directEmpty = attempt empty.activeSession?.loadId();
  showLoadedId("attempt", directEmpty);
  const verified = attempt verify(present);
  showVerified("void", verified);
  const verifyRefused = attempt verify(refused);
  showVerified("void", verifyRefused);
  const verifyEmpty = attempt verify(empty);
  showVerified("void", verifyEmpty);
  return 0;
}
