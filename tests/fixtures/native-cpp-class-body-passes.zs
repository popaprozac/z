// The program-wide lowering passes see class constructors and deinits: a C++
// value moved out of a local, a C++-payload enum built, replaced and matched,
// and trait instance checks, all only in class bodies. The moved local was
// const (std::move picked the deleted copy constructor), the enum was built as
// a C aggregate, and a check for a never-converted implementor named a vtable
// that was never emitted.
import console from "std/console";
import { zcpp } from "move-only.hpp";

function take(value: zcpp.UniqueValue): i32 {
  return value.value();
}

enum NativeState {
  ready zcpp.UniqueValue,
  empty,
}

trait View {
  function describe(): String;
}

struct Note implements View {
  text: String;
  function describe(): String { return copy this.text; }
}

struct Unused implements View {
  function describe(): String { return "unused"; }
}

function make(text: String): View {
  return Note({ text });
}

class Holder {
  taken: i32;
  seen: i32;
  noted: boolean;
  unused: boolean;
  view: View;
  constructor(seed: i32) {
    const value = zcpp.UniqueValue(seed);
    this.taken = take(value);
    let staged = NativeState.ready(zcpp.UniqueValue(1));
    staged = NativeState.ready(zcpp.UniqueValue(seed + 1));
    this.seen = match (staged) {
      ready(item) => item.value();
      empty => -1;
    };
    const view = make("note");
    this.noted = view instanceof Note;
    this.unused = view instanceof Unused;
    this.view = view;
  }
  deinit {
    const value = zcpp.UniqueValue(this.taken + 10);
    const state = NativeState.ready(zcpp.UniqueValue(this.seen + 10));
    const next = match (in state) {
      ready(item) => item.value();
      empty => -1;
    };
    const unused = this.view instanceof Unused;
    console.log(`deinit ${take(value)} ${next} ${unused}`);
  }
}

function main(): i32 {
  {
    const holder = new Holder(40);
    console.log(`made ${holder.taken} ${holder.seen} ${holder.noted} ${holder.unused}`);
  }
  console.log(`live=${zcpp.unique_live()}`);
  return 0;
}
