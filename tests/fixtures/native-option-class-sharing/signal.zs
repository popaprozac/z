import console from "std/console";

export class Signal {
  id: i32;
  deinit { console.log(`released ${this.id}`); }
}

export struct Opts {
  plain: Signal;
  flag?: Signal;
}

export struct Hooks {
  watch?: Weak<Signal>;
  action?: () => i32;
}
