// `await` of a call that only the main thread may make, and that gives back an
// Objective-C object: the object reaches the worker, and ARC releases it once.
import native from "./native-awaited-objects.h";
import console from "std/console";
import { thread } from "std/thread";

async function greetings(count: usize): usize {
  let total: usize = 0;
  let index: usize = 0;
  while (index < count) {
    const text = await native.ZNames.greet("a name too long to be stored in a pointer");
    total = total + text.length;
    index = index + 1;
  }
  return total;
}

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): usize => {
    const greeting = await native.ZNames.greet("worker");
    console.log(`${greeting}`);
    const shouted = await native.z_shout("quietly");
    console.log(`${shouted}`);
    const found = await native.ZNames.find("worker");
    if (found != null) console.log(`${found}`);
    const missing = await native.ZNames.find("ab");
    if (missing == null) console.log("nothing");
    // Never read: the frame releases it.
    await native.ZNames.greet("nobody");
    return await greetings(3);
  });
  const total = await worker;
  console.log(`total ${total}`);
  return 0;
}
