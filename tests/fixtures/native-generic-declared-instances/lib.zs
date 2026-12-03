export struct Box<T> { value: T; }
export class Slot<T> { held: Option<Slot<T>>; item: T; }
// Declared here and built nowhere in this module.
export struct Crate { boxed: Box<f64>; slot: Option<Slot<u8>>; label: String; }
export enum Parcel { crate Box<i64>, nothing, }

export function weight(in parcel: Parcel): i64 {
  match (in parcel) {
    crate(box) => return box.value;
    nothing => return 0;
  }
}
