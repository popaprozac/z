import console from "std/console";

// `return f();` in a closure that returns nothing still calls `f`.
class Log { count: i32;
  function add(inout this, in line: String): void {
    this.count = this.count + 1;
    console.log(`${line} is number ${this.count}`);
  }
}

struct Held { name: String;
  deinit { console.log(`dropped ${this.name}`); }
}

function say(in text: String): void { console.log(`said ${text}`); }
function keep(held: Held): void { console.log(`kept ${held.name}`); }
function check(value: i32): void throws String {
  if (value > 1) throw `refused ${value}`;
  console.log(`checked ${value}`);
}

function run(work: (value: i32) => void): void { work(1); work(2); }
function runOnce(work: () => void): void { work(); }
function runThrowing(work: (value: i32) => void throws String): void {
  match (attempt work(1)) { success => {} failure(error) => { console.log(error); } }
  match (attempt work(2)) { success => {} failure(error) => { console.log(error); } }
}
function runOwned(work: (held: Held) => void): void { work(Held({ name: "argument" })); }

function main(): i32 {
  const name = "captured";
  run(move (value: i32): void => {
    if (value == 1) return say(`${name} ${value}`);
    console.log("after the if");
  });
  // What the closure owns is let go of after the call.
  run((value: i32): void => {
    const held = Held({ name: `local ${value}` });
    return say(held.name);
  });
  runOwned((held: Held): void => { return keep(held); });
  runThrowing((value: i32): void throws String => { return try check(value); });
  run((value: i32): void => {
    match (value == 1 ? Option.some(value) : Option<i32>.none) {
      some(found) => { return say(`found ${found}`); }
      none => { return say("nothing"); }
    }
  });
  run((value: i32): void => { return value == 1 ? say("yes") : say("no"); });
  runOnce((): void => { return runOnce((): void => { return say("nested"); }); });
  const log = new Log({ count: 0 });
  run(move (value: i32): void => { return log.add(`line ${value}`); });
  return 0;
}
