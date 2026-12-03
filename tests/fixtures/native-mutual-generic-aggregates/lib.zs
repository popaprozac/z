// Two generic classes that hold each other, declared in one module and
// instantiated here and by the importer.

export class Ping<T> {
  pong: Option<Pong<T>>;
  item: T;
}

export class Pong<T> {
  ping: Option<Ping<T>>;
  count: i32;
}

export function link(item: String): Ping<String> {
  const inner = new Ping<String>({ pong: Option<Pong<String>>.none, item: "inner" });
  const middle = new Pong<String>({ ping: Option.some(inner), count: 2 });
  return new Ping<String>({ pong: Option.some(middle), item });
}

export function count(in ping: Ping<String>): i32 {
  match (in ping.pong) {
    some(pong) => return pong.count;
    none => return 0;
  }
}
