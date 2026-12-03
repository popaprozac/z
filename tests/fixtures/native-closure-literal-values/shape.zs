export type Handler = (value: i32) => i32;

export struct Holder {
  label: () => String;
  step: (value: i32) => i32;
  handler: Handler;
  measure: (in text: String) => usize;
  hint?: () => String;
  count: i32 = 0;
}

export struct Slot<T> {
  make: () => T;
}

export struct Nested {
  holder: Holder;
  slot: Slot<i32>;
}

export class Widget {
  onPress: () => i32;
  title: String;
}

export struct Button {
  label: () => String;
  count: i32 = 1;
}

export enum Item { button Button, empty }

export function show(in holder: Holder): String {
  const label = holder.label;
  const step = holder.step;
  const handler = holder.handler;
  const measure = holder.measure;
  const text = label();
  let hint = "none";
  match (in holder.hint) {
    some(make) => { hint = make(); }
    none => {}
  }
  return `${text} ${step(1)} ${handler(2)} ${measure(in text)} ${hint} ${holder.count}`;
}

export function press(widget: Widget): i32 {
  const onPress = widget.onPress;
  return onPress();
}

export function size(in item: Item): i32 {
  match (in item) {
    button(button) => {
      const label = button.label;
      const text = label();
      return button.count + i32(text.byteLength);
    }
    empty => { return 0; }
  }
}
