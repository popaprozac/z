// `test "name" on thread.main` runs a test body as main-thread code, so it
// can construct a main-thread class and call main-thread functions and
// callables. The runner calls every test on the process main thread.
import { expect } from "std/test";
import { thread } from "std/thread";

class Box on thread.main {
  call: (in input: String) => String on thread.main;
}

function hello(): String on thread.main {
  return "main";
}

test "a main-thread class in a test" on thread.main {
  const box = new Box({ call: move (in input: String): String => `${hello()} ${input}` });
  const call = box.call;
  const got = call("x");
  expect(got).toEqual("main x");
}

test "an ordinary test beside it" {
  expect(1 + 1).toEqual(2);
}

test "a failing main-thread test" on thread.main {
  const got = hello();
  expect(got).toEqual("other");
}
