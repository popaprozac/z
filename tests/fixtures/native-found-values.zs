import console from "std/console";
import { Map } from "std/collections";

// A value found in a map points into the map. Each part changes the map once
// nothing uses the found value anymore, or hands over a copy of it to the call
// that makes the change.

function text(n: i32): String {
  return `text ${n}, long enough to be on the heap`;
}

struct Row {
  name: String;
  tags: Array<String>;
}

function row(n: i32): Row {
  return Row({ name: text(n), tags: Array<String>(text(n + 100)) });
}

class Table {
  rows: Map<String, Row>;
  list: Array<Row>;

  constructor() {
    this.rows = Map<String, Row>();
    this.rows.set("a", row(1));
    this.rows.set("b", row(2));
    this.list = Array<Row>();
    this.list.push(row(3));
  }

  function clear(inout this): void {
    this.rows.clear();
  }

  function clearIf(inout this, wanted: boolean): void {
    if (wanted) {
      this.rows.clear();
      this.list.clear();
    }
  }

  function replace(inout this, name: String): void {
    this.rows.clear();
    this.rows.set("a", Row({ name, tags: Array<String>() }));
  }

  function next(inout this, name: String): Row {
    this.rows.clear();
    return Row({ name: `${name}!`, tags: Array<String>() });
  }

  function tryReplace(inout this, name: String): void throws String {
    this.replace(name);
    if (this.rows.length == 0) throw "empty";
  }

  // The new value is made from the old one before the map changes.
  function rename(inout this): void {
    match (this.rows.get("a")) {
      some(found) => {
        this.rows.set("a", Row({ name: `${found.name}+`, tags: Array<String>() }));
      }
      none => {}
    }
  }

  function store(inout this): void {
    match (this.rows.get("b")) {
      some(found) => {
        this.list[0] = this.next(copy found.name);
      }
      none => {}
    }
  }

  // What comes after a branch that leaves isn't reached from it.
  function clearOrShow(inout this, wanted: boolean): void {
    match (this.rows.get("a")) {
      some(found) => {
        if (wanted) {
          this.clear();
          return;
        }
        console.log(found.name, found.tags.length);
      }
      none => console.log("nothing");
    }
  }

  function show(): void {
    match (this.rows.get("a")) {
      some(found) => console.log(found.name);
      none => console.log("nothing");
    }
    console.log(this.rows.length, this.list[0].name);
  }
}

class Shelf {
  table: Table;
}

// The same through a second name: the read ends when the call has its argument.
function replaceThroughOther(shelf: Shelf): void {
  let other = shelf.table;
  match (shelf.table.rows.get("a")) {
    some(found) => {
      other.clearIf(false);
      other.replace(`${found.name}, replaced`);
    }
    none => {}
  }
}

function tryThroughOther(shelf: Shelf): void throws String {
  let other = shelf.table;
  match (shelf.table.rows.get("a")) {
    some(found) => {
      other.clearIf(false);
      try other.tryReplace(`${found.name}, again`);
    }
    none => {}
  }
}

function leaveThroughOther(shelf: Shelf): void {
  let other = shelf.table;
  match (shelf.table.rows.get("a")) {
    some(found) => {
      other.clearIf(false);
      const wanted = Option.some(3);
      match (in wanted) {
        some(n) => {
          other.clear();
          console.log(n);
          return;
        }
        none => {}
      }
      console.log(found.name);
    }
    none => {}
  }
}

// The table that the map is in stays until the found value isn't used anymore.
function renew(shelf: Shelf): void {
  let changed = shelf;
  changed.table = new Table();
}

function replaceTable(shelf: Shelf): void {
  match (shelf.table.rows.get("a")) {
    some(found) => {
      renew(shelf);
      console.log(found.name);
    }
    none => {}
  }
}

function main(): i32 {
  let table = new Table();
  table.rename();
  table.show();
  table.store();
  table.show();
  table = new Table();
  table.clearOrShow(false);
  table.clearOrShow(true);
  table.clearOrShow(false);

  const shelf = new Shelf({ table: new Table() });
  replaceThroughOther(shelf);
  shelf.table.show();
  match (attempt tryThroughOther(shelf)) {
    success => {}
    failure(error) => console.log(error);
  }
  shelf.table.show();
  replaceTable(shelf);
  leaveThroughOther(shelf);
  shelf.table.show();
  return 0;
}
