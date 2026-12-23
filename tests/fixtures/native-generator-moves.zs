// A generator is moved, never copied: passing, storing, or returning one gives
// it away. A loop and `next` only step it, so a function that borrows one and a
// closure that can run again both leave it with its owner.
import console from "std/console";
import { Generator } from "std/iteration";

struct Source {
  words: Generator<String>;
}

function words(tag: String, count: i32): Generator<String> {
  let index = 0;
  while (index < count) {
    index = index + 1;
    yield `${tag} ${index}`;
  }
}

function drain(source: Generator<String>): void {
  for (const word of source) {
    console.log(word);
  }
}

function pass(source: Generator<String>): Generator<String> {
  return source;
}

function peek(in source: Generator<String>): void {
  match (source.next()) {
    some(word) => console.log(word);
    none => console.log("no more");
  }
}

function twice(in work: () => void): void {
  work();
  work();
}

function main(): i32 {
  drain(words("temporary", 1));
  const given = words("given", 2);
  drain(given);
  const named = words("named", 1);
  drain(move named);

  const first = words("renamed", 2);
  const second = first;
  for (const word of second) {
    console.log(word);
    break;
  }
  drain(second);

  const source = Source({ words: words("held", 2) });
  for (const word of source.words) {
    console.log(word);
  }
  drain(pass(words("returned", 2)));

  // Never stepped, and freed all the same.
  const unused = words("unused", 1);

  const captured = words("captured", 2);
  const step: () => void = move (): void => {
    match (captured.next()) {
      some(word) => console.log(word);
      none => console.log("captured none");
    }
  };
  step();
  step();
  step();

  const borrowed = words("borrowed", 3);
  peek(borrowed);
  twice((): void => {
    for (const word of borrowed) {
      console.log(word);
      break;
    }
  });
  peek(borrowed);
  return 0;
}
