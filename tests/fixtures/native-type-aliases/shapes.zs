// `Hidden` isn't exported, but the alias that names it is.
struct Hidden {
  size: i32;
}

export struct Cell {
  size: i32;
}

export type Edge = Option<Cell>;
export type Secret = Option<Hidden>;
export type Measure = (cell: Cell) => i32;
export type Count = i32;

export function edge(size: Count): Edge {
  return Edge.some(Cell({ size }));
}

export function secret(): Secret {
  return Secret.some(Hidden({ size: 8 }));
}

export function open(in secret: Secret): Count {
  return match (in secret) { some(hidden) => hidden.size; none => 0; };
}
