export struct Signal {
  name: String;

  static function write(name: String, value: i32): Signal {
    return Signal({ name });
  }
}

export struct Command {
  name: String;
  enabled: boolean = true;
}

export struct Options {
  retries: i32 = 3;
  verbose: boolean = false;
}

export function configure(options: Options): i32 {
  return options.retries;
}

export function quiet(): Options {
  return { verbose: false };
}

export struct Bridge {
  name: String;
  signals: Array<Signal>;
  commands: Array<Command>;
  options?: Options;
  retries: i32 = 3;
  private token: i32 = 0;

  static function sealed(name: String): Bridge {
    return Bridge({
      name,
      signals: Array<Signal>(),
      commands: Array<Command>(),
      token: 7,
    });
  }
}

export struct Box<T> {
  value: T;
}

struct Hidden {
  value: i32;
}

export function hiddenValue(): i32 {
  const hidden = Hidden({ value: 1 });
  return hidden.value;
}
