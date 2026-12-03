import console from "std/console";
import json from "std/json";

enum Mode { light, dark }

struct Themed {
  name: String;
  size: i32;
}

struct Styled {
  name: String;
  mode: Mode;
}

class Held {
  name: String;
}

struct Guarded {
  name: String;

  deinit {
    console.log("dropped");
  }
}

function encodeOf<T>(in value: T): String {
  const result = attempt json.encode(in value);
  let text = "";
  match (result) {
    success(encoded) => {
      text = encoded;
    }
    failure(error) => {
      text = `failed ${error.message}`;
    }
  }
  return text;
}

function main(): i32 {
  const themed = Themed({ name: "x", size: 2 });
  const styled = Styled({ name: "y", mode: Mode.dark });
  const held = new Held({ name: "z" });
  const guarded = Guarded({ name: "g" });
  const list = Array<Themed>();
  const text = encodeOf(themed);
  console.log(`${text} ${styled.name} ${held.name} ${guarded.name} ${list.length}`);
  const back = attempt json.decode<Themed>("{\"name\":\"n\",\"size\":3}");
  match (back) {
    success(_) => console.log("decoded");
    failure(_) => console.log("not decoded");
  }
  return 0;
}
