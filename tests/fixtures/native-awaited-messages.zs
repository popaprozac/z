// An Objective-C method with a completion block is awaited on an object and on
// a class, and a loop that waits keeps the objects its list was written with.
import console from "std/console";
import { delay } from "std/time";
import native from "native-awaited-messages.h";

async function named(in word: String): i32 {
  return await native.ZTestCounter.load(1, name: word);
}

async function main(): i32 {
  const counter = native.ZTestCounter.new();
  const added = await counter.add(4);
  const loaded = await native.ZTestCounter.load(4);
  console.log(`${added} ${loaded}`);
  const word = "seven";
  for (const each of [native.ZTestCounter.new(), native.ZTestCounter.new()]) {
    await delay(1);
    const more = await each.add(added);
    const named = await native.ZTestCounter.load(more, name: word);
    console.log(`${more} ${named}`);
  }
  console.log(`${await named(word)}`);
  return 0;
}
