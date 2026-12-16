import { target } from "std/target";

// Each `@if` keeps its declaration only where the condition holds when the
// module loads; the others are parsed and dropped, so their imports never
// resolve and their bodies are never checked.

@if(target.macos)
export { backendName } from "./mac-backend.zs";
@if(target.linux)
export { backendName } from "./linux-backend.zs";
@if(target.windows)
export { backendName } from "./windows-backend.zs";

// Dead on every platform: names a missing file and header.
@if(target.macos && target.linux)
import { Missing } from "./missing.zs";
@if(target.macos && target.linux)
import Absent from "absent/absent.h";

// A fallback is a written-out condition.
@if(target.macos || target.linux)
export const SEPARATOR: String = "/";
@if(!target.macos && !target.linux)
export const SEPARATOR: String = "\\";

// The same name on different platforms; only one is kept.
@if(target.windows)
export function lineEnding(): String {
  return "crlf";
}
@if(!target.windows)
export function lineEnding(): String {
  return "lf";
}

// Dead on every platform: its body is never checked.
@if(target.macos && target.linux)
export function impossible(): Missing {
  return neverDeclared();
}

const UNIX: boolean = target.macos || target.linux;

// A boolean constant of this module decides, as a fact read directly would.
@if(UNIX)
export function family(): String {
  return "unix";
}
@if(!UNIX)
export function family(): String {
  return "windows";
}

// `@if` inside a kept `if comptime` branch is decided in turn.
if comptime (true) {
  @if(target.arm64)
  export const ARCH: String = "arm64";
  @if(!target.arm64)
  export const ARCH: String = "x64";
}

// Fields and methods take `@if` too; a dropped member's type and body are
// never resolved or checked.
export class Window {
  title: String;
  @if(target.windows)
  hwnd: i64;
  @if(!target.windows)
  surface: i32;
  @if(target.macos && target.linux)
  missing: MissingHandle;

  @if(target.windows)
  function backend(): String {
    return `${this.title} hwnd ${this.hwnd}`;
  }
  @if(!target.windows)
  function backend(): String {
    return `${this.title} surface ${this.surface}`;
  }
  @if(target.macos && target.linux)
  function broken(): String {
    return this.missing.describe();
  }
}

export struct Size {
  width: i32;
  @if(target.macos && target.linux)
  depth: MissingType;
}
