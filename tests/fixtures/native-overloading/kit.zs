// A module another reads through a namespace import: functions that are
// plain, overloaded, published with `@abi(c)`, `@thread(main)`, and
// re-exported, and a constant.
export { showFlag as flagText, show as display } from "./format.zs";

export function plain(code: i32): String { return `plain ${code}`; }

export const limit: i32 = 3;

export overload function emit(code: i32): String { return `emit int ${code}`; }
export overload function emit(text: String): String { return `emit text ${text}`; }

@abi(c, name: "kit_twice")
export function twice(value: i32): i32 { return value * 2; }

@abi(c, name: "kit_scale")
export overload function scale(value: i32): i32 { return value * 10; }
@abi(c, name: "kit_scale_by")
export overload function scale(value: i32, by: i32): i32 { return value * by; }

@thread(main)
export function onMain(value: i32): i32 { return value + 100; }
