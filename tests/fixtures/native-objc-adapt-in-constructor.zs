// objc.adapt, objc.bind, and objc.register inside a class constructor and a
// method. Constructors are emitted before the generated adapter helpers,
// which had no prototype, so clang refused the call.
import native from "native-objc-adapt-in-constructor.h";
import console from "std/console";
import objc from "std/objc";
import { thread } from "std/thread";

@thread(main)
class Rows implements native.ZCtorSource {
  rows: i32;
  function count(): i32 as "count" { return this.rows; }
}

@thread(main)
class Holder {
  table: native.ZCtorTable;
  adapter: objc.Adapter<native.ZCtorSource>;
  binding: objc.Binding;
  registration: objc.Registration;

  constructor(table: native.ZCtorTable) {
    const kept = new Rows({ rows: 2 });
    const bound = new Rows({ rows: 3 });
    const registered = new Rows({ rows: 4 });
    this.table = table;
    this.adapter = objc.adapt<native.ZCtorSource>(kept);
    this.binding = objc.bind(table, { source: bound });
    this.registration = objc.register({
      add: table.addSource(registered, name: "rows"),
      remove: table.removeSourceForName("rows"),
    });
    table.keep(this.adapter);
  }

  function replace(inout this, rows: i32): void {
    const replacement = new Rows({ rows });
    this.adapter = objc.adapt<native.ZCtorSource>(replacement);
    this.table.keep(this.adapter);
  }
}

@thread(main)
function main(): i32 {
  const table = native.ZCtorTable.alloc().init();
  {
    let holder = new Holder(table);
    console.log("constructed", table.total());
    holder.replace(5);
    console.log("replaced", table.total());
  }
  console.log("released", table.total());
  return 0;
}
