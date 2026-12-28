import console from "std/console";
import native from "native-try-arguments.h";

// What a `try` gives a call is converted by its type, as any other argument is:
// a String that C takes as text, a struct or a class that becomes a trait value.

enum Bad { missing }

trait Shown { function show(): usize; }

struct Label implements Shown {
  name: String;

  function show(): usize { return this.name.byteLength; }
}

class Page implements Shown {
  title: String;

  function show(): usize { return this.title.byteLength; }

  function name(): String throws Bad { return `${this.title}!`; }

  deinit { console.log(`freed ${this.title}`); }
}

struct Box { shown: Shown; }

function word(n: i32): String throws Bad {
  if (n < 0) throw Bad.missing;
  return `a word that is long enough ${n}`;
}

function label(n: i32): Label throws Bad { return Label({ name: try word(n) }); }

function page(n: i32): Page throws Bad { return new Page({ title: try word(n) }); }

function same<T>(value: T): T throws Bad { return value; }

function shown(in value: Shown): usize { return value.show(); }

function owned(value: Shown): usize { return value.show(); }

function text(): void throws Bad {
  console.log(`text ${native.z_try_length(try word(1))}`);
  const both = native.z_try_both(try word(1), "ab");
  const other = native.z_try_both("ab", try word(22));
  const generic = native.z_try_length(try same<String>("given"));
  console.log(`both ${both} ${other} ${generic}`);
  const held = new Page({ title: "held" });
  const method = native.z_try_length(try held.name());
  const formatted = native.z_try_format("%s and %d", try word(1), try same<i32>(12));
  console.log(`format ${method} ${formatted}`);
  let n = 8;
  while (n < 12) {
    const length = native.z_try_length(try word(n));
    console.log(`loop ${length}`);
    n = n + 2;
  }
}

function traits(): void throws Bad {
  const lent = shown(try label(33));
  const given = owned(try page(4));
  const box = Box({ shown: try label(1) });
  console.log(`traits ${lent} ${given} ${box.shown.show()}`);
  let list = Array<Shown>();
  list.push(try label(1));
  list.push(try page(555));
  for (const value of list) {
    console.log(`listed ${value.show()}`);
  }
}

function thrown(): void throws Bad {
  const n = native.z_try_length(try word(-1));
  console.log(`not reached ${n}`);
}

async function later(n: i32): String throws Bad { return try word(n); }

async function waited(): void throws Bad {
  const length = native.z_try_length(try await later(1));
  const direct = native.z_try_length(try word(1));
  const lent = shown(try label(1));
  console.log(`waited ${length} ${direct} ${lent}`);
}

async function main(): i32 {
  match (attempt text()) { success => {} failure(_) => console.log("text failed"); }
  match (attempt traits()) { success => {} failure(_) => console.log("traits failed"); }
  match (attempt thrown()) { success => {} failure(_) => console.log("thrown"); }
  match (attempt await waited()) { success => {} failure(_) => console.log("waited failed"); }
  return 0;
}
