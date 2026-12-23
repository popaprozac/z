import { target } from "std/target";

// Each declaration is kept or dropped by its condition when the module loads;
// a dropped import or re-export never resolves.

const UNIX: boolean = target.macos || target.linux;

@if(target.windows)
export { WindowsHost as Host } from "./windows-host.zs";
@if(!target.windows && target.linux)
export { LinuxHost as Host } from "./linux-host.zs";
@if(!target.windows && !target.linux)
export { MacHost as Host } from "./mac-host.zs";

// A boolean constant of this module decides, as a fact read directly would.
@if(UNIX)
export const SEPARATOR: String = "/";
@if(!UNIX)
export const SEPARATOR: String = "\\";

// Dead on every platform: nothing here resolves or is checked.
@if(target.macos && target.linux)
import { Missing } from "./missing.zs";
@if(target.macos && target.linux)
import Absent from "absent/absent.h";
@if(target.macos && target.linux)
export function impossible(): Missing {
  return neverDeclared();
}

@if(true)
const CHAINED: boolean = true;

@if(target.arm64)
export const ARCH: String = "arm64";
@if(!target.arm64 && target.x64)
export const ARCH: String = "x64";
@if(!target.arm64 && !target.x64)
export const ARCH: String = "other";

// A constant kept by an earlier condition counts.
@if(CHAINED)
export function chained(): i32 {
  return 7;
}
