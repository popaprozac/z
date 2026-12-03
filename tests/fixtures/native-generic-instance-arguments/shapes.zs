import console from "std/console";

export struct Pair<A, B> {
  first: A;
  second: B;
}

export class Tracked<T> {
  value: T;
  label: String;

  deinit {
    console.log(`drop ${this.label}`);
  }
}
