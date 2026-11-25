import console from "std/console";

// Optional chaining inside async functions: the receiver may be a local the
// frame holds across an await, and a call through `?.` may throw.

struct LoadError {
  code: i32;
}

struct Session {
  userId: i32;
  displayName: String;

  function summary(): String {
    return `${this.displayName} (#${this.userId})`;
  }

  function add(extra: i32): i32 {
    return this.userId + extra;
  }

  function load(): String throws LoadError {
    if (this.userId <= 0) { throw LoadError({ code: 404 }); }
    return this.summary();
  }
}

struct Dashboard {
  activeSession?: Session;
}

async function next(value: i32): i32 {
  return value + 1;
}

async function pick(id: i32): Option<Session> {
  const userId = await next(id);
  if (id == 0) { return Option.none; }
  return Option.some(Session({ userId, displayName: "Pat" }));
}

async function load(in owner: Dashboard): Option<String> throws LoadError {
  const step = await next(1);
  console.log(`step ${step}`);
  return try owner.activeSession?.load();
}

function showLoaded(in outcome: Result<Option<String>, LoadError>): void {
  match (in outcome) {
    success(value) => match (in value) {
      some(text) => console.log(`loaded ${text}`);
      none => console.log("loaded none");
    }
    failure(error) => console.log(`failed ${error.code}`);
  }
}

async function main(): i32 {
  const present = Dashboard({ activeSession: Session({ userId: 42, displayName: "Ada" }) });
  const refused = Dashboard({ activeSession: Session({ userId: 0, displayName: "Nobody" }) });
  const empty = Dashboard();

  const before = present.activeSession?.summary();
  const bump = await next(1);
  const after = present.activeSession?.add(bump);
  const gone = empty.activeSession?.summary();
  match (in before) {
    some(text) => console.log(`before ${text}`);
    none => console.log("before none");
  }
  match (in after) {
    some(number) => console.log(`after ${number}`);
    none => console.log("after none");
  }
  match (in gone) {
    some(text) => console.log(`gone ${text}`);
    none => console.log("gone none");
  }

  // A receiver the frame holds, read after another await.
  const picked = await pick(5);
  const nine = await next(8);
  const name = picked?.displayName;
  match (in name) {
    some(text) => console.log(`picked ${text}`);
    none => console.log("picked none");
  }
  const sum = picked?.add(nine);
  match (in sum) {
    some(number) => console.log(`sum ${number}`);
    none => console.log("sum none");
  }
  const nobody = await pick(0);
  const nobodySum = nobody?.add(nine);
  match (in nobodySum) {
    some(number) => console.log(`nobody ${number}`);
    none => console.log("nobody none");
  }

  const loaded = attempt await load(present);
  showLoaded(loaded);
  const loadRefused = attempt await load(refused);
  showLoaded(loadRefused);
  const loadEmpty = attempt await load(empty);
  showLoaded(loadEmpty);
  return 0;
}
