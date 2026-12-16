// `@thread(any)` opts a member of a `@thread(main)` class out of main: other
// threads may read the readonly, shareable field and call the method, which
// reaches `this` only through such members. A closure states its own thread
// the way its function type would.
@thread(main)
class Window {
  title: String;

  @thread(any)
  readonly id: i32;

  constructor(title: String, id: i32) {
    this.title = title;
    this.id = id;
  }

  @thread(any)
  function label(): i32 {
    return this.id * 2;
  }
}

@thread(any)
function doubled(window: Window): i32 {
  return window.label() + window.id;
}

@thread(main)
function main(): i32 {
  const window = new Window("a", 4);
  const update = @thread(main) (value: i32): i32 => window.title.byteLength > 0 ? value + 1 : value;
  return doubled(window) == 12 && update(1) == 2 ? 0 : 1;
}
