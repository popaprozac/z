export struct NotReady { why: String; }
export trait View { function read(): String throws NotReady; }

export struct Text implements View {
  value: () => String throws NotReady;
  hint?: (length: i32) => i32 throws NotReady;

  function read(): String throws NotReady {
    const text = try this.value();
    const hint = match (in this.hint) { some(count) => try count(20); none => 0; };
    return `${text}/${hint}`;
  }
}

export struct Column { children: Array<View>; }

export class Button {
  title: () => String throws NotReady;
  presses: Array<() => i32 throws NotReady>;
  constructor(title: () => String throws NotReady) {
    this.title = title;
    this.presses = Array<() => i32 throws NotReady>();
  }
}

export struct List<T> { row: (item: () => T) => View; }
