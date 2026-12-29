// Maps and Sets through growth, removal, reuse and clearing, with keys that
// differ in one place: every String length, whole numbers, and value structs.
import console from "std/console";
import { Map, Set } from "std/collections";
import { Hashable, Hasher } from "std/hash";

readonly struct Cell implements Hashable {
  column: i32;
  row: i64;

  function equals(in other: Cell): boolean {
    return this.column == other.column && this.row == other.row;
  }

  function hash(inout hasher: Hasher): void {
    hasher.add(this.column);
    hasher.add(this.row);
  }
}

function names(): void {
  let lengths = Map<String, i32>();
  let text = "";
  let size = 0;
  while (size < 40) {
    lengths.set(`${text}`, size);
    lengths.set(`${text}x`, size + 1000);
    text = `${text}a`;
    size = size + 1;
  }
  let total = 0;
  let probe = "";
  size = 0;
  while (size < 40) {
    const found = lengths.get(probe);
    total = total + match (in found) { some(value) => value; none => -100000; };
    probe = `${probe}a`;
    size = size + 1;
  }
  console.log(`names ${lengths.length} ${total} ${lengths.has(probe)} ${lengths.has("x")}`);
}

function numbers(): void {
  let squares = Map<i64, i64>();
  let index: i64 = -5000;
  while (index < 5000) {
    squares.set(index * 65536, index);
    index = index + 1;
  }
  index = -5000;
  let removed = 0;
  while (index < 5000) {
    if (index % 3 == 0 && squares.delete(index * 65536)) { removed = removed + 1; }
    index = index + 1;
  }
  index = -5000;
  while (index < 5000) {
    if (index % 6 == 0) { squares.set(index * 65536, index * 2); }
    index = index + 1;
  }
  let sum: i64 = 0;
  let present = 0;
  index = -5000;
  while (index < 5000) {
    const found = squares.get(index * 65536);
    match (in found) {
      some(value) => { sum = sum + value; present = present + 1; }
      none => {}
    }
    index = index + 1;
  }
  console.log(`numbers ${squares.length} ${removed} ${present} ${sum} ${squares.has(1)}`);
  squares.clear();
  squares.set(7, 8);
  console.log(`cleared ${squares.length} ${squares.has(7)} ${squares.has(65536)}`);
}

function cells(): void {
  let seen = Set<Cell>();
  let added = 0;
  let column = 0;
  while (column < 60) {
    let row: i64 = 0;
    while (row < 60) {
      if (seen.add(Cell({ column, row }))) { added = added + 1; }
      if (seen.add(Cell({ column, row }))) { added = added + 100000; }
      row = row + 1;
    }
    column = column + 1;
  }
  let gone = 0;
  column = 0;
  while (column < 60) {
    if (seen.delete(Cell({ column, row: 59 - i64(column) }))) { gone = gone + 1; }
    column = column + 1;
  }
  console.log(`cells ${added} ${gone} ${seen.length} ${seen.has(Cell({ column: 3, row: 4 }))} ${seen.has(Cell({ column: 59, row: 0 }))}`);
}

function main(): i32 {
  names();
  numbers();
  cells();
  return 0;
}
