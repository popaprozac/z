// The same in one module: `Cell<String>` appears only in a signature.
import console from "std/console";

class Cell<T> {
  value: T;
  equals: (in previous: T, in next: T) => boolean;
}

function peek(cell: Cell<String>): String {
  return copy cell.value;
}

function main(): i32 {
  console.log("named");
  return 0;
}
