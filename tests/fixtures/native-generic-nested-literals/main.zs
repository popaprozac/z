// Generic instances this module names only inside a literal of a type
// another module declares. Each form builds an instance of its own, so
// nothing else in the module registers it.
import console from "std/console";
import {
  Box, Pair, Cell, Parcel, Crate, Tray, Shelf, Wrapper, Maybe,
  weight, heft, load, total, read, peek,
} from "./lib.zs";

function make(): Parcel { return Parcel.tub(Box<i16>({ value: 9 })); }

function main(): i32 {
  const named = Parcel.crate(Box<i64>({ value: 4 }));
  const bare = Parcel.sack({ value: 7 });
  const made = make();
  const later = (): i64 => {
    const parcel = Parcel.drum(Box<u8>({ value: 6 }));
    return weight(parcel);
  };
  console.log(`${weight(named)} ${weight(bare)} ${weight(made)} ${later()}`);

  const crate = Crate({ boxed: Box<f64>({ value: 1.5 }), label: "n" });
  // The type argument comes from the field the literal fills.
  const tray = Tray({ boxed: Box({ value: 2.5 }) });
  const shelf = Shelf({
    pair: Pair<Box<String>, Box<boolean>>({
      first: Box<String>({ value: "ab" }),
      second: Box<boolean>({ value: true }),
    }),
  });
  const wrapped = Wrapper({ cell: new Cell<u32>({ item: 3 }), tag: "w" });
  const maybe = Maybe({ boxed: Option.some(Box<i8>({ value: 5 })) });
  console.log(`${heft(crate)} ${load(tray)} ${total(shelf)} ${read(wrapped)} ${wrapped.tag} ${peek(maybe)}`);
  return 0;
}
