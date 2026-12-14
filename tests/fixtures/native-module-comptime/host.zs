import { target } from "std/target";

// Each chain keeps one branch's imports and declarations when the module
// loads; the others are parsed and dropped, so their imports never resolve.

const UNIX: boolean = target.macos || target.linux;

if comptime (target.windows) {
  export { WindowsHost as Host } from "./windows-host.zs";
} else if comptime (target.linux) {
  export { LinuxHost as Host } from "./linux-host.zs";
} else {
  export { MacHost as Host } from "./mac-host.zs";
}

// A boolean constant of this module decides, as a fact read directly would.
if comptime (UNIX) {
  export const SEPARATOR: String = "/";
} else {
  export const SEPARATOR: String = "\\";
}

// Dead on every platform: nothing here resolves or is checked.
if comptime (target.macos && target.linux) {
  import { Missing } from "./missing.zs";
  import Absent from "absent/absent.h";
  export function impossible(): Missing {
    return neverDeclared();
  }
}

if comptime (true) {
  const CHAINED: boolean = true;
  // A chain inside a kept branch is decided in turn.
  if comptime (target.arm64) {
    export const ARCH: String = "arm64";
  } else if comptime (target.x64) {
    export const ARCH: String = "x64";
  } else {
    export const ARCH: String = "other";
  }
}

// A constant from a kept branch of an earlier chain counts.
if comptime (CHAINED) {
  export function chained(): i32 {
    return 7;
  }
}
