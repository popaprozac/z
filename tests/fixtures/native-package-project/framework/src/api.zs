import { part } from "./parts.zs";

export function total(): i32 {
  const large = part(40);
  const small = part(2);
  return large.size + small.size;
}
