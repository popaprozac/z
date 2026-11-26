import console from "std/console";

// A stored Option field with cleanup, read through `?.`, lends its payload:
// the result is a flat Option<view U> tied to the receiver's owner. Nothing
// is copied, moved, or released by the read.

class Marker {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

struct Tagged {
  id: i32;
  marker: Marker;
}

enum Status {
  idle,
  busy String,
}

struct Account {
  id: i32;
  label: String;
  nickname: Option<String>;

  function describe(): String {
    return `${this.label}#${this.id}`;
  }
}

struct Session {
  userId: i32;
  nickname: Option<String>;
  account?: Account;
  tags: Option<Array<String>>;
  status: Option<Status>;
  tagged: Option<Tagged>;

}

struct Dashboard {
  activeSession: Option<Session>;

  function nicknameBytes(): usize {
    return match (in this.activeSession?.nickname) {
      some(name) => name.byteLength;
      none => 0;
    };
  }
}

function full(in tag: String): Session {
  let tags = Array<String>();
  tags.push("x");
  tags.push("yy");
  return Session({
    userId: 42,
    nickname: Option.some("ada"),
    account: Account({ id: 7, label: "main", nickname: Option.some("acct") }),
    tags: Option.some(tags),
    status: Option.some(Status.busy("compiling")),
    tagged: Option.some(Tagged({ id: 3, marker: new Marker({ label: copy tag }) })),
  });
}

function bare(): Session {
  return Session({
    userId: 1,
    nickname: Option<String>.none,
    tags: Option<Array<String>>.none,
    status: Option<Status>.none,
    tagged: Option<Tagged>.none,
  });
}

function showView(in name: String, in value: Option<view String>): void {
  match (in value) {
    some(text) => console.log(`${name} ${text}`);
    none => console.log(`${name} none`);
  }
}

function showSize(in name: String, in value: Option<usize>): void {
  match (in value) {
    some(number) => console.log(`${name} ${number}`);
    none => console.log(`${name} none`);
  }
}

function borrowed(in session: Option<Session>): void {
  const nickname = session?.nickname;
  showView("borrowed nickname", nickname);
  const label = session?.account?.label;
  showView("borrowed label", label);
}

function main(): i32 {
  const present = Option<Session>.some(full("present"));
  const empty = Option<Session>.some(bare());
  const absent = Option<Session>.none;

  // Strings.
  const nickname = present?.nickname;
  showView("nickname", nickname);
  const noNickname = empty?.nickname;
  showView("empty nickname", noNickname);
  const absentNickname = absent?.nickname;
  showView("absent nickname", absentNickname);
  const bytes = present?.nickname?.byteLength;
  showSize("nickname bytes", bytes);

  // Structs, and chains through the lent payload.
  const account = present?.account;
  match (in account) {
    some(found) => console.log(`account ${found.label}#${found.id}`);
    none => console.log("account none");
  }
  const label = present?.account?.label;
  showView("label", label);
  const inner = present?.account?.nickname;
  showView("account nickname", inner);
  const described = present?.account?.describe();
  match (in described) {
    some(text) => console.log(`described ${text}`);
    none => console.log("described none");
  }
  const noAccount = empty?.account?.label;
  showView("empty label", noAccount);

  // Collections.
  const tags = present?.tags;
  match (in tags) {
    some(found) => console.log(`tags ${found.length} ${found[1]}`);
    none => console.log("tags none");
  }
  const tagCount = present?.tags?.length;
  showSize("tag count", tagCount);
  const noTags = empty?.tags?.length;
  showSize("empty tag count", noTags);

  // Enums with payloads.
  const status = present?.status;
  match (in status) {
    some(found) => match (in found) {
      idle => console.log("status idle");
      busy(what) => console.log(`status busy ${what}`);
    }
    none => console.log("status none");
  }

  // A payload that owns a class reference is lent, not released.
  const tagged = present?.tagged;
  match (in tagged) {
    some(found) => console.log(`tagged ${found.id} ${found.marker.label}`);
    none => console.log("tagged none");
  }
  const taggedId = present?.tagged?.id;
  match (in taggedId) {
    some(id) => console.log(`tagged id ${id}`);
    none => console.log("tagged id none");
  }

  // Direct use, without a binding.
  match (in present?.nickname) {
    some(name) => console.log(`direct ${name}`);
    none => console.log("direct none");
  }

  // Borrowed, nested, and `this` receivers.
  borrowed(present);
  borrowed(absent);
  const dashboard = Dashboard({ activeSession: Option.some(full("dashboard")) });
  const nested = dashboard.activeSession?.account?.nickname;
  showView("nested", nested);
  console.log(`own nickname ${dashboard.nicknameBytes()}`);
  console.log("done");
  return 0;
}
