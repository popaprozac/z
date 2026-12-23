// A loop steps a stored iterator where it is stored: a local, a field, `this`,
// a captured value, or whatever the place holds once the body replaced it.
import console from "std/console";
import { Generator, Iterator } from "std/iteration";

struct Count implements Iterator<i32> {
  left: i32;

  function next(inout this): Option<i32> {
    if (this.left == 0) return Option.none;
    this.left = this.left - 1;
    return Option.some(this.left);
  }

  function drain(inout this): i32 {
    let total = 0;
    for (const value of inout this) {
      total = total + value;
    }
    return total;
  }
}

class Names implements Iterator<String> {
  left: i32;
  tag: String;

  function next(inout this): Option<String> {
    if (this.left == 0) return Option.none;
    this.left = this.left - 1;
    return Option.some(`${this.tag}${this.left}`);
  }
}

class Holder {
  count: Count;
  names: Names;
  words: Generator<String>;
}

function words(tag: String): Generator<String> {
  let index = 0;
  while (index < 3) {
    index = index + 1;
    yield `${tag} ${index}`;
  }
}

function hold(tag: String): Holder {
  return new Holder({
    count: Count({ left: 3 }),
    names: new Names({ left: 3, tag: copy tag }),
    words: words(tag),
  });
}

function main(): i32 {
  let steps = Count({ left: 4 });
  const total = steps.drain();
  console.log(`this ${total} left ${steps.left}`);

  // A captured iterator keeps its position between calls.
  let counted = Count({ left: 3 });
  let count = move (): void => {
    for (const value of inout counted) {
      console.log(`captured ${value}`);
      break;
    }
  };
  count();
  count();
  let spoken = words("said");
  let speak = move (): void => {
    for (const word of spoken) {
      console.log(word);
      break;
    }
  };
  speak();
  speak();

  // The body replaces what holds the iterator, which frees the old one.
  let holder = hold("a");
  let seen = 0;
  for (const value of inout holder.count) {
    seen = seen + 1;
    if (seen == 2) { holder = hold("b"); }
  }
  console.log(`count ${seen}`);
  seen = 0;
  for (const name of inout holder.names) {
    console.log(name);
    seen = seen + 1;
    if (seen == 2) { holder = hold("c"); }
  }
  seen = 0;
  for (const word of holder.words) {
    console.log(word);
    seen = seen + 1;
    if (seen == 2) { holder = hold("d"); }
  }
  let names = new Names({ left: 2, tag: "first" });
  for (const name of inout names) {
    console.log(name);
    if (name == "first1") { names = new Names({ left: 1, tag: "second" }); }
  }
  return 0;
}
