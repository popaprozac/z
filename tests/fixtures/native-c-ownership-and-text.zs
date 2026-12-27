import console from "std/console";
import math from "std/math";
import native from "./native-c-ownership-and-text.h";

// Named like the header function it wraps.
function z_co_name(): String { return String.from(native.z_co_name()); }

function shout(in text: native.char): String { return `${String.from(text)}!`; }

function later(in name: String): () => void {
  console.log(`now ${name}`);
  return move () => {
    const name: String = "inside";
    const nested = (): void => { console.log(`nested ${name}`); };
    nested();
    for (const part of [1, 2]) {
      const shown = `${name} ${part}`;
      console.log(shown);
    }
  };
}

function count(in object: native.ZCoObject): i32 { return native.z_co_references(object); }

function main(): i32 {
  // A C function that owns its argument takes a reference of its own, as a Z
  // function does, unless the caller moves its own in.
  const object = native.z_co_object();
  native.z_co_take(object);
  native.z_co_take_maybe(object);
  native.z_co_take_maybe(null);
  native.z_co_take(copy object);
  native.z_co_take(native.z_co_object());
  console.log(`references ${native.z_co_references(object)} ${native.z_co_label(object)}`);
  native.z_co_show(object, (shown) => { console.log(`shown ${count(in shown)} ${count(shown)}`); });
  native.z_co_take_maybe(move object);

  const told = native.z_co_name();
  const made = native.z_co_made();
  console.log(`${shout(in told)} ${shout(told)} ${shout(made)} ${z_co_name()}`);

  const text: String = "owned text";
  const short = text.byteLength < 5;
  const other: String = "other";
  console.log(`${native.z_co_length(short ? "literal" : copy text)} ${native.z_co_length(short ? "literal" : other)}`);
  console.log(`${native.z_co_length(copy text)} ${native.z_co_length(z_co_name())}`);
  // Writing out the `in` lends the same text.
  const texts = Array<String>("one", "three");
  console.log(`${native.z_co_length(in texts[1])} ${native.z_co_length(texts[0])} ${native.z_co_length(in text)}`);

  native.z_co_print("%s and %s\n", texts[0], copy text);

  const third = math.toF32(native.z_co_step(math.floor(native.z_co_step(1.5))));
  console.log(`${f64(third)}`);

  const run = later("outside");
  run();
  return 0;
}
