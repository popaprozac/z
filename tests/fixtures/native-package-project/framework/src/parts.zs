export struct Part {
  internal size: i32;
}

internal function part(size: i32): Part {
  return Part({ size });
}
