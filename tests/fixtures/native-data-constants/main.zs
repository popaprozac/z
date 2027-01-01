import { build } from "std/build";
import console from "std/console";
import { thread } from "std/thread";
import themes from "./themes.zs";
import { Color, DARK as dark, PALE, Theme, tone, Weight } from "./themes.zs";

struct Box<T> {
  value: T;
}

// Not the one PALE has.
struct Shade {
  depth: i32;
}

const CHECKS = !build.release;

function same(checks: boolean, release: boolean): boolean {
  return checks != release;
}


// Each uses constants declared after it.
const LIGHT = Theme({
  name: TITLE,
  accent: themes.PAPER,
  shades: SHADES,
  outline: Option.some(RED),
  weight: Weight.custom(-7),
  scale: SCALE,
  note: Option.some("for daylight"),
});
const SHADES = [themes.PAPER, RED];
const RED = Color({ red: 255, green: 0, blue: 0 });
const TITLE = "Light";
const SCALE: f64 = 2.25;

const STEPS: i32[3] = [-1, 0, 1];
const BOXED = Box<i32>({ value: 41 });
const LIMIT: Option<i32> = Option.some(12);
const NO_LIMIT: Option<i32> = Option.none;
const PARSED: Result<i32, String> = Result.failure("not a number");
const THEMES: Theme[2] = [LIGHT, dark];

function weightText(in weight: Weight): String {
  return match (in weight) {
    regular => "regular";
    bold => "bold";
    custom(value) => `custom ${value}`;
  };
}

function describe(in theme: Theme): String {
  const outline = match (in theme.outline) {
    some(color) => `outline ${color.total()}`;
    none => "no outline";
  };
  const note = match (in theme.note) {
    some(text) => copy text;
    none => "no note";
  };
  const weight = weightText(theme.weight);
  return `${theme.name}: ${theme.accent.total()}, ${theme.shades[1].blue}, ${outline}, ${weight}, ${theme.scale}, ${note}`;
}

function limitText(in limit: Option<i32>): String {
  return match (in limit) {
    some(value) => `${value}`;
    none => "none";
  };
}

async function later(): i32 {
  return RED.total();
}

async function main(): i32 {
  for (const theme of THEMES) {
    const line = describe(theme);
    console.log(line);
  }

  let changed = copy LIGHT;
  changed.name = `${changed.name} copy`;
  changed.accent.red = 1;
  console.log(`${describe(changed)}`);
  console.log(`${LIGHT.name} ${LIGHT.accent.red}`);

  let sum = 0;
  for (const step of STEPS) {
    sum = sum * 10 + step;
  }
  console.log(`${sum} ${STEPS[2]} ${BOXED.value + 1}`);
  console.log(`${limitText(LIMIT)} ${limitText(NO_LIMIT)}`);
  match (in PARSED) {
    success(value) => console.log(`${value}`);
    failure(message) => console.log(message);
  }

  const total = (): i32 => RED.total() + themes.PAPER.total();
  console.log(`${total()}`);
  const worker = thread.spawn(move (): i32 => dark.accent.total());
  const fromWorker = await worker;
  console.log(`${fromWorker} ${await later()}`);
  const own = Shade({ depth: 3 });
  console.log(`${tone(PALE)} ${PALE.light + own.depth} ${same(CHECKS, build.release)}`);
  return 0;
}
