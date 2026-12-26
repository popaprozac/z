import console from "std/console";
import { scheduler } from "std/async";
import { TextBuffer, Utf8Error } from "std/text";

type Name = String;
type Output = TextBuffer;
type Broken = Utf8Error;

async function work(): i32 {
  await scheduler.yield();
  return 1;
}

function position(in error: Broken): usize {
  return error.byteOffset;
}

function broken(): usize {
  const bytes = Array<u8>(65, 255);
  return match (attempt String.fromBytes(bytes.slice(0, 2))) {
    success(_) => 0;
    failure(error) => position(error);
  };
}

function members(): void {
  const name: Name = "abc";
  const length = name.byteLength;
  const first = name.byteAt(0);
  console.log(`${length} ${first} ${name.isEmpty}`);

  const maybe: Option<Name> = Option.some("abcd");
  match (maybe?.byteLength) {
    some(count) => console.log(`${count}`);
    none => console.log("none");
  }

  let output: Output = TextBuffer();
  const before = output.isEmpty;
  output.append(name.copyBytes(1, 3));
  const written = output.byteLength;
  const text = output.finish();
  console.log(`${before} ${written} ${text}`);
}

async function main(): i32 {
  members();
  const at = broken();
  console.log(`${at}`);

  const pending = task work();
  await pending.cancel();
  console.log("cancelled");
  return 0;
}
