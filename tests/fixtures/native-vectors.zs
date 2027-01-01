import console from "std/console";
import { Map } from "std/collections";
import { Vector } from "std/simd";

type Lanes = Vector<i32, 4>;

struct Particle {
  tag: u8;
  position: Vector<f64, 2>;
  name: String;
}

class Track {
  samples: Array<i32>;
  peak: Vector<i32, 4>;

  // The largest sample of each lane.
  function measure(inout this): void {
    let i: usize = 0;
    while (i + 4 <= this.samples.length) {
      const next = Vector<i32, 4>.load(this.samples, i);
      this.peak = (next > this.peak).select(next, this.peak);
      i = i + 4;
    }
  }
}

enum Shape {
  empty,
  filled Vector<i32, 4>,
}

struct Pair<T> {
  first: T;
  second: T;
}

function swap<T>(pair: Pair<T>): Pair<T> {
  return Pair<T>({ first: pair.second, second: pair.first });
}

function dot(left: Slice<f32>, right: Slice<f32>): f64 {
  let total = Vector<f32, 4>.zero;
  let i: usize = 0;
  while (i + 4 <= left.length) {
    total = total + Vector<f32, 4>.load(left, i) * Vector<f32, 4>.load(right, i);
    i = i + 4;
  }
  let sum = f64(total.sum());
  while (i < left.length) {
    sum = sum + f64(left[i]) * f64(right[i]);
    i = i + 1;
  }
  return sum;
}

function find(bytes: Slice<u8>, wanted: u8): usize {
  const pattern = Vector<u8, 16>.fill(wanted);
  let i: usize = 0;
  while (i + 16 <= bytes.length) {
    if ((Vector<u8, 16>.load(bytes, i) == pattern).any()) { break; }
    i = i + 16;
  }
  while (i < bytes.length) {
    if (bytes[i] == wanted) { return i; }
    i = i + 1;
  }
  return bytes.length;
}

function add(left: Lanes, right: Lanes): Lanes { return left + right; }
function double(inout value: Vector<i32, 4>): void { value = value + value; }
function total(in value: Vector<i32, 4>): i32 { return value.sum(); }
function maybe(on: boolean): Option<Vector<i32, 4>> {
  if (on) { return Option.some(Vector<i32, 4>.fill(3)); }
  return Option.none;
}
function checked(limit: i32): Vector<i32, 4> throws String {
  if (limit < 0) { throw "too low"; }
  return Vector<i32, 4>.fill(limit);
}
// Only `Vector` takes a number there, so these stay two comparisons.
function both(left: boolean, right: boolean): boolean { return left && right; }

function main(): i32 {
  const a = Array<f32>(1.0, 2.0, 3.0, 4.0, 5.0);
  const b = Array<f32>(2.0, 2.0, 2.0, 2.0, 2.0);
  let bytes = Array<u8>();
  let next: u8 = 0;
  while (next < 40) {
    bytes.push(next);
    next = next + 1;
  }
  console.log(`dot ${dot(a, b)} find ${find(bytes, 21)} ${find(bytes, 39)} ${find(bytes, 99)}`);

  const numbers = Array<i32>(1, 20, -3, 40, 5);
  const v = Vector<i32, 4>.load(numbers, 0);
  const w = Vector<i32, 4>.load(numbers, 1);
  let results = Array<i32>(0, 0, 0, 0);
  (v * w - w).store(inout results, 0);
  console.log(`${results[0]} ${results[1]} ${results[2]} ${results[3]}`);
  (v / Vector<i32, 4>.fill(2)).store(inout results, 0);
  console.log(`${results[0]} ${results[1]} ${results[2]} ${results[3]}`);
  const most = Vector<i32, 4>.fill(2147483647).wrappingAdd(Vector<i32, 4>.fill(2));
  const least = Vector<i32, 4>.fill(-2147483647);
  console.log(`wraps ${(most == least).all()} ${Vector<u8, 16>.fill(200).wrappingAdd(Vector<u8, 16>.fill(57)).sum()}`);
  const low = v < w;
  console.log(`compares ${low.any()} ${low.all()} ${low.select(v, w).sum()} ${(v >= v).all()} ${(v != v).any()}`);
  const halves = Vector<f64, 2>.fill(1.5) + Vector<f64, 2>.fill(0.25);
  console.log(`halves ${halves.sum()} ${(halves > Vector<f64, 2>.zero).all()}`);

  let particle = Particle({ tag: 7, position: halves, name: "p" });
  particle.position = particle.position - Vector<f64, 2>.fill(0.5);
  const twin = copy particle;
  console.log(`struct ${particle.position.sum()} ${twin.position.sum()} ${twin.name}${twin.tag}`);
  let track = new Track({ samples: copy numbers, peak: Vector<i32, 4>.zero });
  (v * Vector<i32, 4>.fill(2)).store(inout track.samples, 0);
  track.measure();
  console.log(`class ${track.samples[3]} ${track.samples[4]} ${track.peak.sum()}`);

  let list = Array<Lanes>();
  list.push(v);
  list.push(v + w);
  list[0] = list[1] - v;
  let sum = Vector<i32, 4>.zero;
  for (const item of list) { sum = sum + item; }
  const seen = view list[1];
  console.log(`list ${list.length} ${sum.sum()} ${seen.sum()} ${(seen - v).sum()}`);
  let stored = Array<i32>(0, 0, 0, 0);
  seen.store(inout stored, 0);
  console.log(`view ${stored[0]} ${stored[3]} ${(seen + seen).sum()} ${(seen == seen).all()}`);
  let named = Map<String, Lanes>();
  named.set("v", v);
  named.set("w", w);
  match (named.get("w")) {
    some(value) => console.log(`map ${value.sum()} ${(value + v).sum()}`);
    none => console.log("missing");
  }

  match (Shape.filled(w)) {
    filled(value) => console.log(`enum ${value.sum()}`);
    empty => console.log("empty");
  }
  const found = match (maybe(true)) { some(value) => value + v; none => v; };
  const absent = match (maybe(false)) { some(value) => value + v; none => v; };
  console.log(`option ${found.sum()} ${absent.sum()}`);
  match (attempt checked(-1)) {
    success(value) => console.log(`success ${value.sum()}`);
    failure(error) => console.log(error);
  }
  const swapped = swap(Pair<Vector<i32, 4>>({ first: v, second: w }));
  console.log(`generic ${swapped.first.sum()} ${swapped.second.sum()}`);

  let changed = copy v;
  double(inout changed);
  const keep = (value: Vector<i32, 4>): i32 => (value + v).sum();
  const grow = (): void => { changed = changed + v; };
  grow();
  // In the condition of an `if` that gives a value.
  const larger = if (changed.sum() > v.sum()) { select changed; } else { select v; };
  const chosen = changed.sum() > 100 ? v : w;
  console.log(`calls ${total(changed)} ${add(v, Lanes.fill(1)).sum()} ${keep(w)} ${chosen.sum()} ${larger.sum()} ${Lanes.zero.sum()}`);
  let row: i32[5] = [1, 2, 3, 4, 5];
  Vector<i32, 4>.load(row, 1).store(inout row, 0);
  console.log(`fixed ${row[0]} ${row[3]} ${row[4]}`);
  const c = 3;
  const d = 5;
  console.log(`${both(c < 4, d > (2))}`);
  return 0;
}
