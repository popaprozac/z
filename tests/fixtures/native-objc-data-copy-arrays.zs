import console from "std/console";
import Foundation from "Foundation/Foundation.h";

// NSData.copy borrows a stored Array<u8>, an `in` Array parameter, an Array
// field, and a fixed byte array as its Slice<u8>, as it does an existing
// Slice. Native passed the Array itself, which clang refused.
struct Packet {
  bytes: Array<u8>;
}

function copiedFrom(in bytes: Array<u8>): usize {
  return Foundation.NSData.copy(bytes).length;
}

function copiedSlice(bytes: Slice<u8>): usize {
  return Foundation.NSData.copy(bytes).length;
}

function main(): i32 {
  const stored = Array<u8>(1, 2, 3);
  const data = Foundation.NSData.copy(stored);
  const packet = Packet({ bytes: Array<u8>(4, 5, 6, 7) });
  const fixed: u8[2] = [8, 9];
  console.log(`array ${data.length} param ${copiedFrom(stored)} field ${Foundation.NSData.copy(packet.bytes).length}`);
  console.log(`fixed ${Foundation.NSData.copy(fixed).length} slice ${copiedSlice(stored.slice(1, 3))} kept ${stored.length}`);
  const again = Array<u8>(1, 2, 3);
  const field = Foundation.NSData.copy(packet.bytes);
  console.log(`same ${data.isEqualToData(Foundation.NSData.copy(again))} ${data.isEqualToData(field)}`);
  return 0;
}
