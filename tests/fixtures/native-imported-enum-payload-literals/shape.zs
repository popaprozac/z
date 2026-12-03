export struct Group { name: String; size: i32; }
struct Hidden { depth: i32; }
export enum Item { group Group, hidden Hidden, empty }
export struct Outer { item: Item; }

export function size(in item: Item): i32 {
  match (in item) {
    group(group) => { return group.size + i32(group.name.byteLength); }
    hidden(hidden) => { return hidden.depth; }
    empty => { return 0; }
  }
}
