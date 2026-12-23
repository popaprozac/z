import console from "std/console";

@raw(c)
function scaled(in scale: i32, in value: i32): i32 {
  return *scale * *value;
}

struct Meter {
  scale: i32;

  function read(value: i32): i32 {
    const scale = this.scale;
    return scaled(in scale, in value);
  }
}

@raw(c)
function accumulate(in left: i32, inout right: i32, out output: i32): i32 {
  *right += *left;
  *output = *right * 2;
  return *output + 1;
}

@raw(c)
function firstByte(label: cstring): i32 {
  return label[0];
}

@raw(c)
function seven(): i32 { return 7; }

@raw(c)
function doubled(in value: i32): i32 { return *value * 2; }

@raw(c)
function addFive(inout counter: i32): void { *counter += 5; }

@raw(c)
function eighth(in value: i32): f64 { return *value / 8.0; }

@raw(c)
function tripled(in value: i32): i32 { return *value * 3; }

function main(): i32 {
  const left: i32 = 20;
  let right: i32 = 2;
  let output: i32;
  const observed = accumulate(in left, inout right, out output);
  const label: cstring = "raw";
  const first = firstByte(label);
  const base = seven();
  const sum = 1 + doubled(in base);
  let counter: i32 = 0;
  addFive(inout counter);
  const half = eighth(in left);
  const triple = (value: i32): i32 => tripled(in value);
  const meter = Meter({ scale: 4 });
  console.log(`${observed} ${right} ${output} ${first} ${sum} ${counter} ${half} ${triple(5)} ${meter.read(6)}`);
  return 0;
}
