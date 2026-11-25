import console from "std/console";
import {
  ZCoordinate as Coordinate,
  ZCount as Count,
  ZIdentifier as Identifier,
  ZCountDefault,
  z_area as area
} from "./geometry.h";

// A C scalar typedef is the number it names when an operator reads it: it
// compares and computes with a literal, with a plain number of that type,
// and with another value of the typedef.

function scaled(side: Coordinate, factor: f64): f64 {
  return side * factor;
}

function main(): i32 {
  const room: Coordinate = area(4.0, 2.5);
  const wide = room > 9.5 && room == 10.0;
  const half = room / 2.0;
  const doubled = scaled(room, 2.0);

  const count: Count = ZCountDefault;
  const plain: i32 = 4;
  const sum = count + plain;
  const more = count + 2 == 5;
  const product = count * count;

  const first: Identifier = 40;
  const second: Identifier = 2;
  const same = first == second;
  const total = first + second;
  // A literal beside a typedef takes the typedef's number, on either side.
  const next = first + 1;
  const twice = 2 * second;
  const past = total > 41;

  console.log(`${wide} ${half} ${doubled} ${sum} ${more} ${product} ${same} ${total} ${next} ${twice} ${past}`);
  if (count < 4 && total != 0) return 0;
  return 1;
}
