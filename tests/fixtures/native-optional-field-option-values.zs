import console from "std/console";

struct Box { width?: i32; }
struct Source { width: Option<i32>; }

function maybe(): Option<i32> {
  return Option.some(4);
}

function show(in box: Box): i32 {
  return match (box.width) { some(value) => value; none => -1; };
}

// An Option that is already built is stored as is, not wrapped again.
function fromParameter(value: Option<i32>): Box { return Box({ width: value }); }

function fromLocal(): Box {
  const held: Option<i32> = Option.some(2);
  return Box({ width: held });
}

function fromField(in source: Source): Box { return Box({ width: source.width }); }

function fromCall(): Box { return Box({ width: maybe() }); }

// A plain value is lifted into the Option.
function fromPlain(value: i32): Box { return Box({ width: value }); }

function main(): i32 {
  const a = fromParameter(Option.some(3));
  const b = fromLocal();
  const source = Source({ width: Option.some(5) });
  const c = fromField(source);
  const d = fromCall();
  const e = fromPlain(6);
  const f = Box({});
  const g = fromParameter(Option<i32>.none);
  console.log(`${show(a)} ${show(b)} ${show(c)} ${show(d)} ${show(e)} ${show(f)} ${show(g)}`);
  return 0;
}
