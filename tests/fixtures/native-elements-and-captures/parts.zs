export struct Row { words: Array<String>; }

export enum Loaded { none, rows Array<Row> }

export function load(id: i32): Loaded {
  if (id % 2 == 1) return Loaded.none;
  let rows = Array<Row>();
  rows.push(Row({ words: Array<String>("first", `second ${id}`) }));
  return Loaded.rows(rows);
}
