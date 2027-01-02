// Methods of a native subclass that Objective-C calls on other threads. Marked
// `@thread(any)`, they run there; they used to stop the program, since every
// method of such a class checked for the main thread.
import native from "./native-subclass-any-thread.h";
import console from "std/console";
import { thread } from "std/thread";

@thread(main)
class Table extends native.ZPrinted {
  private title: String;

  @thread(any)
  private readonly count: i32;

  constructor(count: i32) {
    super.init();
    this.title = "Draft";
    this.count = count;
  }

  @thread(any)
  override function rows(): i32 as "rows" {
    return this.count;
  }

  // Reaches another such method.
  @thread(any)
  override function rowsIn(column: i32): i32 as "rowsInColumn:" {
    return this.half() + column;
  }

  @thread(any)
  private function half(): i32 {
    return this.count / 2;
  }

  // Runs on main, and holds the table while it asks.
  function retitle(inout this, title: String): i32 {
    this.title = title;
    return this.rows() + this.half();
  }

  function name(): String {
    return `${this.title}: ${this.count}`;
  }
}

function main(): i32 {
  let table = new Table(6);
  console.log(`${table.name()} rows, ${table.rows()} on main`);
  // 4 threads x 1000 times x (6 + 3 + 2)
  console.log(`${native.z_rows_elsewhere(table, 4, 1000)}`);
  console.log(`${table.retitle("Final")} ${table.name()}`);
  return 0;
}
