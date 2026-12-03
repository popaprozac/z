export struct Box<T> { value: T; }
export struct Pair<A, B> { first: A; second: B; }

export class Cell<T> {
  item: T;
  function get(): T { return this.item; }
}

export enum Parcel { crate Box<i64>, sack Box<i32>, tub Box<i16>, drum Box<u8>, nothing, }
export struct Crate { boxed: Box<f64>; label: String; }
export struct Tray { boxed: Box<f32>; }
export struct Shelf { pair: Pair<Box<String>, Box<boolean>>; }
export struct Wrapper { cell: Cell<u32>; tag: String; }
export struct Maybe { boxed: Option<Box<i8>>; }

export function weight(in parcel: Parcel): i64 {
  match (in parcel) {
    crate(box) => return box.value;
    sack(box) => return i64(box.value);
    tub(box) => return i64(box.value);
    drum(box) => return i64(box.value);
    nothing => return 0;
  }
}

export function heft(in crate: Crate): f64 { return crate.boxed.value; }
export function load(in tray: Tray): f64 { return f64(tray.boxed.value); }

export function total(in shelf: Shelf): i64 {
  let sum = i64(shelf.pair.first.value.byteLength);
  if (shelf.pair.second.value) sum = sum + 40;
  return sum;
}

export function read(in wrapper: Wrapper): u32 { return wrapper.cell.get(); }

export function peek(in maybe: Maybe): i64 {
  match (in maybe.boxed) {
    some(box) => return i64(box.value);
    none => return -1;
  }
}
