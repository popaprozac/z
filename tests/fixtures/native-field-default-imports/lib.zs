export class Scheduler {
  ticks: i32;

  static function manual(): Scheduler {
    return new Scheduler({ ticks: 0 });
  }
}

// Defaults of an imported struct run in the module that declares them.
export struct Options {
  scheduler: Scheduler = Scheduler.manual();
  retries: i32 = defaultRetries() + 1;
  label: String = `runtime ${defaultRetries()}`;
}

function defaultRetries(): i32 {
  return 2;
}
