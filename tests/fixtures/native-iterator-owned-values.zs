import console from "std/console";
import { Iterator } from "std/iteration";

// `for (const value of inout iterator)` over a struct that implements
// Iterator<T>: the binding owns each value `next` gives, for one pass.

class Document {
  label: String;
  value: i32;

  deinit {
    console.log(`released ${this.label}`);
  }

  function read(): i32 { return this.value; }
}

struct Failure {
  code: i32;
}

struct Names implements Iterator<String> {
  left: i32;

  function next(inout this): Option<String> {
    if (this.left == 0) { return Option.none; }
    this.left = this.left - 1;
    return Option.some(`name ${this.left}`);
  }
}

struct Documents implements Iterator<Document> {
  prefix: String;
  left: i32;

  function next(inout this): Option<Document> {
    if (this.left == 0) { return Option.none; }
    this.left = this.left - 1;
    return Option.some(new Document({ label: `${this.prefix}${this.left}`, value: this.left + 1 }));
  }
}

function keep(document: Document): i32 {
  console.log(`kept ${document.label}`);
  return document.value;
}

function check(in document: Document): i32 throws Failure {
  if (document.value == 2) { throw Failure({ code: 7 }); }
  return document.value;
}

function checked(): i32 throws Failure {
  let total = 0;
  let stream = Documents({ prefix: "t", left: 3 });
  for (const document of inout stream) {
    total = total + try check(document);
  }
  return total;
}

function firstUnder(limit: i32): i32 {
  let stream = Documents({ prefix: "r", left: 3 });
  for (const document of inout stream) {
    if (document.read() < limit) return document.read();
  }
  return -1;
}

function main(): i32 {
  // A temporary iterator that owns nothing, giving owned values.
  let bytes: usize = 0;
  for (const name of Names({ left: 2 })) {
    console.log(name);
    bytes = bytes + name.byteLength;
  }
  console.log(`bytes ${bytes}`);

  // Every pass releases its value; so do continue and break.
  let all = Documents({ prefix: "a", left: 4 });
  for (const document of inout all) {
    if (document.read() == 3) { console.log("skip"); continue; }
    if (document.read() == 1) { console.log("stop"); break; }
    console.log(`read ${document.label}`);
  }

  // A moved value is not released by the loop.
  let moved = Documents({ prefix: "m", left: 3 });
  let kept = 0;
  for (const document of inout moved) {
    if (document.read() == 2) {
      kept = kept + keep(document);
    } else {
      console.log(`left ${document.label}`);
    }
  }
  console.log(`kept ${kept}`);

  const under = firstUnder(3);
  console.log(`first under ${under}`);
  const outcome = attempt checked();
  match (in outcome) {
    success(value) => console.log(`checked ${value}`);
    failure(error) => console.log(`failed ${error.code}`);
  }
  console.log("done");
  return 0;
}
