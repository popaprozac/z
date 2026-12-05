// A trait another module implements and holds as values.
export struct Frame {
  log: String;
}

export trait View {
  function measure(width: f64): f64;
  function render(inout frame: Frame): void;
}

export function totalWidth(in children: Array<View>, width: f64): f64 {
  let total = 0.0;
  for (const child of children) { total = total + child.measure(width); }
  return total;
}
