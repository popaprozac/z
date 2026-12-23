import console from "std/console";
import { build } from "std/build";
import { target } from "std/target";
import { UNIX } from "./platform.zs";

// Target facts decide each `if comptime` below when the module loads. A dead
// branch is parsed but never checked, so it may name what only another
// platform has; the test checks that its text never reaches the C.

const WINDOWS_ARM = target.windows && target.arm64;

class Host {
  name: String;

  function describe(): String {
    if comptime (target.windows) {
      return `${this.name} windows-branch`;
    } else {
      return `${this.name} unix-branch`;
    }
  }
}

function osName(): String {
  if comptime (target.macos) {
    return "macos";
  } else if comptime (target.linux) {
    return "linux";
  } else if comptime (target.windows) {
    return "windows";
  } else {
    return "other";
  }
}

// A local named `target` hides the import, as any local would.
function next(target: i32): i32 {
  return target + 1;
}

function main(): i32 {
  // Dead everywhere, and naming nothing that exists.
  if comptime (target.macos && target.linux) {
    neverDeclared(MissingType());
  }
  // A constant of this module decides, as a fact read directly would.
  if comptime (WINDOWS_ARM) {
    windowsArmOnly();
  }
  // A build fact the target leaves open is checked and folded as usual.
  if comptime (!target.windows || build.release) {
    console.log("open-or-decided");
  }
  const arch = target.arm64 ? "arm64" : target.x64 ? "x64" : "other";
  const label = move () => `${osName()} ${arch}`;
  const labelled = label();
  console.log(labelled);
  const host = new Host({ name: "host" });
  const described = host.describe();
  console.log(described);
  console.log(`unix ${UNIX} next ${next(1)}`);
  return 0;
}
