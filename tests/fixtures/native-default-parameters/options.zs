// Defaults that use this module's private names, called from another module.
function secretMargin(): i32 { return 5; }

struct Hidden { tag: String = "hidden"; }

function hiddenTag(): String {
  const hidden = Hidden();
  return copy hidden.tag;
}

export struct Options {
  animate: boolean = false;
  label: String = "plain";
}

export function center(options: Options = Options(), margin: i32 = secretMargin(), tag: String = hiddenTag()): String {
  return `${options.label}:${options.animate}:${margin}:${tag}`;
}

export class Window {
  title: String;
  constructor(title: String) { this.title = title; }
  function center(options: Options = Options({ animate: true })): String {
    const inner = center(options);
    return `${this.title}/${inner}`;
  }
  static function make(title: String = "untitled"): Window { return new Window(title); }
}

export struct Box<T> {
  value: T;
  function describe(prefix: String = "box"): String { return `${prefix}!`; }
}

export function pick<T>(value: T, times: i32 = 2): T {
  let count = 0;
  while (count < times) { count = count + 1; }
  return value;
}

export function total(in values: Array<i32> = Array<i32>(1, 2, 3)): i32 {
  let sum = 0;
  for (const value of values) { sum = sum + value; }
  return sum;
}
