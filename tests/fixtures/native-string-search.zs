import console from "std/console";
import { TextBuffer } from "std/text";

// A struct's own methods of the same names are still its own.
struct Route {
  path: String;

  function contains(in other: String): i32 { return other.byteLength == 0 ? 0 : 7; }
  function split(count: i32): i32 { return count * 2; }
}

function made(count: i32): String {
  return `ab${count},cd${count}`;
}

function shown(found: Option<usize>): String {
  return match (found) { some(offset) => `${offset}`; none => "none"; };
}

function shownParts(parts: Array<String>): String {
  let line = TextBuffer();
  for (const part of parts) {
    line.append(`[${part}]`);
  }
  return line.finish();
}

// The part of a path after its last slash.
function fileName(in path: String): String {
  return match (path.lastByteIndexOf("/")) {
    some(slash) => path.copyBytes(slash + 1, path.byteLength);
    none => copy path;
  };
}

function longest(in parts: Array<String>): usize {
  let most: usize = 0;
  for (const part of parts) {
    if (part.byteLength > most) most = part.byteLength;
  }
  return most;
}

function main(): i32 {
  const text = "one two one";
  console.log(`${text.contains("two")} ${text.contains("three")} ${text.contains(text)} ${text.contains("one two one!")}`);
  console.log(`${shown(text.byteIndexOf("one"))} ${shown(text.lastByteIndexOf("one"))} ${shown(text.byteIndexOf("e t"))} ${shown(text.lastByteIndexOf("x"))}`);
  // Nothing is found everywhere: first at the start, last at the end.
  const empty = "";
  console.log(`${text.contains("")} ${shown(text.byteIndexOf(""))} ${shown(text.lastByteIndexOf(""))} ${empty.contains("")} ${empty.contains("a")} ${shown(empty.lastByteIndexOf("a"))}`);
  // Matches that nearly happen, and ones that overlap.
  const repeated = "aaabaaab";
  console.log(`${shown(repeated.byteIndexOf("aab"))} ${shown(repeated.lastByteIndexOf("aab"))} ${shown(repeated.byteIndexOf("abb"))} ${shown(repeated.lastByteIndexOf("aa"))}`);
  // Offsets count bytes, and always fall between characters.
  const accented = "héllo 日本 😀!";
  console.log(`${shown(accented.byteIndexOf("llo"))} ${shown(accented.byteIndexOf("本"))} ${shown(accented.lastByteIndexOf("!"))} ${accented.contains("e")}`);

  const list = "a,,b";
  console.log(`${shownParts(list.split(","))}`);
  console.log(`${shownParts(list.split(";"))} ${shownParts(empty.split(","))} ${shownParts(list.split("a,,b"))} ${shownParts(repeated.split("aa"))}`);
  console.log(`${shownParts(accented.split("日"))}`);

  // A String a call or a template made is held for the statement.
  let count: i32 = 0;
  while (made(count).contains("b0") || made(count).contains(`d${1}`)) {
    count = count + 1;
  }
  const where = made(7).byteIndexOf(made(7));
  const parts = made(count).split(",");
  const wide = made(100).split(",");
  console.log(`${count} ${shown(where)} ${parts.length} ${parts[1]} ${longest(wide)} ${wide[0]}`);
  match (made(5).lastByteIndexOf("5")) {
    some(offset) => { console.log(`last at ${offset}`); }
    none => { console.log("no last"); }
  }
  // The parts are copies: they outlive the text they came from.
  let kept = Array<String>();
  if (count > 0) {
    const source = made(9);
    kept = source.split("9");
  }
  console.log(`${shownParts(kept)}`);

  // A view, a field, an array element, and an optional text.
  const route = Route({ path: "/usr/local/z.tar.gz" });
  const path = view route.path;
  console.log(`${path.contains("local")} ${shown(path.byteIndexOf("."))} ${path.split("/").length} ${fileName(route.path)} ${fileName("plain")}`);
  console.log(`${text.contains(parts[0])} ${parts[0].contains(parts[0])} ${route.contains("x")} ${route.split(4)}`);
  const maybe = Option.some(made(2));
  console.log(`${maybe?.contains("d2") ?? false} ${text.byteIndexOf("two") ?? 99} ${text.byteIndexOf("six") ?? 99}`);
  return 0;
}
