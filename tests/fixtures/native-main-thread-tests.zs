// A `@thread(main)` test runs its body as main-thread code, so it can
// construct a main-thread class and call main-thread functions and
// callables. The runner calls every test on the process main thread, which
// also runs the calls that a test's workers await.
import console from "std/console";
import { expect } from "std/test";
import { thread } from "std/thread";

@thread(main)
class Box {
  call: @thread(main) (in input: String) => String;
}

@thread(main)
function hello(): String {
  return "main";
}

@thread(main)
test "a main-thread class in a test" {
  const box = new Box({ call: move (in input: String): String => `${hello()} ${input}` });
  const call = box.call;
  const got = call("x");
  expect(got).toEqual("main x");
}

test "an ordinary test beside it" {
  expect(1 + 1).toEqual(2);
}

@thread(main)
test "a failing main-thread test" {
  const got = hello();
  expect(got).toEqual("other");
}

@thread(main)
function answer(): i32 {
  console.log("asked main");
  return 7;
}

async function ask(): i32 {
  return await answer();
}

test "a worker that asks main" {
  const worker = thread.spawn(async move (): i32 => await ask());
}
