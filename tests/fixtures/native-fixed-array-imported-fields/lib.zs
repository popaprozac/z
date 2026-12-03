export struct Plain { value: u16; }
export struct Box<T> { value: T; }
export class Item { name: String; }
export struct Row { items: Plain[2]; }
export struct Grid { cells: i32[2][2]; }
export struct Shelf { boxes: Box<u16>[2]; }
export struct Team { members: Item[2]; names: String[2]; }
export function sum(in row: Row): i64 { return i64(row.items[0].value) + i64(row.items[1].value); }
export function corner(in grid: Grid): i32 { return grid.cells[1][1]; }
export function heft(in shelf: Shelf): i64 { return i64(shelf.boxes[0].value) + i64(shelf.boxes[1].value); }
export function roster(in team: Team): String {
  return `${team.members[0].name} ${team.members[1].name} ${team.names[0]} ${team.names[1]}`;
}
