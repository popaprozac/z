import console from "std/console";

// A struct's own method of the same name is still its own.
struct Cursor {
  column: usize;

  function byteToUtf16(byte: usize): usize { return this.column + byte; }
}

struct Page {
  text: String;
}

function made(count: i32): String {
  return `é${count}👍`;
}

function shown(found: Option<usize>): String {
  return match (found) { some(offset) => `${offset}`; none => "none"; };
}

// Every place in a text, there and back, and every count that lands in the
// middle of a pair or past the end.
function roundTrip(in text: String): boolean {
  let byte: usize = 0;
  let places: usize = 0;
  while (byte <= text.byteLength) {
    const starts = byte == text.byteLength || text.byteAt(byte) < 128 || text.byteAt(byte) >= 192;
    if (starts) {
      const units = text.byteToUtf16(byte);
      if (shown(text.utf16ToByte(units)) != `${byte}`) return false;
      places = places + 1;
    }
    byte = byte + 1;
  }
  let found: usize = 0;
  let units: usize = 0;
  while (units <= text.byteLength + 2) {
    if (shown(text.utf16ToByte(units)) != "none") found = found + 1;
    units = units + 1;
  }
  return found == places;
}

// The range of a match in UTF-16 units, as NSRange counts it.
function range(in text: String, in needle: String): String {
  return match (text.byteIndexOf(needle)) {
    some(start) => `${text.byteToUtf16(start)}+${text.byteToUtf16(start + needle.byteLength, start)}`;
    none => "none";
  };
}

// The column of a byte in its line, as an editor counts it.
function column(in text: String, byte: usize): usize {
  const before = text.viewBytes(0, byte);
  const line: usize = match (before.lastByteIndexOf("\n")) { some(newline) => newline + 1; none => 0; };
  return text.byteToUtf16(byte, line);
}

function main(): i32 {
  const plain = "hello";
  const accented = "héllo";
  const pair = "a👍b";
  const wide = "日本";
  console.log(`${plain.byteToUtf16(4)} ${accented.byteToUtf16(5)} ${pair.byteToUtf16(5)} ${wide.byteToUtf16(6)}`);
  console.log(`${shown(plain.utf16ToByte(4))} ${shown(accented.utf16ToByte(4))} ${shown(pair.utf16ToByte(3))} ${shown(wide.utf16ToByte(1))}`);

  // The end is a place, the middle of a pair and past the end are not.
  console.log(`${shown(pair.utf16ToByte(4))} ${shown(pair.utf16ToByte(2))} ${shown(pair.utf16ToByte(5))} ${shown(pair.utf16ToByte(18446744073709551615))}`);
  console.log(`${pair.utf16ToByte(9) ?? pair.byteLength} ${pair.byteToUtf16(0)} ${shown(pair.utf16ToByte(0))}`);

  const empty = "";
  console.log(`${empty.byteToUtf16(0)} ${shown(empty.utf16ToByte(0))} ${shown(empty.utf16ToByte(1))} ${shown(empty.utf16IndexOf(""))} ${shown(empty.utf16IndexOf("a"))}`);

  // From another place than the start.
  console.log(`${pair.byteToUtf16(6, 1)} ${pair.byteToUtf16(5, 5)} ${shown(pair.utf16ToByte(2, 1))} ${shown(pair.utf16ToByte(0, 6))} ${shown(pair.utf16ToByte(1, 6))}`);
  console.log(`${column("one\nhé👍!", 11)} ${range("né👍 👍!", "👍!")} ${range(plain, "x")}`);

  // JavaScript's indexOf gives these numbers.
  console.log(`${shown(accented.utf16IndexOf("l"))} ${shown(pair.utf16IndexOf("b"))} ${shown(wide.utf16IndexOf("本"))} ${shown(pair.utf16IndexOf(""))} ${shown(pair.utf16IndexOf("c"))}`);

  // Texts that a call or a template made, a view, a field and an Option.
  const page = Page({ text: made(12) });
  const seen = view page.text;
  const part = seen.viewBytes(2, 4);
  const maybe = Option.some(made(3));
  console.log(`${made(7).byteToUtf16(3)} ${shown(`${plain}${pair}`.utf16ToByte(8))} ${shown(made(5).utf16IndexOf(`${5}`))}`);
  console.log(`${seen.byteToUtf16(8)} ${shown(page.text.utf16ToByte(5))} ${part.byteToUtf16(2)} ${shown(part.utf16IndexOf("2"))} ${maybe?.byteToUtf16(3) ?? 99}`);

  console.log(`${roundTrip(plain)} ${roundTrip(accented)} ${roundTrip(pair)} ${roundTrip(wide)} ${roundTrip(empty)} ${roundTrip("👍👍é日a\n")}`);
  console.log(`${Cursor({ column: 40 }).byteToUtf16(2)}`);
  return 0;
}
