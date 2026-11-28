import console from "std/console";
import { Generator } from "std/iteration";

// `for (const value of generator)` gives each yielded value to the loop
// binding, which owns it for one pass: it is released when the pass ends,
// however the pass ends, unless the body moved it away.

class Document {
  label: String;
  value: i32;

  deinit {
    console.log(`released ${this.label}`);
  }

  function read(): i32 { return this.value; }
  function close(inout this): void { this.value = 0; }
}

struct Page {
  title: String;
  document: Document;
}

function documents(prefix: String, count: i32): Generator<Document> {
  let index = 0;
  while (index < count) {
    yield new Document({ label: `${prefix}${index}`, value: index + 1 });
    index = index + 1;
  }
}

function names(count: i32): Generator<String> {
  let index = 0;
  while (index < count) {
    yield `name ${index}`;
    index = index + 1;
  }
}

function pages(count: i32): Generator<Page> {
  let index = 0;
  while (index < count) {
    yield Page({ title: `page ${index}`, document: new Document({ label: `paged${index}`, value: index }) });
    index = index + 1;
  }
}

function keep(document: Document): i32 {
  console.log(`kept ${document.label}`);
  return document.value;
}

struct Failure {
  code: i32;
}

function firstOver(limit: i32): i32 {
  const stream = documents("r", 4);
  for (const document of stream) {
    if (document.read() > limit) return document.read();
  }
  return -1;
}

// A generator the loop made is destroyed when the loop is left early.
function firstMade(limit: i32): i32 {
  for (const document of documents("x", 3)) {
    if (document.read() == limit) return document.read();
  }
  return 0;
}

function check(in document: Document): i32 throws Failure {
  if (document.value == 2) { throw Failure({ code: 7 }); }
  return document.value;
}

function checked(): i32 throws Failure {
  let total = 0;
  for (const document of documents("t", 3)) {
    total = total + try check(document);
  }
  return total;
}

// A loop value: `select` leaves the loop and releases the pass's value.
function pick(limit: i32): i32 {
  const stream = documents("v", 3);
  const found = for (const document of stream) {
    const spare = new Document({ label: `spare ${document.label}`, value: 0 });
    if (document.read() == limit) { select document.read() * 10; }
  } else {
    select -1;
  };
  return found;
}

function main(): i32 {
  // Every pass releases its value.
  let total = 0;
  const all = documents("a", 3);
  for (const document of all) {
    total = total + document.read();
    console.log(`read ${document.label}`);
  }
  console.log(`total ${total}`);

  // A fresh generator belongs to the loop.
  for (const document of documents("f", 2)) {
    console.log(`fresh ${document.label}`);
  }

  // Leaving a pass early releases the value first.
  const some = documents("b", 4);
  for (const document of some) {
    if (document.read() == 2) { console.log("skip"); continue; }
    if (document.read() == 3) { console.log("stop"); break; }
    console.log(`seen ${document.label}`);
  }
  const over = firstOver(1);
  console.log(`first over ${over}`);

  // A moved value is not released by the loop.
  const moved = documents("m", 3);
  let kept = 0;
  for (const document of moved) {
    if (document.read() == 2) {
      kept = kept + keep(document);
    } else {
      console.log(`left ${document.label}`);
    }
  }
  console.log(`kept ${kept}`);

  // Strings and structs that own values.
  const labels = names(2);
  for (const name of labels) { console.log(name); }
  const book = pages(2);
  for (const page of book) {
    console.log(`${page.title} ${page.document.label}`);
  }

  // Mutation through the binding, and nested loops.
  const outer = documents("o", 2);
  for (const document of outer) {
    document.close();
    const inner = names(document.read() + 1);
    for (const name of inner) {
      console.log(`${document.label} ${name}`);
    }
  }
  const made = firstMade(2);
  console.log(`first made ${made}`);
  const outcome = attempt checked();
  match (in outcome) {
    success(value) => console.log(`checked ${value}`);
    failure(error) => console.log(`failed ${error.code}`);
  }
  const picked = pick(2);
  console.log(`picked ${picked}`);
  const missed = pick(9);
  console.log(`picked ${missed}`);
  console.log("done");
  return 0;
}
