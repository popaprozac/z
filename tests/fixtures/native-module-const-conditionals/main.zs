// A conditional starts where its condition does, so a module constant as
// the condition once stood in for the whole conditional: a template part
// emitted the constant itself where it wanted the selected arm.
import console from "std/console";
import values from "./values.zs";
import { STEPS } from "./values.zs";

const VERBOSE = false;
const LIMIT = 7;
const NAME = "zapp";
const RATIO = 2.5;

struct Mode {
  label: String;
  level: i32;
}

function bracketed(text: String): String {
  return `[${text}]`;
}

function twice(value: i32): i32 {
  return value * 2;
}

function level(): i32 {
  return VERBOSE ? 1 : 2;
}

function size(): String {
  return LIMIT > 3 ? "big" : "small";
}

function main(): i32 {
  console.log(`mode: ${VERBOSE ? "verbose" : "quiet"}`);
  console.log(`limit: ${LIMIT > 3 ? "big" : "small"} ${LIMIT == 7 ? LIMIT : 0}`);
  console.log(`name: ${NAME == "zapp" ? "yes" : "no"} ratio: ${RATIO > 1.0 ? "wide" : "narrow"}`);
  console.log(`nested: ${VERBOSE ? "a" : LIMIT > 9 ? "b" : "c"} ${(VERBOSE ? 1 : 2) + LIMIT}`);
  console.log(`imported: ${values.LOUD ? "loud" : "soft"} ${STEPS > 2 ? STEPS : 0}`);
  console.log(`arguments: ${bracketed(VERBOSE ? "v" : "q")} ${twice(LIMIT > 3 ? LIMIT : 0)}`);
  console.log(`returned: ${level()} ${size()}`);
  const mode = Mode({ label: VERBOSE ? "loud" : "calm", level: LIMIT > 3 ? 9 : 1 });
  console.log(`field: ${mode.label} ${mode.level}`);
  const picked = VERBOSE ? "local: verbose" : "local: quiet";
  console.log(picked);
  return 0;
}
