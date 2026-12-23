// Thread attributes need no `std/thread` import. The same program in the
// `on thread.*` spelling Stage 0 still reads is thread-attributes-on-suffix.zs.
@thread(main)
class Window {
  title: String;
}

class Counter {
  readonly name: String;
  @thread(main)
  clicks: i32;

  @thread(main)
  function next(): i32 {
    return this.clicks + 1;
  }
}

class Note {
  readonly text: String;

  @thread(any)
  deinit {
  }
}

type Measure = @thread(any) (in value: i32) => i32;

@thread(any)
function double(value: i32): i32 {
  return value * 2;
}

@thread(main)
function rename(window: Window, title: String): void {
  window.title = title;
}

@thread(main)
function measure(callback: Measure, value: i32): i32 {
  return callback(value);
}

@thread(main)
async function main(): i32 {
  const window = new Window({ title: "draft" });
  rename(window, "final");
  const counter = new Counter({ name: "clicks", clicks: 1 });
  const note = new Note({ text: "kept" });
  const measured = measure((in value: i32): i32 => double(value), counter.next());
  return window.title == "final" && measured == 4 && note.text == "kept" ? 0 : 1;
}
