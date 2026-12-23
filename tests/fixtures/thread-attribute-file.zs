// `@thread(main);` makes main the default thread of every function, test,
// class, and struct in this file; `@thread(any)` opts one out.
@thread(main);

import { expect } from "std/test";

class Window {
  title: String;
}

@thread(any)
struct Size {
  width: i32;
  height: i32;
}

@thread(any)
function area(size: Size): i32 {
  return size.width * size.height;
}

function rename(window: Window, title: String): void {
  window.title = title;
}

async function main(): i32 {
  const window = new Window({ title: "draft" });
  rename(window, "final");
  return window.title == "final" && area(Size({ width: 2, height: 3 })) == 6 ? 0 : 1;
}

test "a test in the file runs on main" {
  const window = new Window({ title: "draft" });
  rename(window, "tested");
  expect(window.title).toEqual("tested");
}
