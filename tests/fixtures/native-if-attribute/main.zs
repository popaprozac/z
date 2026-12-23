import console from "std/console";
import { target } from "std/target";
import { ARCH, SEPARATOR, Size, Window, backendName, family, lineEnding } from "./host.zs";

function main(): i32 {
  const summary = `backend ${backendName()} family ${family()} separator ${SEPARATOR} line ${lineEnding()} arch ${ARCH}`;
  console.log(summary);
  // `@if` chose the fields; a body picks the matching construction with
  // `if comptime`.
  if comptime (target.windows) {
    const window = new Window({ title: "main", hwnd: 7 });
    const backend = window.backend();
    console.log(backend);
  } else {
    const window = new Window({ title: "main", surface: 7 });
    const backend = window.backend();
    console.log(backend);
  }
  const size = Size({ width: 3 });
  console.log(`width ${size.width}`);
  return 0;
}
