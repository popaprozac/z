// Signatures that name function types no code builds or calls: a trait's
// requirements and a constructor's parameter.
export struct Size {
  width: i32;
}

export trait Picker {
  function pick(done: (answer: Option<String>) => void): void;
  function maker(): (count: i32) => String;
}

export class Holder {
  readonly label: String;

  constructor(label: String, notify: (text: String, flag: boolean) => i32) {
    this.label = label;
  }
}
