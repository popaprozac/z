export class Chain<T> {
  next: Option<Chain<T>>;
  item: T;

  function depth(): i32 {
    match (in this.next) {
      some(rest) => return 1 + rest.depth();
      none => return 1;
    }
  }
}

export function single<T>(item: T): Chain<T> {
  return new Chain<T>({ next: Option<Chain<T>>.none, item });
}
