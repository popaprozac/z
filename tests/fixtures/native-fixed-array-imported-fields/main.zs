// Fixed array literals filling fields of imported structs: plain structs,
// nested arrays, generic instances, class references, and Strings.
import console from "std/console";
import { Plain, Box, Item, Row, Grid, Shelf, Team, sum, corner, heft, roster } from "./lib.zs";

function main(): i32 {
  const row = Row({ items: [Plain({ value: 30 }), Plain({ value: 12 })] });
  const grid = Grid({ cells: [[1, 2], [3, 4]] });
  const shelf = Shelf({ boxes: [Box<u16>({ value: 40 }), Box<u16>({ value: 2 })] });
  const lead = new Item({ name: "ada" });
  const team = Team({ members: [lead, new Item({ name: "bo" })], names: ["x", `y${grid.cells[0][0]}`] });
  const listed = roster(team);
  console.log(`${sum(row)} ${corner(grid)} ${heft(shelf)} ${listed} ${lead.name}`);
  return 0;
}
