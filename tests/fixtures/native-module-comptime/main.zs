import console from "std/console";
import { ARCH, Host, SEPARATOR, chained } from "./host.zs";

function main(): i32 {
  const host = new Host({ name: "host" });
  const described = host.describe();
  console.log(described);
  console.log(`separator ${SEPARATOR} arch ${ARCH} chained ${chained()}`);
  return 0;
}
