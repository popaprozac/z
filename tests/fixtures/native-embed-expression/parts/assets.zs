import embed from "std/embed";

// Each path is relative to this module, not to the module that calls in.
export function letters(): embed.StaticBytes {
  return embed.bytes("./data/letters.txt");
}

export function doubled<T>(in value: T): usize {
  const bytes = embed.bytes("./data/letters.txt");
  return bytes.length + bytes.length;
}

export function rawDoubled<T>(in value: T): i32 {
  const n: i32 = 21;
  return raw c using (in n): i32 { return *n * 2; };
}

export struct Shelf {
  extra: i32;

  function measure<T>(in value: T): usize {
    return embed.bytes("./data/letters.txt").length + usize(this.extra);
  }
}
