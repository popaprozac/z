import console from "std/console";
import { build } from "std/build";
import { TRACE, VERBOSE } from "./cfg.zs";
import cfg from "./cfg.zs";

// Each build mode keeps one branch of each `if comptime`; the test checks
// that the other branch's text never reaches the C.

const FAST = build.release && !TRACE;
const DEBUGGING = !build.release;

struct Limits {
  retries: i32 = build.release ? 3 : 1;
}

function mode(): String {
  if comptime (build.release) {
    return "release-only-branch";
  } else {
    return "debug-only-branch";
  }
}

function main(): i32 {
  const current = mode();
  console.log(current);
  if comptime (VERBOSE) {
    console.log("verbose");
  }
  if comptime (DEBUGGING) {
    console.log("debugging");
  }
  if comptime (cfg.TRACE) {
    console.log("trace");
  } else if comptime (FAST) {
    const label = () => "fast";
    const text = label();
    console.log(text);
  } else {
    if (!build.release) {
      console.log("runtime check");
    }
  }
  const flag = build.release;
  console.log(`flag ${flag} retries ${Limits().retries}`);
  return 0;
}
