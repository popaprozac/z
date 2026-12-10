import console from "std/console";

// A match value as, or in, a synchronous closure's expression body runs in the
// statement that body lowers as: `return <body>;`, or the body itself when it
// is void. Stage 0 runs a match only as the direct value of a statement.

class Source {
  ready: boolean;

  function get(): String throws String {
    if (!this.ready) throw "not ready";
    return "value";
  }
}

enum Kind {
  plain,
  sized i32,
}

struct Label {
  read: () => String;
}

function check(n: i32): i32 throws String {
  if (n < 0) throw "negative";
  return n * 2;
}

function main(): i32 {
  const source = new Source({ ready: true });
  // A ready view read in one expression.
  const read = move (): String => match (attempt source.get()) {
    success(value) => value;
    failure(_) => "fallback";
  };
  const text = read();
  console.log(text);

  // The same read as a prop a builder closure makes: the outer closure
  // forwards what the match body captures.
  const waiting = new Source({ ready: false });
  const build = move (): Label => Label({ read: move (): String => match (attempt waiting.get()) {
    success(value) => value;
    failure(reason) => `waiting: ${reason}`;
  } });
  const built = build();
  const readLabel = built.read;
  const labelRead = readLabel();
  console.log(labelRead);

  // Parameters, payload arms, and a block arm.
  const size = (kind: Kind): i32 => match (kind) {
    plain => 0;
    sized(n) => {
      const doubled = n * 2;
      select doubled;
    }
  };
  console.log(`${size(Kind.plain)} ${size(Kind.sized(4))}`);

  // A match inside a larger body, on a captured value.
  const state = Kind.sized(2);
  const label = (): String => `state ${match (state) {
    plain => "plain";
    sized(n) => `sized ${n}`;
  }}`;
  const labelText = label();
  console.log(labelText);

  // A throwing closure whose arm propagates.
  const checked = (kind: Kind): i32 throws String => match (kind) {
    plain => 1;
    sized(n) => try check(n);
  };
  const good = match (attempt checked(Kind.sized(6))) {
    success(value) => value;
    failure(_) => -1;
  };
  const bad = match (attempt checked(Kind.sized(-1))) {
    success(value) => value;
    failure(_) => -1;
  };
  console.log(`${good} ${bad}`);

  // An Option match returning an owned String.
  const name: Option<String> = Option.some("named");
  const show = (): String => match (in name) {
    some(value) => copy value;
    none => "nobody";
  };
  const shown = show();
  console.log(shown);

  // A void body is a match statement.
  const announce = (kind: Kind): void => match (kind) {
    plain => console.log("announce plain");
    sized(n) => console.log(`announce ${n}`);
  };
  announce(Kind.plain);
  announce(Kind.sized(5));

  // So is a void body that may throw.
  const require = (kind: Kind): void throws String => match (kind) {
    plain => console.log("require plain");
    sized(n) => console.log(`require ${try check(n)}`);
  };
  match (attempt require(Kind.sized(3))) {
    success => {}
    failure(reason) => console.log(reason);
  }
  match (attempt require(Kind.sized(-3))) {
    success => {}
    failure(reason) => console.log(reason);
  }
  return 0;
}
