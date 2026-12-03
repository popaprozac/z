import console from "std/console";
import json from "std/json";
import { identity, relay, count, Counter, Holder } from "./lib.zs";
import { Pair, Tracked } from "./shapes.zs";

struct Wire<T> {
  value: T;
}

struct Note {
  id: i32;
  title: String;
}

// The instance is built inside a generic body and encoded from there.
function encodeOf<T>(value: T): String {
  const wire = Wire<T>({ value: value });
  const result = attempt json.encode(in wire);
  let text = "";
  match (result) {
    success(encoded) => {
      text = encoded;
    }
    failure(error) => {
      text = `encode error ${error.message}`;
    }
  }
  return text;
}

function main(): i32 {
  const text = encodeOf("hello");
  const number = encodeOf(3);
  const note = encodeOf(Note({ id: 1, title: "Draft" }));
  console.log(text);
  console.log(number);
  console.log(note);

  const relayed = relay(Wire<i32>({ value: 5 }));
  console.log(`${relayed.value}`);

  let counter = new Counter({ seen: 0 });
  const kept = counter.keep(Pair<String, i32>({ first: "kept", second: 2 }));
  console.log(`${kept.first} ${kept.second} ${counter.seen}`);

  const holder = Holder<i32>({ held: 1 });
  const swapped = holder.swap(Wire<String>({ value: "swapped" }));
  console.log(swapped.value);

  let pairs = Array<Pair<i32, String>>();
  pairs.push(Pair<i32, String>({ first: 1, second: "one" }));
  console.log(`${count(pairs)}`);
  const list = identity(pairs);
  console.log(`${list.length} ${list[0].second}`);

  const maybe = identity(Option.some(Wire<i32>({ value: 8 })));
  match (maybe) {
    some(wire) => console.log(`${wire.value}`);
    none => console.log("none");
  }

  const tracked = new Tracked<i32>({ value: 4, label: "tracked" });
  const same = identity(tracked);
  console.log(`${same.value}`);

  const deep = Wire<Pair<i32, Note>>({ value: Pair<i32, Note>({ first: 1, second: Note({ id: 2, title: "deep" }) }) });
  const encoded = attempt json.encode(in deep);
  match (encoded) {
    success(text) => console.log(text);
    failure(error) => console.log(`encode error ${error.message}`);
  }
  const decoded = attempt json.decode<Wire<Pair<i32, Note>>>("{\"value\":{\"first\":3,\"second\":{\"id\":4,\"title\":\"back\"}}}");
  match (decoded) {
    success(wire) => console.log(`${wire.value.first} ${wire.value.second.id} ${wire.value.second.title}`);
    failure(error) => console.log(`decode error ${error.message}`);
  }
  return 0;
}
