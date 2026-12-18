import { Box, Bridge, Command, Signal, hiddenValue } from "./bridges.zs";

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
  if (!inferred.value || sealed.retries != 3) return 1;
  return hiddenValue() - 1 + plain.retries - 5 + explicit.value - 4;
}
