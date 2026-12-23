import console from "std/console";
import { Holder, Item, Nested, Slot, Widget, show, press, size } from "./shape.zs";
import shape from "./shape.zs";

class Box {
  effects: Array<() => i32>;
}

function main(): i32 {
  const word = "captured";
  const title = "titled";
  const probe = "probe";
  const base = 10;

  // A closure literal for a field of a struct another module declares.
  const plain = Holder({
    label: () => "plain",
    step: (value: i32) => value + 1,
    handler: (value: i32): i32 => { return value * 2; },
    measure: (in text: String) => text.byteLength,
  });
  const moved = Holder({
    label: move () => copy word,
    step: move (value: i32) => value + base,
    handler: move (value: i32) => value + base,
    measure: (in text: String): usize => { return text.byteLength + 1; },
    hint: () => "hinted",
    count: 3,
  });
  const qualified = shape.Holder({
    label: () => "qualified",
    step: (value: i32) => value,
    handler: (value: i32) => value,
    measure: (in text: String) => text.byteLength,
  });
  const slot = Slot<i32>({ make: () => 41 });
  const make = slot.make;
  const nested = Nested({
    holder: Holder({
      label: () => "nested",
      step: (value: i32) => value + 5,
      handler: (value: i32) => value + 6,
      measure: (in text: String) => text.byteLength,
    }),
    slot: Slot<i32>({ make: () => 42 }),
  });
  const nestedMake = nested.slot.make;
  const widget = new Widget({ onPress: () => 7, title: "ok" });
  const plainText = show(in plain);
  const movedText = show(in moved);
  const qualifiedText = show(in qualified);
  const nestedText = show(in nested.holder);
  console.log(plainText);
  console.log(movedText);
  console.log(qualifiedText);
  console.log(nestedText);
  console.log(`${make()} ${nestedMake()} ${press(widget)} ${widget.title}`);

  // The same inside the payload literal of an enum another module declares.
  const button = Item.button({ label: move () => copy title, count: 2 });
  const defaulted = Item.button({ label: () => "xy" });
  console.log(`${size(in button)} ${size(in defaulted)}`);

  // A closure literal pushed straight into an array.
  let effects = Array<() => i32>();
  effects.push(() => 1);
  effects.push(move (): i32 => { return base; });
  let steps = Array<(value: i32) => i32>();
  steps.push(move (value: i32) => value + base);
  let measures = Array<(in text: String) => usize>();
  measures.push((in text: String) => text.byteLength);
  let box = new Box({ effects: Array<() => i32>() });
  box.effects.push(() => 100);
  const first = effects[0];
  const second = effects[1];
  const step = steps[0];
  const measure = measures[0];
  const boxed = box.effects[0];
  console.log(`${first() + second()} ${step(4)} ${measure(in probe)} ${boxed()}`);
  return 0;
}
