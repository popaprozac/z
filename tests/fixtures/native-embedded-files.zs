// Files inside the program: every byte value, under a name with a space and an
// accent, and an empty file, read back from the program itself.
import console from "std/console";
import embed from "std/embed";

const BYTES: embed.StaticBytes = embed.bytes("./native-embedded-files/every byte é.bin");
const NOTHING: embed.StaticBytes = embed.bytes("./native-embedded-files/empty.bin");

function sum(bytes: Slice<u8>): u64 {
  let total: u64 = 0;
  let index: usize = 0;
  while (index < bytes.length) {
    total = total * 31 % 1000003 + u64(bytes[index]);
    index = index + 1;
  }
  return total;
}

function main(): i32 {
  const again = embed.bytes("./native-embedded-files/every byte é.bin");
  let same = true;
  let index: usize = 0;
  while (index < again.length) {
    if (usize(again[index]) != index % 256 || BYTES[index] != again[index]) same = false;
    index = index + 1;
  }
  console.log(`${BYTES.length} ${again.length} ${NOTHING.length} ${same}`);
  console.log(`${sum(BYTES)} ${sum(NOTHING)}`);
  return 0;
}
