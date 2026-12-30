import native from "native-partial-structs.h";
import console from "std/console";

// A C struct with a field that says how big it is: Z writes that one, and a
// field that isn't named is zero, a pointer that Z has no type for included.
function read(inout timing: native.Timing): boolean {
  match (attempt native.timing_read(inout timing)) {
    success => { return true; }
    failure(status) => {
      console.log(`status ${status}`);
      return false;
    }
  }
}

// Structs that C names by their typedef alone are like the others.
function versions(): void {
  let version = native.version_of(3, 4);
  native.version_raise(inout version);
  const release: native.Release = native.Version({ major: 3, minor: 9 });
  console.log(`${version.major}.${version.minor} ${native.version_order(version, release)}`);
  let span = native.Span({ oldest: version, newest: release });
  const later = native.version_of(4, 1);
  console.log(`${native.span_holds(span, release)} ${native.span_holds(span, later)}`);
  native.span_widen(inout span);
  console.log(`${span.newest.major} ${native.span_holds(span, later)}`);
  let all = Array<native.Version>(version, later);
  all[0].minor = 7;
  console.log(`${all[0].minor} ${version.minor} ${all.length}`);
}

struct Settings {
  timing: native.Timing = native.Timing();
  panel: native.Panel;
}

function main(): i32 {
  let timing = native.Timing();
  console.log(`${timing.rate} ${timing.bytes > 40}`);
  if (read(inout timing)) console.log(`${timing.rate} ${native.timing_was_read(timing)}`);

  let named = native.Timing({ scale: 1.5, rate: 144 });
  if (read(inout named)) console.log(`${named.rate} ${named.scale}`);
  // The library's pointer is copied with the rest, as C copies it.
  const again = named;
  console.log(`${native.timing_was_read(again)} ${native.timing_was_read(native.Timing())}`);

  const empty = native.Panel();
  console.log(`${empty.width} ${empty.corner.x} ${native.panel_area(empty)}`);
  const corner = native.Corner({ y: 3, x: 2 });
  const panel = native.Panel({ height: 5, width: 4, corner, border: native.BORDER_WIDE });
  const wider = native.panel_wider(panel, 6);
  console.log(`${native.panel_area(wider)} ${wider.corner.y} ${wider.border == native.BORDER_WIDE}`);
  console.log(`${native.corner_size(corner)} ${native.corner_size(wider.corner)} ${native.corner_size(empty.corner)}`);

  let settings = Settings({ panel });
  settings.panel.width = 10;
  if (read(inout settings.timing)) console.log(`${settings.timing.rate} ${native.panel_area(settings.panel)}`);
  versions();
  return 0;
}
