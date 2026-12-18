import { Box, Bridge, Command, Options, Signal, configure, hiddenValue, quiet } from "./bridges.zs";

function main(): i32 {
  const count = 1;
  const hybrid = Bridge({
    name: "hybrid",
    signals: Array<Signal>(Signal.write("count", count)),
    commands: Array<Command>(Command({ name: "reset" })),
  });
  const plain = Bridge({
    move ...hybrid,
    name: "plain",
    retries: 5,
  });
  const explicit = Box<i32>({ value: 4 });
  const inferred = Box({ value: true });
  const sealed = Bridge.sealed("sealed");
  const nested = Bridge({
    name: "nested",
    signals: Array<Signal>(),
    commands: Array<Command>(),
    options: { retries: 3 },
  });
  const configured = configure({ retries: 1 });
  const defaults: Options = {};
  const listed = Array<Options>({ retries: 2 });
  const maybe = Option<Options>.some({ verbose: true });
  const make = (): Options => {
    return { retries: 5 };
  };
  if (configured != 1 || defaults.retries != 3 || listed.length != 1 || quiet().verbose) return 2;
  if (make().retries != 5 || nested.retries != 3) return 3;
  match (maybe) {
    some(options) => {
      if (!options.verbose) return 4;
    }
    none => return 5;
  }
  if (!inferred.value || sealed.retries != 3) return 1;
  return hiddenValue() - 1 + plain.retries - 5 + explicit.value - 4;
}
