import console from "std/console";
import shapes from "./shapes.h";

// A handle or record made inside a header call's arguments has no name to
// free it by: the caller holds it for the call and releases it once after.
function make(width: i32): shapes.ZPen {
  return shapes.pen_open(width);
}

function even(value: i32): boolean {
  return value % 2 == 0;
}

function calls(): void {
  console.log(`${shapes.pen_width(shapes.pen_open(3))} ${shapes.pen_width(make(4))}`);
  console.log(`${shapes.pen_width(shapes.pen_find(5))} ${shapes.pen_width(shapes.pen_find(0))}`);
  if (even(1) && shapes.pen_width(shapes.pen_open(6)) == 6) console.log("skipped");
  let width = 0;
  while (shapes.pen_width(shapes.pen_open(width)) < 2) { width = width + 1; }
  const checked = match (attempt shapes.pen_check(shapes.pen_open(7), 8)) {
    success => 0;
    failure(found) => found;
  };
  console.log(`checked ${checked}`);
}

// The arm that runs hands its pen over; the other pen keeps its own release.
function conditional(value: i32): void {
  const first = shapes.pen_open(1);
  const second = shapes.pen_open(2);
  console.log(`picked ${shapes.pen_width(even(value) ? first : second)}`);
  console.log(`made ${shapes.pen_width(even(value) ? make(8) : make(9))}`);
}

function shared(): void {
  const parent = shapes.node_new(1);
  shapes.node_add(parent, shapes.node_new(2));
  console.log(`child ${shapes.node_child(parent)}`);
}

// The rest of the statement still runs in the order it is written.
function ordered(): void {
  let count = 0;
  const next = (): i32 => { count = count + 1; return count; };
  console.log(`${next()} ${shapes.pen_width(shapes.pen_open(next()))} ${shapes.ink_length(shapes.ink_new(next()))} ${next()}`);
}

async function later(): i32 {
  return 5;
}

async function main(): i32 {
  calls();
  console.log(`pens ${shapes.pens_closed()}`);
  conditional(2);
  console.log(`pens ${shapes.pens_closed()}`);
  shared();
  ordered();
  console.log(`ink ${shapes.ink_length_at(shapes.ink_new(await later()))}`);
  console.log(`pens ${shapes.pens_closed()} nodes ${shapes.nodes_live()} inks ${shapes.inks_freed()}`);
  return 0;
}
