import console from "std/console";
import { Generator } from "std/iteration";

// Values in separate blocks may share a name. Taking one that has nothing to
// release leaves the other's record of what is still to release alone.

struct Pair {
  text: String;
  size: i32;
}

function readText(): String throws String {
  return "text";
}

function readNumber(good: boolean): i32 throws i32 {
  if (good) return 4;
  throw 5;
}

function texts(): Generator<Option<String>> {
  yield Option<String>.some("yielded");
  yield Option<String>.none;
}

function numbers(): Generator<Option<i32>> {
  yield Option<i32>.some(6);
  yield Option<i32>.none;
}

function branches(text: boolean): void {
  if (text) {
    const got = attempt readText();
    match (got) {
      success(value) => console.log(value);
      failure(reason) => console.log(reason);
    }
  } else {
    const got = attempt readNumber(text);
    match (got) {
      success(value) => console.log(`${value}`);
      failure(code) => console.log(`code ${code}`);
    }
  }
}

function loops(): void {
  for (const one of texts()) {
    match (one) {
      some(value) => console.log(value);
      none => console.log("no text");
    }
  }
  for (const one of numbers()) {
    match (one) {
      some(value) => console.log(`${value}`);
      none => console.log("no number");
    }
  }
}

// A closure's parameter may repeat one of the function around it.
function inner(one: Option<String>): void {
  const told = (one: Option<i32>): void => {
    match (one) {
      some(value) => console.log(`inner ${value}`);
      none => console.log("inner none");
    }
  };
  told(Option<i32>.some(7));
  match (one) {
    some(value) => console.log(value);
    none => console.log("none");
  }
}

function fields(): void {
  {
    const { text, size } = Pair({ text: "field", size: 8 });
    const kept = move text;
    console.log(`${kept} ${size}`);
  }
  const text = Option<i32>.some(9);
  match (text) {
    some(value) => console.log(`${value}`);
    none => console.log("none");
  }
}

function main(): i32 {
  branches(true);
  branches(false);
  loops();
  inner(Option<String>.some("outer"));
  fields();
  return 0;
}
