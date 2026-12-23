import console from "std/console";
import { Channel, Sender } from "std/channel";
import { Map } from "std/collections";

// `??` gives the left side's payload, or its fallback when there is none.
// A stored payload with cleanup is lent as a view tied to its owner; one a
// call made is taken, and its fallback is owned too. A shared identity is
// shared as a plain read shares it. The fallback runs only when the left side
// is absent.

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

// A class is shared: a stored payload or fallback is retained, one a call
// made is taken, and the result is an ordinary reference that outlives its
// source. Each Badge says when it is released.
class Badge {
  text: String;
  constructor(text: String) { this.text = text; }
  deinit { console.log(`released ${this.text}`); }
}

struct Panel {
  badge?: Badge;
}

struct Card {
  badge: Badge;
}

struct Options {
  onClick?: () => void;
  watcher?: Weak<Badge>;
  sink?: Sender<i32>;
}

function issued(present: boolean): Option<Badge> {
  if (present) return Option.some(new Badge("issued"));
  return Option<Badge>.none;
}

function spareBadge(in text: String): Badge {
  console.log(`fallback ran for ${text}`);
  return new Badge(copy text);
}

// The result is stored and returned after the panel it came from is gone.
function card(): Card {
  const panel = Panel({ badge: Option.some(new Badge("carded")) });
  const unused = new Badge("unused");
  return Card({ badge: panel.badge ?? unused });
}

function noop(): void {
  console.log("noop");
}

function shared(): void {
  const panel = Panel({ badge: Option.some(new Badge("pinned")) });
  const bare = Panel({});
  const fallback = new Badge("fallback");
  const pinned = panel.badge ?? fallback;
  const fell = bare.badge ?? fallback;
  console.log(`badge ${pinned.text} ${fell.text}`);
  // A local stays usable after `??` shares its payload.
  const local: Option<Badge> = Option.some(new Badge("local"));
  const first = local ?? spareBadge("local");
  const second = local ?? fallback;
  console.log(`local ${first.text} ${second.text}`);
  const kept = issued(true) ?? spareBadge("unused");
  const fresh = issued(false) ?? spareBadge("fresh");
  console.log(`issued ${kept.text} ${fresh.text}`);
  const chained = bare.badge ?? issued(false) ?? panel.badge ?? fallback;
  console.log(`chain ${chained.text}`);
  const carded = card();
  console.log(`card ${carded.badge.text}`);

  // A function value, a Weak, and a sending endpoint are shared the same way.
  const clicking = Options({ onClick: Option.some(move (): void => console.log("clicked")) });
  const quiet = Options({});
  const click = clicking.onClick ?? noop;
  const silent = quiet.onClick ?? noop;
  click();
  silent();
  const watching = Options({ watcher: Option.some(weak fallback) });
  const watch = watching.watcher ?? weak pinned;
  const unwatched = quiet.watcher ?? weak pinned;
  match (attempt watch.upgrade()) {
    success(badge) => console.log(`watch ${badge.text}`);
    failure(_) => console.log("watch gone");
  }
  match (attempt unwatched.upgrade()) {
    success(badge) => console.log(`unwatched ${badge.text}`);
    failure(_) => console.log("unwatched gone");
  }
  const { sender, receiver } = Channel<i32>.bounded(2);
  const piped = Options({ sink: Option.some(sender) });
  const sink = piped.sink ?? sender;
  const spareSink = quiet.sink ?? sender;
  const syncSink = sink.sync();
  const spareSyncSink = spareSink.sync();
  const sent = attempt syncSink.send(1);
  const spareSent = attempt spareSyncSink.send(2);
  const delivered = match (sent) { success => true; failure(_) => false; };
  const spareDelivered = match (spareSent) { success => true; failure(_) => false; };
  console.log(`sent ${delivered} ${spareDelivered}`);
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
  shared();
  return 0;
}
