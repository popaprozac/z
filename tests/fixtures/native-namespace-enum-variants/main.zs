import console from "std/console";
import { Level } from "./lib.zs";
import three from "./lib.zs";

// A payload-free variant of an enum named through a namespace import
// (`three.Level.high`) is the variant's value wherever a value may stand.

struct Setting {
  level: three.Level;
}

// A field that shares the enum's name is still a field.
struct Inner {
  high: i32;
}

struct Holder {
  Level: Inner;

  function read(): i32 {
    return this.Level.high;
  }
}

class Box {
  Level: Inner;

  function read(): i32 {
    return this.Level.high + 1;
  }
}

function pick(first: boolean): three.Level {
  if (first) return three.Level.low;
  return three.Level.high;
}

function name(level: three.Level): String {
  match (level) {
    low => return "low";
    mid => return "mid";
    high => return "high";
  }
}

function viaParameter(in holder: Holder): i32 {
  return holder.Level.high;
}

function main(): i32 {
  const level = three.Level.high;
  const typed: three.Level = three.Level.mid;
  const setting = Setting({ level: three.Level.low });
  const nothing = three.Shape.empty;
  const round = three.Shape.circle(2);
  let levels = Array<three.Level>();
  levels.push(three.Level.high);
  const same = level == three.Level.high;
  console.log(`${three.rank(level)} ${three.rank(typed)} ${three.rank(setting.level)} ${three.rank(three.Level.mid)}`);
  console.log(`${three.area(nothing)} ${three.area(round)} ${three.rank(levels[0])} ${same}`);
  const chosen = pick(false);
  const other = same ? three.Level.mid : three.Level.low;
  console.log(`${name(chosen)} ${name(other)} ${name(pick(true))} ${three.rank(Level.high)}`);
  const holder = Holder({ Level: Inner({ high: 7 }) });
  const box = new Box({ Level: Inner({ high: 8 }) });
  console.log(`${holder.read()} ${box.read()} ${holder.Level.high} ${viaParameter(holder)}`);
  return 0;
}
