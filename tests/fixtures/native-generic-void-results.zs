import console from "std/console";

// A generic result instantiated as void: the body's result has no storage,
// and returning it runs it, then returns nothing.
function around<R>(label: String, body: () => R): R {
  console.log(`enter ${label}`);
  const result = body();
  console.log(`leave ${label}`);
  return result;
}

function direct<R>(body: () => R): R {
  return body();
}

class Scope {
  depth: i32;

  function within<R>(inout this, body: () => R): R {
    this.depth = this.depth + 1;
    const result = body();
    this.depth = this.depth - 1;
    return result;
  }
}

function note(): void {
  console.log("note");
}

// The same rule outside generic code.
function relay(): void {
  const done = note();
  return note();
}

function main(): i32 {
  around("void", (): void => console.log("void body"));
  const value = around("i32", (): i32 => 7);
  around<void>("explicit", (): void => {
    console.log("block body");
  });
  direct((): void => console.log("direct"));
  let region = new Scope({ depth: 0 });
  region.within((): void => console.log("within"));
  const kept = region.within((): String => "kept");
  relay();
  console.log(`value ${value} ${direct((): i32 => 8)} ${kept} ${region.depth}`);
  return 0;
}
