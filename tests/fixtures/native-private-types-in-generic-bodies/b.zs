// Exported Node, Kind, and Mark: the names a.zs keeps private.
export class Node {
  private count: i32;

  constructor(count: i32) {
    this.count = count;
  }

  function size(): i32 {
    return this.count;
  }
}

export enum Kind { small, large }

export struct Mark {
  label: String;
}
