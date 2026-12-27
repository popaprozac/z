import console from "std/console";
import fs from "std/fs";
import process from "std/process";

// The arguments are pairs: how to read, and what.
function main(): i32 {
  const arguments = process.args();
  let index: usize = 0;
  while (index + 1 < arguments.length) {
    const path = copy arguments[index + 1];
    if (arguments[index] == "text") {
      match (attempt fs.readText(path)) {
        success(text) => console.log(`text ${text.byteLength}`);
        failure(problem) => console.log(`text failed: ${problem}`);
      }
    } else {
      match (attempt fs.readBytes(path)) {
        success(bytes) => console.log(`bytes ${bytes.length}`);
        failure(problem) => console.log(`bytes failed: ${problem}`);
      }
    }
    index = index + 2;
  }
  return 0;
}
