// A program names a generic class instance whose field has a function type
// (`Cell<String>.equals`) but never builds one; the instance's layout still
// needs that function type declared.
import console from "std/console";
import { Cell } from "./lib.zs";

function show(cell: Cell<String>): String {
  return cell.peek();
}

function main(): i32 {
  console.log("named across modules");
  return 0;
}
