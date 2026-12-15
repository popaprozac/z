import { scheduler } from "std/async";
import console from "std/console";

// A generic async function that suspends with type-parameter values in its
// frame: the general frame holds each instance's own types.
class Box { label: String; }
struct Note { title: String; tags: Array<String>; }

async function keep<T>(value: T): void {
  await scheduler.yield();
  const kept = value;
  await scheduler.yield();
  console.log("kept");
}

async function hold<T>(value: T): T {
  await scheduler.yield();
  const kept = value;
  await scheduler.yield();
  return kept;
}

async function main(): i32 {
  await keep<i32>(2);
  await keep<String>("text");
  let words = Array<String>();
  words.push("a");
  await keep<Array<String>>(move words);
  await keep<Box>(new Box({ label: "box" }));
  let tags = Array<String>();
  tags.push("x");
  await keep<Note>(Note({ title: "t", tags: move tags }));
  const back = await hold<Note>(Note({ title: "u", tags: Array<String>() }));
  console.log(back.title);
  const count = await hold<i32>(7);
  console.log(`${count}`);
  return 0;
}
