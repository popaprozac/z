import console from "std/console";
import ui from "./native-handle-extends.h";

function describe(in part: ui.Part): String {
  if (part instanceof ui.Toggle) return `toggle ${ui.toggle_on(part)}`;
  if (part instanceof ui.Button) {
    ui.button_press(part);
    return `button ${ui.button_presses(part)}`;
  }
  if (part instanceof ui.Label) return `label ${ui.part_width(part)}`;
  return "part";
}

function pressed(in button: ui.Button): i32 {
  ui.button_press(button);
  return ui.button_presses(button);
}

function widen(button: ui.Button): ui.Part {
  return button;
}

struct Row {
  first: ui.Part;
  width: i32;
}

class Panel {
  private part: ui.Part;

  constructor(part: ui.Part) {
    this.part = part;
  }

  function width(): i32 {
    return ui.part_width(this.part);
  }

  function compare(in other: ui.Part): i32 {
    return ui.part_width(this.part) - ui.part_width(other);
  }
}

function widths(in parts: Array<ui.Part>): i32 {
  let total = 0;
  for (const part of parts) { total = total + ui.part_width(part); }
  return total;
}

function run(): void {
  const button = ui.button_new(10);
  const toggle = ui.toggle_new(20);
  const label = ui.label_new(30);

  // Up is free, for header functions and for Z's own.
  ui.part_resize(button, 11);
  ui.button_press(toggle);
  console.log(`${ui.part_width(button)} ${ui.button_presses(toggle)}`);
  console.log(`${describe(button)}, ${describe(toggle)}, ${describe(label)}`);
  console.log(`${pressed(toggle)} ${ui.toggle_on(toggle)}`);

  // Each place takes its own reference, and lets it go.
  const part: ui.Part = button;
  const same = widen(button);
  console.log(`${ui.part_references(button)} ${ui.part_references(part)} ${ui.part_references(same)}`);
  let parts = Array<ui.Part>();
  parts.push(button);
  parts.push(toggle);
  parts.push(label);
  const row = Row({ first: label, width: 3 });
  const panel = new Panel(toggle);
  console.log(`${widths(parts)} ${ui.part_width(row.first) + row.width} ${panel.width()} ${panel.compare(label)}`);
  console.log(`${ui.part_references(button)} ${ui.part_references(toggle)} ${ui.part_references(label)}`);

  // Down is asked, also of an object C hands out, and of none at all.
  ui.part_keep(toggle);
  const current = ui.part_current();
  if (current instanceof ui.Button) console.log(`kept a button ${pressed(current)}`);
  ui.part_keep(label);
  const other = ui.part_current();
  if (other instanceof ui.Button) console.log("button");
  else console.log("not a button");
  const missing = ui.button_missing();
  if (missing instanceof ui.Toggle) console.log("toggle");
  else console.log("nothing");
  if (part instanceof ui.Button) {
    const kept: ui.Button = part;
    console.log(`${ui.part_references(kept)} ${pressed(kept)}`);
  }

  // A result made for the call, and one that is handed over.
  console.log(`${ui.part_width(ui.button_new(7))} ${ui.part_close(ui.toggle_new(8))}`);

  // C passes a Part; the declaration says it is a Button.
  ui.part_visit(button, (visited): void => {
    console.log(`visited ${pressed(visited)}`);
  });
}

function main(): i32 {
  run();
  console.log(`${ui.part_live_count()} live`);
  return 0;
}
