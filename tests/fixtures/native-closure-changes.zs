import console from "std/console";

// Closures that change the variables around them, called where the same change
// could be written.
trait Shape { function side(): i32; }
struct Square implements Shape { size: i32; function side(): i32 { return this.size; } }
struct Circle implements Shape { round: i32; function side(): i32 { return 0 - this.round; } }

class Basket {
  items: Array<String>;
  taken: i32;
  function clear(inout this): void { this.items = Array<String>(); }
  function each(in work: (in item: String) => void): void {
    for (const item of this.items) { work(item); }
  }
  // The closure changes one field while nothing reads the object.
  function take(inout this): i32 {
    const note = (): void => { this.taken = this.taken + 1; };
    note();
    note();
    return this.taken;
  }
}

function text(number: i32): String { return `item ${number}`; }
function run(in work: () => void): void { work(); }
function twice(in work: () => void): void { work(); work(); }
function each(in items: Array<String>, in work: (in item: String) => void): void {
  for (const item of items) { work(item); }
}
function with(inout items: Array<String>, in work: () => void): void { items.push("with"); work(); }
function replace(out shape: Shape): void { shape = Circle({ round: 9 }); }

function named(): void {
  let items = Array<String>(text(1), text(2));
  const reset = (): void => { items = Array<String>(); };
  const add = (): void => { items.push(text(items.length == 0 ? 7 : 8)); };
  items.push(text(3));
  add();
  for (const item of items) { console.log(`before ${item}`); }
  reset();
  add();
  const first = view items[0];
  console.log(`after ${items.length} ${first}`);
  reset();
}

function inline(): void {
  let items = Array<String>(text(1), text(2));
  let longest = "";
  let count = 0;
  each(items, (in item: String): void => { longest = copy item; count = count + 1; });
  run((): void => { items = Array<String>(copy longest); });
  each(items, (in item: String): void => { console.log(`kept ${item} ${count}`); });
  // This one only reads what the call may change.
  with(inout items, (): void => { console.log(`with ${items.length}`); });
}

// Another variable, and another field's owner, are free to change in a loop.
function apart(): void {
  let items = Array<String>(text(1), text(2));
  let other = Array<String>();
  let total = 0;
  const count = (): void => { total = total + 1; other.push("other"); };
  for (const item of items) { count(); run((): void => { count(); }); }
  console.log(`apart ${total} ${other.length}`);
  const own = move (): i32 => { total = total + 1; return total; };
  for (const item of items) { total = total + own(); }
  console.log(`own ${total}`);
}

// A check ends at the call, and can be made again.
function checks(): void {
  let shape: Shape = Square({ size: 3 });
  const change = (): void => { replace(out shape); };
  if (shape instanceof Square) {
    console.log(`square ${shape.size}`);
    change();
    console.log(`side ${shape.side()}`);
  }
  shape = Square({ size: 4 });
  if (shape instanceof Square) {
    console.log(`again ${shape.size}`);
    twice((): void => { change(); });
    if (shape instanceof Circle) console.log(`round ${shape.round}`);
  }
}

// A closure's own local may have the name of a variable that is in use.
function names(): void {
  const items = Array<String>(text(1));
  for (const item of items) {
    run((): void => {
      let items = Array<String>(text(5));
      const reset = (): void => { items = Array<String>(); };
      reset();
      console.log(`inner ${items.length} ${item}`);
    });
  }
}

function main(): i32 {
  named();
  inline();
  apart();
  checks();
  names();
  const basket = new Basket({ items: Array<String>(text(1)), taken: 0 });
  let seen = 0;
  basket.each((in item: String): void => { seen = seen + 1; });
  const empty = (): void => { basket.clear(); };
  console.log(`basket ${seen} ${basket.take()} ${basket.items.length}`);
  empty();
  console.log(`emptied ${basket.items.length}`);
  return 0;
}
