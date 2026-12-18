import console from "std/console";
import { Map } from "std/collections";

// `??` gives the left side's payload, or its fallback when there is none.
// A stored payload with cleanup is lent as a view tied to its owner; one a
// call made is taken, and its fallback is owned too. The fallback runs only
// when the left side is absent.

struct Account {
  label: String;
  nickname: Option<String>;
}

struct Session {
  account?: Account;
  port: Option<u16>;
}

function made(present: boolean): Option<String> {
  if (present) return Option.some(`made ${present}`);
  return Option<String>.none;
}

function loud(in text: String): String {
  console.log(`fallback ran for ${text}`);
  return `${text}!`;
}

function loudPort(): u16 {
  console.log("fallback port ran");
  return 1;
}

function load(present: boolean): Option<String> throws String {
  if (present) return Option.some(`loaded ${present}`);
  return Option<String>.none;
}

// A `try` result is taken too, not destroyed after its payload leaves.
function loaded(present: boolean): String throws String {
  return (try load(present)) ?? "unloaded";
}

function main(): i32 {
  // Scalars are plain values.
  const unset: Option<u16> = Option.none;
  const set: Option<u16> = Option.some(3000);
  console.log(`port ${unset ?? 8080} ${set ?? 8080}`);
  const port: u16 = set ?? loudPort();
  console.log(`kept ${port}`);
  // A lookup's view of a scalar gives the value it looks at.
  let ports = Map<i32, u16>();
  ports.set(1, 443);
  console.log(`lookup ${ports.get(1) ?? 80} ${ports.get(2) ?? 80}`);

  // A stored String is lent: the result views `nick`, or the literal.
  const nick: Option<String> = Option.some("ada");
  const absent: Option<String> = Option<String>.none;
  const shown = nick ?? "anon";
  const hidden = absent ?? "anon";
  console.log(`nick ${shown} ${hidden} ${shown.byteLength}`);
  const spare = "spare";
  console.log(`stored ${absent ?? spare}`);

  // A payload a call made is taken; its fallback runs only when needed.
  const owned = made(false) ?? loud("owned");
  const kept = made(true) ?? loud("unused");
  console.log(`${owned} ${kept}`);
  const backup = `${spare} part`;
  const took = made(false) ?? backup;
  console.log(`took ${took}`);
  const tried = match (attempt loaded(true)) { success(text) => text; failure(error) => error; };
  const untried = match (attempt loaded(false)) { success(text) => text; failure(error) => error; };
  console.log(`tried ${tried} ${untried}`);

  // Right-associative: the first payload present, else the last fallback.
  const second: Option<String> = Option.some("second");
  console.log(`chain ${absent ?? second ?? "last"} ${absent ?? absent ?? "last"}`);
  const deep: Option<u16> = Option.none;
  console.log(`numbers ${deep ?? unset ?? set ?? 1}`);

  // `?.` then `??`: a view of the member, or the fallback.
  const session = Session({
    account: Account({ label: "main", nickname: Option.some("acct") }),
    port: Option.some(7),
  });
  const empty = Session({ port: Option.none });
  console.log(`label ${session.account?.label ?? "none"} ${empty.account?.label ?? "none"}`);
  console.log(`nickname ${session.account?.nickname ?? "anon"} ${empty.account?.nickname ?? "anon"}`);
  console.log(`session port ${session.port ?? 80} ${empty.port ?? 80}`);

  // A stored struct with cleanup is lent too.
  const guest = Account({ label: "guest", nickname: Option<String>.none });
  const chosen = session.account ?? guest;
  const fallen = empty.account ?? guest;
  console.log(`account ${chosen.label} ${fallen.label} ${fallen.nickname ?? "unnamed"}`);
  return 0;
}
