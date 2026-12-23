// A C-only entry point in a module other than the entry: no Z importer sees it.
@abi(c)
function zgeo_helper_scale(value: i32): i32 {
  return value * 3;
}

export function helperDouble(value: i32): i32 {
  return value * 2;
}
