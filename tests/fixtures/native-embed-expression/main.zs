import embed from "std/embed";
import console from "std/console";
import { Page, Shelf, doubled, letters, rawDoubled } from "./parts/assets.zs";

const INDEX: embed.StaticBytes = embed.bytes("./assets/index.html");

function find(in path: String): Option<embed.StaticBytes> {
  if (path == "/index.html") return Option.some(embed.bytes("./assets/index.html"));
  return Option.none;
}

function ask(in measure: () => usize): usize {
  return measure();
}

function main(): i32 {
  const wanted = "/index.html";
  const found = match (find(in wanted)) {
    some(bytes) => bytes.length;
    none => usize(0);
  };
  const local = letters();
  const one = 1;
  const text = "s";
  const shelf = Shelf({ extra: 4 });
  const sizes = doubled(in one) + doubled(in text);
  const raws = rawDoubled(in one) + rawDoubled(in text);
  const page = new Page();
  const inClosures = ask(() => embed.bytes("./assets/index.html").length)
    + ask(() => { return embed.bytes("./assets/index.html").length; });
  console.log(`${page.bytes.length} ${inClosures}`);
  console.log(`${found} ${INDEX.length} ${local.length} ${local[0]} ${sizes} ${raws} ${shelf.measure(in one)}`);
  return 0;
}
