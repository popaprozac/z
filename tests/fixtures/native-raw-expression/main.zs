import console from "std/console";

struct Meter {
  scale: i32;

  function read(value: i32): i32 {
    const scale = this.scale;
    return raw c using (in scale, in value): i32 {
      return *scale * *value;
    };
  }
}

function main(): i32 {
  const left: i32 = 20;
  let right: i32 = 2;
  let output: i32;
  const observed = raw c
    using (in left, inout right, out output)
    : i32 {
      *right += *left;
      *output = *right * 2;
      return *output + 1;
    };
  const label: cstring = "raw";
  const first = raw c using (in label): i32 {
    return label[0];
  };
  const seven = raw c using (): i32 { return 7; };
  const sum = 1 + raw c using (in seven): i32 { return *seven * 2; };
  let counter: i32 = 0;
  raw c using (inout counter): void { *counter += 5; };
  const half = raw c using (in left): f64 { return *left / 8.0; };
  const triple = (value: i32): i32 => raw c using (in value): i32 { return *value * 3; };
  const meter = Meter({ scale: 4 });
  console.log(`${observed} ${right} ${output} ${first} ${sum} ${counter} ${half} ${triple(5)} ${meter.read(6)}`);
  return 0;
}
