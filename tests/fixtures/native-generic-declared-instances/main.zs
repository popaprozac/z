// Generic instances that only a declaration names: a struct field, a class
// field, and an enum payload, in this module and in an imported one. No
// expression has their type.
import console from "std/console";
import { Box, Parcel, weight } from "./lib.zs";

struct Shelf { boxes: Array<Box<u16>>; first: Option<Box<boolean>>; }
struct Holder { boxed: Box<i32>; nested: Box<Box<String>>; }
enum Shape { boxed Box<f32>, empty, }
class Owner { held: Box<u8>; value: i32; }

function describe(in shape: Shape): i32 {
  match (in shape) {
    boxed(_) => return 1;
    empty => return 0;
  }
}

function main(): i32 {
  const built = Box<i64>({ value: 4 });
  const parcel = Parcel.crate(built);
  const nothing = Parcel.nothing;
  const shape = Shape.empty;
  console.log(`${weight(parcel)} ${weight(nothing)} ${describe(shape)}`);
  return 0;
}
