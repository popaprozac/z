import console from "std/console";

class Box {
  n: i32;
}

struct Holder {
  box: Box;
  label: String;
}

struct Watched {
  box: Option<Box>;
  watch: Weak<Box>;
  read: () => i32;
}

// `copy` of a shared value is a new reference to the same object.
function dup<T>(value: T): T {
  return copy value;
}

function dupIn<T>(in value: T): T {
  return copy value;
}

class Keep<T> {
  value: T;

  function take(): T {
    return copy this.value;
  }
}

function alive(in watch: Weak<Box>): boolean {
  return match (attempt watch.upgrade()) {
    success(_) => true;
    failure(_) => false;
  };
}

function main(): i32 {
  const box = new Box({ n: 1 });
  const same = dup(box);
  const copied = copy box;
  console.log(`class ${same == box} ${copied == box} ${same.n}`);

  const holder = Holder({ box: new Box({ n: 2 }), label: "held" });
  const held = dupIn(holder);
  console.log(`struct ${held.box == holder.box} ${held.label}`);

  const keep = new Keep<Holder>({ value: copy holder });
  const taken = keep.take();
  console.log(`generic ${taken.box == holder.box} ${taken.label}`);

  const spread = Holder({ copy ...holder, label: "spread" });
  console.log(`spread ${spread.box == holder.box} ${spread.label}`);

  const source = new Box({ n: 3 });
  const watched = Watched({
    box: Option.some(copy source),
    watch: weak source,
    read: (): i32 => 9,
  });
  const twin = copy watched;
  const shared = match (in twin.box) {
    some(inner) => inner == source;
    none => false;
  };
  console.log(`shared ${shared} ${alive(twin.watch)} ${twin.read()}`);

  // An Array of class references copies each reference, not each object.
  const boxes = Array<Box>(new Box({ n: 4 }), copy source);
  const list = dupIn(boxes);
  const listKeep = new Keep<Array<Box>>({ value: copy boxes });
  const listTaken = listKeep.take();
  console.log(`array ${list.length} ${list[1] == source} ${listTaken[0] == boxes[0]}`);
  return 0;
}
