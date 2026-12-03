// A generic function or method of another module asks the derived JSON
// codecs for its own generic struct (`Wire<T>`), with a type argument from
// this module. This module has a different `Wire<T>` of its own.
import console from "std/console";
import json from "std/json";
import lib from "./lib.zs";
import { outer } from "./mid.zs";

struct Wire<T> {
  other: T;
}

struct Note {
  title: String;
  tags: Array<String>;
}

function main(): i32 {
  const mine = Wire<i32>({ other: 4 });
  const own = attempt json.encode(in mine);
  match (own) {
    success(text) => console.log(text);
    failure(error) => console.log(error.message);
  }
  const text = `{"value":{"title":"a","tags":["x"]}}`;
  const decodedNote = lib.decode<Note>(in text);
  console.log(`decode Note: ${decodedNote}`);
  const decodedNumber = lib.decode<i32>(in text);
  console.log(`decode i32: ${decodedNumber}`);
  const number = lib.encode<i32>(3);
  console.log(number);
  const note = lib.encode<Note>(Note({ title: "a", tags: Array<String>("x", "y") }));
  console.log(note);
  const maybe = lib.encode<Option<i32>>(Option.some(5));
  console.log(maybe);
  const codec = lib.Codec<i32>({ count: 1 });
  const fromMethod = codec.encode(8);
  console.log(fromMethod);
  const packed = lib.Tools.pack<Note>(Note({ title: "b", tags: Array<String>() }));
  console.log(packed);
  const deep = outer<Note>(Note({ title: "c", tags: Array<String>("z") }));
  console.log(deep);
  return 0;
}
