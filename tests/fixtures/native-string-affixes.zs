import console from "std/console";

// A struct's own method of the same name is still its own.
struct Route {
  path: String;

  function startsWith(in other: String): i32 {
    return other.byteLength == 0 ? 0 : 7;
  }
}

function made(count: i32): String {
  return `ab${count}`;
}

function eitherEnd(in text: String, in affix: String): boolean {
  return text.startsWith(affix) || text.endsWith(affix);
}

function madeStarts(count: i32): boolean {
  return made(count).startsWith("ab");
}

function main(): i32 {
  const text = "hello world";
  console.log(`${text.startsWith("hello")} ${text.startsWith("world")} ${text.endsWith("world")} ${text.endsWith("hello")}`);
  // An empty affix always matches; a longer one never does.
  console.log(`${text.startsWith("")} ${text.endsWith("")} ${"".startsWith("")} ${"".endsWith("a")}`);
  console.log(`${text.startsWith("hello world!")} ${text.endsWith("!hello world")} ${text.startsWith(text)} ${text.endsWith(text)}`);
  // Bytes: a multi-byte character is matched whole or not at all.
  const accented = "héllo";
  console.log(`${accented.startsWith("hé")} ${accented.endsWith("éllo")} ${accented.startsWith("he")} ${accented.endsWith("ello")}`);
  // A String a call or a template made is held for the statement.
  let count: i32 = 0;
  while (made(count).endsWith("0") || made(count).endsWith(`${1}`)) {
    count = count + 1;
  }
  const starts = text.startsWith(made(4));
  const ends: boolean = made(5).endsWith("5");
  console.log(`${count} ${starts} ${ends} ${madeStarts(6)} ${made(7).startsWith(made(7))} ${!made(8).endsWith("8")}`);
  // A view, a borrowed parameter, a field, and an array element.
  const route = Route({ path: made(1) });
  const shown = view route.path;
  let names = Array<String>();
  names.push(made(1));
  names.push("xyz");
  console.log(`${shown.startsWith("ab1")} ${shown.endsWith("b")} ${text.endsWith(shown)} ${names[1].endsWith("yz")} ${names[0].startsWith(shown)}`);
  console.log(`${eitherEnd(text, "hello")} ${eitherEnd(text, "world")} ${eitherEnd(text, "o w")}`);
  console.log(`${route.startsWith("x")} ${route.startsWith("")} ${route.path.startsWith("ab")}`);
  const maybe = Option.some(made(2));
  const chained = maybe?.endsWith("2");
  match (chained) {
    some(value) => console.log(`chained ${value}`);
    none => console.log("chained none");
  }
  return text.startsWith("h") ? 0 : 1;
}
