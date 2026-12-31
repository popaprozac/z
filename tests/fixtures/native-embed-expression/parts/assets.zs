import embed from "std/embed";

// Each path is relative to this module, not to the module that calls in.
export function letters(): embed.StaticBytes {
  return embed.bytes("./data/letters.txt");
}

export function doubled<T>(in value: T): usize {
  const bytes = embed.bytes("./data/letters.txt");
  return bytes.length + bytes.length;
}

@raw(c)
function twice(in n: i32): i32 { return *n * 2; }

export function rawDoubled<T>(in value: T): i32 {
  const n: i32 = 21;
  return twice(in n);
}

export struct Shelf {
  extra: i32;

  function measure<T>(in value: T): usize {
    return embed.bytes("./data/letters.txt").length + usize(this.extra);
  }
}

export class Page {
  bytes: embed.StaticBytes;

  constructor() {
    this.bytes = embed.bytes("./data/letters.txt");
  }
}
