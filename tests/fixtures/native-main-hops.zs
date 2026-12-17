import console from "std/console";
import { delay } from "std/time";
import { thread } from "std/thread";

struct HopError {
  code: i32;
}

@thread(main)
async function check(value: i32): i32 throws HopError {
  await delay(1);
  if (value < 0) throw HopError({ code: -value });
  return value;
}

@thread(main)
function joinLabel(value: i32, prefix: String): String {
  return `${prefix}-${value}`;
}

@thread(main)
function greet(name: String): String {
  return `hello ${name}`;
}

@thread(main)
async function sleepOnMain(): i32 {
  await delay(1000);
  console.log("block woke");
  return 1;
}

// An ordinary async function: its call to a @thread(main) function hops to
// the main executor from whichever executor runs it.
async function label(value: i32, prefix: String): String {
  await delay(1);
  const text = await joinLabel(value, move prefix);
  return text;
}

async function main(): i32 {
  const direct = await label(1, "main");
  console.log(direct);

  // Arguments are copied to the main executor; the worker keeps its own.
  const name = "worker";
  const copied = thread.spawn(async move (): String => {
    await delay(1);
    const greeting = await greet(copy name);
    const tagged = await label(2, copy name);
    return `${greeting} ${tagged} ${name}`;
  });
  const copiedText = await copied;
  console.log(copiedText);

  // A throwing hop: its error reaches the worker, then the joiner.
  const failing = thread.spawn(async (): i32 throws HopError => {
    const good = try await check(4);
    const bad = try await check(-6);
    return good + bad;
  });
  const failed = attempt await failing;
  const code = match (failed) {
    success(value) => value;
    failure(error) => error.code;
  };
  console.log(`failure ${code}`);

  // Cancelling a worker while its hop sleeps on the main executor cancels
  // the call there; the worker unwinds once the call reports back.
  const sleeper = thread.spawn(async (): i32 => {
    const slept = await sleepOnMain();
    console.log("worker resumed");
    return slept;
  });
  await delay(5);
  await sleeper.cancel();
  console.log("cancelled sleeper");
  return code - 6;
}
