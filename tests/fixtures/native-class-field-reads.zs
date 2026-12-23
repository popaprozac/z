import console from "std/console";

class Inner {
  n: i32;
}

class Box {
  n: i32;
  inner: Inner;
}

class Holder {
  box: Box;
  maybe: Option<Box>;
  title: String;
  count: i32;
}

class Cell<T> {
  value: T;
}

class Counter {
  calls: i32;
}

function make(c: Counter, count: i32): Holder {
  c.calls = c.calls + 1;
  return new Holder({
    box: new Box({ n: count, inner: new Inner({ n: 7 }) }),
    maybe: Option.some(new Box({ n: 2, inner: new Inner({ n: 8 }) })),
    title: `t${count}`,
    count,
  });
}

function size(in text: String): usize {
  return text.byteLength;
}

function returned(c: Counter): i32 {
  return make(c, 2).box.n;
}

function shared(c: Counter): Box {
  return make(c, 3).box;
}

function main(): i32 {
  const c = new Counter({ calls: 0 });
  // A member of a class a call or `new` made: the class lives to the end
  // of the statement, so its members read as a named binding's do.
  const box = make(c, 1).box;
  const n = make(c, 1).box.inner.n;
  const count = make(c, 4).count;
  const title = copy make(c, 5).title;
  const maybe = make(c, 1).maybe;
  const made = new Holder({ box: box, maybe: Option<Box>.none, title: "e", count: 6 }).box;
  const inside = match (in maybe) {
    some(inner) => inner.n;
    none => 0;
  };
  console.log(`member ${box.n} ${n} ${count} ${title} ${inside} ${made == box} ${returned(c)} ${shared(c).n}`);
  console.log(make(c, 6).title);
  console.log(`borrowed ${make(c, 7).title} ${size(make(c, 8).title)} ${make(c, 9).box.n}`);

  // The class is made again each time a condition runs, and not at all
  // when `&&` or `?:` skips it.
  const before = c.calls;
  let i = 0;
  while (make(c, i).count < 3) {
    i = i + 1;
  }
  const ready = false;
  const skipped = ready && make(c, 1).count > 0;
  const picked = ready ? make(c, 1).count : 0;
  console.log(`conditions ${i} ${c.calls - before} ${skipped} ${picked}`);

  // Destructuring a class reads each field as `source.field` does; `copy`
  // copies the owned ones. The source stays usable.
  const holder = make(c, 10);
  const { box: alias, count: counted } = holder;
  console.log(`named ${alias == holder.box} ${counted} ${holder.title}`);
  const { box: fresh, maybe: option } = make(c, 11);
  const freshInside = match (in option) {
    some(inner) => inner.n;
    none => 0;
  };
  console.log(`temporary ${fresh.n} ${freshInside}`);
  const { title: copied, box: alsoShared } = copy holder;
  console.log(`copy ${copied} ${alsoShared == holder.box} ${holder.title}`);
  let { count: changing } = make(c, 12);
  changing = changing + 1;
  const { title: madeTitle } = copy make(c, 13);
  const { value } = new Cell<i32>({ value: 3 });
  console.log(`more ${changing} ${madeTitle} ${value}`);
  return 0;
}
