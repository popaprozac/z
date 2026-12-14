// One entry for shapes.zs: names pass through unchanged or renamed, and
// Color arrives through middle.zs. Nothing here binds them locally; LIMIT
// is used here because it is imported as well.
import { LIMIT } from "./shapes.zs";
export { Point, area, LIMIT, Coordinates, colorCode } from "./shapes.zs";
export { Counter as Tally } from "./shapes.zs";
export { Color } from "./middle.zs";

export function describe(): String {
  return `facade ${LIMIT}`;
}
